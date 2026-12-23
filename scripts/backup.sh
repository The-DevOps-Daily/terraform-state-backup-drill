#!/usr/bin/env bash
# One scheduled backup: pull both states, export the CI variables, copy the
# stack configs and lock files, and take ONE Plakar snapshot of the set.
# Plaintext only ever sits in tmpfs (/dev/shm) and is removed afterwards.
# usage: backup.sh [tag]   prints the snapshot id on the last line
source "$(dirname "$0")/env.sh"
tag="${1:-scheduled}"
# One backup at a time: cron and the apply job share the staging directory.
exec 9> "$WORK/backup.lock"
flock -w 300 9 || { echo "another backup is still running" >&2; exit 1; }
# Fixed path so snapshots address files the same way every time. mkdir fails if
# anything already sits there that we could not remove, so the job stops
# instead of writing into a directory someone else made.
rm -rf "$STAGE" 2>/dev/null || true
mkdir -m 700 "$STAGE"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/state" "$STAGE/ci" "$STAGE/config/network" "$STAGE/config/app"
$TF -chdir="$ROOT/stacks/network" state pull > "$STAGE/state/network.tfstate"
$TF -chdir="$ROOT/stacks/app" state pull > "$STAGE/state/app.tfstate"
CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" export > "$STAGE/ci/variables.json"
# Guards: never replace a good history with an empty state or an empty store.
for s in network app; do
  n=$(jq '.resources | length' "$STAGE/state/$s.tfstate" 2>/dev/null || true); n=${n:-0}
  [ "$n" -gt 0 ] || { echo "REFUSED: $s state is empty or missing" >&2; exit 3; }
done
n=$(jq length "$STAGE/ci/variables.json")
[ "$n" -gt 0 ] || { echo "REFUSED: CI variable store is empty" >&2; exit 3; }
for s in network app; do
  cp "$ROOT/stacks/$s/main.tf" "$STAGE/config/$s/"
  [ -f "$ROOT/stacks/$s/.terraform.lock.hcl" ] && cp "$ROOT/stacks/$s/.terraform.lock.hcl" "$STAGE/config/$s/"
done
out=$(pk at "$STORE" backup -no-progress -tag "$tag" -name tfstate-and-ci "$STAGE" 2>&1)
echo "$out" | grep -q 'backup completed' || { echo "$out" >&2; exit 1; }
echo "$out" | grep 'backup completed' | tail -1 | cut -d: -f1
