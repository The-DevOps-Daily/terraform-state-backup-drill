#!/usr/bin/env bash
# The whole experiment from a clean slate, in order. About 1.5 hours on a Raspberry Pi 4.
# Keeps .work/ under about 200 MB.
source "$(dirname "$0")/env.sh"
S="$ROOT/scripts"
bash "$S/99-clean.sh"
rm -rf "$ROOT/results"; mkdir -p "$ROOT/results"
{
  echo "date_utc=$(date -u +%FT%TZ)"
  echo "terraform=$($TF version -json | jq -r .terraform_version)"
  echo "plakar=$(plakar version 2>&1 | grep -m1 plakar/)"
  echo "seaweedfs=$(weed version 2>&1 | grep -oE '[0-9]+\.[0-9]+ [0-9a-f]{40}' | head -1)"
  echo "host=$(tr -d '\0' < /proc/device-tree/model 2>/dev/null || uname -m), $(nproc) cores, $(free -m | awk '/Mem:/{printf "%.1f", $2/1024}') GB RAM"
} > "$ROOT/results/versions.txt"
bash "$S/01-up.sh"
bash "$S/backup.sh" initial
bash "$S/02-schedule.sh" "${CYCLES:-12}" 1
bash "$S/03-drill.sh" "${ROUNDS:-8}"
bash "$S/03b-fresh-store.sh" 10
bash "$S/04-offline.sh" "${OFFLINE_RUNS:-5}"
clear_plakar_cache
bash "$S/05-open-cost.sh"
bash "$S/06-grep-secrets.sh"
bash "$S/07-state-push-check.sh"
bash "$S/08-evidence.sh"
clear_plakar_cache
python3 "$ROOT/tools/summarize.py"
