#!/usr/bin/env bash
# Break, detect, restore, verify. Rounds of delete -> tamper -> rollback -> wipe, timed.
# Appends one JSON line per run to results/drills.jsonl, stamped with a hash
# of the code so the summary refuses to mix runs from different code.
# usage: 03-drill.sh <rounds>
source "$(dirname "$0")/env.sh"
rounds="${1:-8}"
out="$ROOT/results/drills.jsonl"; ev="$ROOT/results/evidence"; mkdir -p "$ev"
stamp=$(cat "$ROOT"/scripts/*.sh "$ROOT"/tools/ci_vars.py "$ROOT"/stacks/*/main.tf "$ROOT"/stacks/app/.terraform.lock.hcl | sha256sum | cut -c1-12)
latest() { latest_snapshot; }
plans() {  # what Terraform would do right now (evidence, first round only, secrets redacted)
  for s in network app; do
    gen=$(cat "$WORK/generation-$s" 2>/dev/null || echo 0)
    { $TF -chdir="$ROOT/stacks/$s" plan -no-color -input=false -lock=false -var "generation=$gen" 2>&1 || true; } | redact_secrets > "$ev/$1-plan-$s.txt"
  done
}
for r in $(seq 1 "$rounds"); do
  for sc in delete tamper rollback wipe; do
    clear_plakar_cache
    good=$(latest)
    bash "$ROOT/scripts/break.sh" "$sc" >/dev/null
    [ "$r" = 1 ] && [ "$sc" != wipe ] && plans "$sc"
    # Detect: the scheduled job runs (backup, then the detector).
    t0=$(now_ms)
    set +e; bash "$ROOT/scripts/scheduled.sh" > "$WORK/drill-detect.log" 2> "$WORK/drill-backup.log"; src_rc=$?; set -e
    td=$(now_ms)
    det=$(tail -1 "$WORK/drill-detect.log")
    src=$(jq -r '.last_good // empty' <<< "$det")
    if [ "$sc" = tamper ] || [ "$sc" = rollback ]; then
      [ "$r" = 1 ] && cp "$WORK/drill-detect.log" "$ev/$sc-detect.txt"
      found=$(jq -c '.changed // []' <<< "$det")
    else
      [ "$r" = 1 ] && cp "$WORK/drill-backup.log" "$ev/$sc-backup-refused.txt"
      found=$(jq -c '{backup_refused: (.backup_refused // false)}' <<< "$det")
    fi
    # Untimed: restoring the snapshot that holds the edited state must be refused.
    refused=null
    if [ "$sc" = tamper ] || [ "$sc" = rollback ]; then
      set +e; why=$(bash "$ROOT/scripts/restore.sh" "$(jq -r .latest <<< "$det")" states 2>&1 >/dev/null); rrc=$?; set -e
      # Exit 4 with the baseline message: refused by the guard, not by a read error.
      refused=$([ "$rrc" = 4 ] && grep -q 'is not the current baseline' <<< "$why" && echo true || echo false)
    fi
    t1=$(now_ms)
    case "$sc" in
      wipe) bash "$ROOT/scripts/restore.sh" "$src" ci > /dev/null ;;
      *)    bash "$ROOT/scripts/restore.sh" "$src" states > /dev/null ;;
    esac
    t2=$(now_ms)
    mode=states; [ "$sc" = wipe ] && mode=ci
    set +e; ver=$(bash "$ROOT/scripts/verify.sh" "$src" "$mode" | tail -1); vrc=$?; set -e
    t3=$(now_ms)
    printf '{"stamp":"%s","round":%d,"scenario":"%s","restored_from":"%s","expected_good":"%s","scheduled_exit":%d,"detected":%s,"bad_snapshot_restore_refused":%s,"detect_ms":%d,"restore_ms":%d,"verify_ms":%d,"verify_exit":%d,"verify":%s}\n' \
      "$stamp" "$r" "$sc" "$src" "$good" "$src_rc" "$found" "$refused" $((td - t0)) $((t2 - t1)) $((t3 - t2)) "$vrc" "$ver" | tee -a "$out"
    bash "$ROOT/scripts/backup.sh" scheduled > /dev/null   # clean snapshot before the next run
  done
done
