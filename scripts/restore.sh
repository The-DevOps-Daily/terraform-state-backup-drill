#!/usr/bin/env bash
# Restore the exact bytes from one snapshot. One `plakar restore` pulls the set
# into a private tmpfs directory, then each file goes back in its place: the
# local state file, the S3 object, the CI variable store. A state restore is a
# sanctioned change, so it is logged like an apply.
# usage: restore.sh <snapshot> <states|ci>
source "$(dirname "$0")/env.sh"
snap="$1"; what="$2"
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
    printf '%s\t%s\t%s\t%s\trestore:%s\n' "$(date -u +%FT%TZ)" "$s" "$(jq .serial "$src/$s.tfstate")" \
      "$(sha256sum < "$src/$s.tfstate" | cut -c1-64)" "$snap" >> "$LEDGER"
  done
else
  CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" import < "$src/variables.json"
fi
