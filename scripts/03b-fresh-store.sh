#!/usr/bin/env bash
# After the drill: delete the drill's primary store (its results are in
# results/) and build a fresh one from 10 more apply + backup cycles, so the
# copy and total-loss steps fit in about 200 MB of disk.
# usage: 03b-fresh-store.sh [cycles]
source "$(dirname "$0")/env.sh"
n="${1:-10}"
clear_plakar_cache
rm -rf "$STORE" "$OFFSITE"
pk at "$STORE" create; pk at "$OFFSITE" create
first=$(( $(cat "$WORK/generation-app") + 1 ))
for g in $(seq "$first" $((first + n - 1))); do
  bash "$ROOT/scripts/apply.sh" network "$g" >/dev/null
  bash "$ROOT/scripts/apply.sh" app "$g" >/dev/null
  bash "$ROOT/scripts/backup.sh" scheduled >/dev/null
done
clear_plakar_cache
echo "fresh store: $(pk at "$STORE" ls | snap_lines | wc -l) snapshots, $(du -sh "$STORE" | cut -f1)"
