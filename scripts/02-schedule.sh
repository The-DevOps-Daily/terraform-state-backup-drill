#!/usr/bin/env bash
# Simulate a day of normal work: N cycles of "CI applies a small change to both
# stacks, then the scheduled backup runs". Every 6th cycle also rotates one CI
# variable. Records timings and store growth in results/schedule.jsonl.
# usage: 02-schedule.sh <cycles> [first-generation]
source "$(dirname "$0")/env.sh"
n="${1:-24}"; first="${2:-1}"
mkdir -p "$ROOT/results"
out="$ROOT/results/schedule.jsonl"
for g in $(seq "$first" $((first + n - 1))); do
  clear_plakar_cache
  t0=$(now_ms)
  bash "$ROOT/scripts/apply.sh" network "$g" >/dev/null
  bash "$ROOT/scripts/apply.sh" app "$g" >/dev/null
  if [ $((g % 6)) -eq 0 ]; then CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" rotate "$g" >/dev/null; fi
  t1=$(now_ms)
  snap=$(bash "$ROOT/scripts/backup.sh" scheduled | tail -1)
  t2=$(now_ms)
  store_bytes=$(du -sb "$STORE" | cut -f1)
  net_bytes=$($TF -chdir="$ROOT/stacks/network" state pull | wc -c)
  app_bytes=$($TF -chdir="$ROOT/stacks/app" state pull | wc -c)
  ci_bytes=$(CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" export | wc -c)
  printf '{"generation":%d,"snapshot":"%s","apply_ms":%d,"backup_ms":%d,"store_bytes":%d,"set_bytes":%d}\n' \
    "$g" "$snap" $((t1 - t0)) $((t2 - t1)) "$store_bytes" $((net_bytes + app_bytes + ci_bytes)) | tee -a "$out"
done
