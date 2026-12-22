#!/usr/bin/env bash
# Restore the exact bytes from one snapshot, after checking that snapshot
# against the apply log as of its own time (changed_in in env.sh). A snapshot
# that fails is refused and nothing is written, the log included. With
# --untrusted it is restored anyway and logged as "untrusted-restore", which
# ledger_latest ignores, so detect.sh and verify.sh keep flagging it.
# One `plakar restore` pulls the files into a private tmpfs directory, then each
# goes back in its place: the local state file, the S3 object, the CI store.
# usage: restore.sh <snapshot> <states|ci> [--untrusted]
source "$(dirname "$0")/env.sh"
snap="$1"; what="$2"; untrusted=""; [ "${3:-}" = "--untrusted" ] && untrusted=1
bad=$(changed_in "$snap" "$(snap_time "$(snapshot_listing)" "$snap")")
if [ -n "$bad" ] && [ -z "$untrusted" ]; then
  echo "REFUSED: snapshot $snap does not match the apply log ($bad)" >&2; exit 4
fi
note="restore:$snap"; [ -n "$bad" ] && note="untrusted-restore:$snap"
rst=$(mktemp -d /dev/shm/tfstate-restore.XXXXXX); trap 'rm -rf "$rst"' EXIT
sub=state; [ "$what" = ci ] && sub=ci
pk at "$STORE" restore -to "$rst" "$snap:$STAGE/$sub" >/dev/null
want=app.tfstate; [ "$what" = ci ] && want=variables.json
f=$(find "$rst" -type f -name "$want" | head -1); [ -n "$f" ] || { echo "nothing restored" >&2; exit 1; }
src=$(dirname "$f")
if [ "$what" = states ]; then
  n="$ROOT/stacks/network/terraform.tfstate"
  cp "$src/network.tfstate" "$n.restore" && mv "$n.restore" "$n"
  aws --endpoint-url "$S3_ENDPOINT" s3 cp --quiet "$src/app.tfstate" s3://tfstate/app/terraform.tfstate
  for s in network app; do
    printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$s" "$(jq .serial "$src/$s.tfstate")" \
      "$(sha256sum < "$src/$s.tfstate" | cut -c1-64)" "$note" >> "$LEDGER"
  done
else
  CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" import < "$src/variables.json"
fi
