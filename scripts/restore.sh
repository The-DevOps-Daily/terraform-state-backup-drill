#!/usr/bin/env bash
# Restore the exact bytes from one snapshot, but only a snapshot we can trust.
#  default:     each state in the snapshot must equal the newest trusted
#               apply-log entry for its stack right now (the current baseline).
#               Nothing is added to the log: the hashes are already there.
#  --rollback   restore an older baseline on purpose. The snapshot must have
#               matched the log at its own time; the restore is logged as
#               "rollback-restore:<snapshot>" and becomes the new baseline.
#  --untrusted  restore anyway; logged as "untrusted-restore:", which the
#               checks ignore, so detect.sh and verify.sh keep flagging it.
# Refused restores write nothing: exit 4 when the snapshot is not one we may
# restore, exit 5 when it cannot be found or read. One `plakar restore` pulls the
# files into a private tmpfs directory, then each goes back in its place: the
# local state file, the S3 object, the CI store.
# usage: restore.sh <snapshot> <states|ci> [--rollback|--untrusted]
source "$(dirname "$0")/env.sh"
snap="$1"; what="$2"; mode="${3:-}"
case "$mode" in ""|--rollback|--untrusted) ;; *) echo "unknown option $mode" >&2; exit 2 ;; esac
[ -z "$mode" ] || [ "$what" = states ] || { echo "$mode applies to state restores only" >&2; exit 2; }
listing=$(snapshot_listing)
t=$(snap_time "$listing" "$snap")
[ -n "$t" ] || { echo "REFUSED: no snapshot $snap" >&2; exit 5; }
if ! digests=$(state_digests "$snap"); then echo "REFUSED: cannot read digests of $snap" >&2; exit 5; fi
off_baseline=""
for s in network app; do
  want=$(ledger_latest "$s" | awk '{print $2}')
  [ -n "$want" ] && [ "$(awk -v st="$s" '$1 == st { print $2 }' <<< "$digests")" = "$want" ] || off_baseline+="$s "
done
note=""
case "$mode" in
  --rollback)
    bad=$(changed_in "$snap" "$t")
    [ -z "$bad" ] || { echo "REFUSED: $snap did not match the apply log at its own time ($bad)" >&2; exit 4; }
    note="rollback-restore:$snap" ;;
  --untrusted) note="untrusted-restore:$snap" ;;
  *) [ -z "$off_baseline" ] || { echo "REFUSED: $snap is not the current baseline ($off_baseline); use --rollback for an older one" >&2; exit 4; } ;;
esac
rst=$(mktemp -d /dev/shm/tfstate-restore.XXXXXX); trap 'rm -rf "$rst"' EXIT
sub=state; [ "$what" = ci ] && sub=ci
pk at "$STORE" restore -to "$rst" "$snap:$STAGE/$sub" >/dev/null
want=app.tfstate; [ "$what" = ci ] && want=variables.json
f=$(find "$rst" -type f -name "$want" | head -1); [ -n "$f" ] || { echo "nothing restored" >&2; exit 1; }
src=$(dirname "$f")
if [ "$what" = states ]; then
  n="$ROOT/stacks/network/terraform.tfstate"
  cp "$src/network.tfstate" "$n.restore"
  mv "$n.restore" "$n"
  aws --endpoint-url "$S3_ENDPOINT" s3 cp --quiet "$src/app.tfstate" s3://tfstate/app/terraform.tfstate
  if [ -n "$note" ]; then
    for s in network app; do
      printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$s" "$(jq .serial "$src/$s.tfstate")" \
        "$(sha256sum < "$src/$s.tfstate" | cut -c1-64)" "$note" >> "$LEDGER"
    done
  fi
else
  CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" import < "$src/variables.json"
fi
