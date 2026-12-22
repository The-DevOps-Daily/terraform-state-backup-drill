#!/usr/bin/env bash
# Break, detect, restore, verify. Rounds of delete -> tamper -> rollback -> wipe, timed.
# Appends one JSON line per run to results/drills.jsonl, stamped with a hash
# of the code so the summary refuses to mix runs from different code.
# usage: 03-drill.sh <rounds>
source "$(dirname "$0")/env.sh"
rounds="${1:-10}"
out="$ROOT/results/drills.jsonl"; ev="$ROOT/results/evidence"; mkdir -p "$ev"
stamp=$(cat "$ROOT"/scripts/*.sh "$ROOT"/tools/ci_vars.py "$ROOT"/stacks/*/main.tf "$ROOT"/stacks/app/.terraform.lock.hcl | sha256sum | cut -c1-12)
redact() { sed -E 's/("(result|bcrypt_hash)": ")[^"]+"/\1<redacted>"/g'; }
latest() { latest_snapshot; }
plans() {  # save what Terraform would do right now (evidence, first round only)
  for s in network app; do
    gen=$(cat "$WORK/generation-$s" 2>/dev/null || echo 0)
    $TF -chdir="$ROOT/stacks/$s" plan -no-color -input=false -lock=false -var "generation=$gen" 2>&1 | redact \
      | grep -vE '^\s*$' | grep -E 'will be|must be|Plan:|Changes to Outputs|egress_cidrs|Error|203\.0\.113|^\s+[~+-] ' | head -40 > "$ev/$1-plan-$s.txt" || true
  done
}
for r in $(seq 1 "$rounds"); do
  for sc in delete tamper rollback wipe; do
    clear_plakar_cache
    good=$(latest)
    bash "$ROOT/scripts/break.sh" "$sc" >/dev/null
    [ "$r" = 1 ] && [ "$sc" != wipe ] && plans "$sc"
    # Detect: the next scheduled backup runs.
    t0=$(now_ms); set +e
    bash "$ROOT/scripts/backup.sh" scheduled > "$WORK/drill-backup.log" 2>&1; brc=$?; set -e
    # Then the detector picks the newest snapshot that matches the apply log.
    bash "$ROOT/scripts/detect.sh" > "$WORK/drill-detect.log" 2>&1
    det=$(tail -1 "$WORK/drill-detect.log"); src=$(echo "$det" | jq -r .last_good)
    if [ "$sc" = tamper ] || [ "$sc" = rollback ]; then
      [ "$r" = 1 ] && redact < "$WORK/drill-detect.log" > "$ev/$sc-detect.txt"
      found=$(echo "$det" | jq -c .changed)
    else
      [ "$r" = 1 ] && cp "$WORK/drill-backup.log" "$ev/$sc-backup-refused.txt"
      found="\"backup exit $brc\""
    fi
    td=$(now_ms)
    # Untimed: restoring the snapshot that holds the edited state must be refused.
    refused=null
    if [ "$sc" = tamper ] || [ "$sc" = rollback ]; then
      set +e; bash "$ROOT/scripts/restore.sh" "$(echo "$det" | jq -r .latest)" states > /dev/null 2>&1; rrc=$?; set -e
      refused=$([ "$rrc" = 4 ] && echo true || echo false)
    fi
    t1=$(now_ms)
    case "$sc" in
      delete) bash "$ROOT/scripts/restore.sh" "$src" states > /dev/null ;;
      tamper|rollback) bash "$ROOT/scripts/restore.sh" "$src" states > /dev/null ;;
      wipe)   bash "$ROOT/scripts/restore.sh" "$src" ci > /dev/null ;;
    esac
    t2=$(now_ms)
    mode=states; [ "$sc" = wipe ] && mode=ci
    ver=$(bash "$ROOT/scripts/verify.sh" "$src" "$mode" | tail -1)
    t3=$(now_ms)
    printf '{"stamp":"%s","round":%d,"scenario":"%s","restored_from":"%s","expected_good":"%s","detected":%s,"bad_snapshot_restore_refused":%s,"detect_ms":%d,"restore_ms":%d,"verify_ms":%d,"verify":%s}\n' \
      "$stamp" "$r" "$sc" "$src" "$good" "$found" "$refused" $((td - t0)) $((t2 - t1)) $((t3 - t2)) "$ver" | tee -a "$out"
    bash "$ROOT/scripts/backup.sh" scheduled > /dev/null   # clean snapshot before the next run
  done
done
