#!/usr/bin/env bash
# The scheduled job: back up, then check the new snapshot against the apply
# log. Exits non-zero (alert) if the backup was refused or the newest snapshot
# is not what the apply job last wrote. Last line: the detector's JSON, or
# {"backup_refused":true} when there was nothing safe to snapshot.
# cron: */15 * * * * cd /srv/tfstate-backup && bash scripts/scheduled.sh || alert
source "$(dirname "$0")/env.sh"
rc=0; bash "$ROOT/scripts/backup.sh" scheduled >&2 || rc=$?
if [ "$rc" = 3 ]; then
  # Refused: the states or the variables are empty. Still report the newest good snapshot.
  out=$(bash "$ROOT/scripts/detect.sh" 2>&1) || true
  tail -1 <<< "$out" | jq -c '{backup_refused: true, last_good}'
  exit 3
fi
[ "$rc" = 0 ] || exit 1
bash "$ROOT/scripts/detect.sh"
