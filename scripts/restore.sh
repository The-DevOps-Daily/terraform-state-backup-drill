#!/usr/bin/env bash
# Restore the exact bytes from one snapshot. One `plakar restore` pulls the set
# into tmpfs, then each file goes back in its place: the local state file, the
# S3 object, the CI variable store. The tmpfs copy is removed at the end.
# usage: restore.sh <snapshot> <states|ci>
source "$(dirname "$0")/env.sh"
snap="$1"; what="$2"
rst="/dev/shm/tfstate-restore"; rm -rf "$rst"; mkdir -p "$rst"; chmod 700 "$rst"
trap 'rm -rf "$rst"' EXIT
sub=state; [ "$what" = ci ] && sub=ci
pk at "$STORE" restore -to "$rst" "$snap:$STAGE/$sub" >/dev/null
want=app.tfstate; [ "$what" = ci ] && want=variables.json
src=$(dirname "$(find "$rst" -type f -name "$want" | head -1)")
if [ "$what" = states ]; then
  f="$ROOT/stacks/network/terraform.tfstate"
  cp "$src/network.tfstate" "$f.restore" && mv "$f.restore" "$f"
  aws --endpoint-url "$S3_ENDPOINT" s3 cp --quiet "$src/app.tfstate" s3://tfstate/app/terraform.tfstate
else
  CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" import < "$src/variables.json"
fi
