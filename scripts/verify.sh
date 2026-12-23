#!/usr/bin/env bash
# Prove the live systems match a snapshot:
#  - the raw bytes in place (the local state file, the S3 object) have the same
#    SHA-256 as the snapshot copy
#  - `terraform state pull` of each stack has that SHA-256 too, and it equals
#    the newest trusted apply-log entry for the stack (restore.sh does not
#    write the log for a normal restore, so this is the apply job's own record)
#  - terraform plan reports no changes for both stacks
#  - the CI variable export has the same SHA-256 as the snapshot copy
#  - plakar check of the snapshot exits 0, prints OK and no KO
# Anything that cannot be read counts as a failed check. Prints JSON, and
# exits 1 if any check failed.
# usage: verify.sh <snapshot> [states|ci|all]
source "$(dirname "$0")/env.sh"
snap="$1"; mode="${2:-all}"; res=(); failed=0
stacks="network app"; [ "$mode" = ci ] && stacks=""
add() { res+=("\"$1\":$2"); case "$2" in true|0|'"OK"') ;; *) failed=1 ;; esac; }
eq() { [ -n "$1" ] && [ "$1" = "$2" ] && echo true || echo false; }
# One plakar call for all digests (each call opens the encrypted store).
digests=$(pk at "$STORE" digest "$snap:$STAGE/state/network.tfstate" "$snap:$STAGE/state/app.tfstate" "$snap:$STAGE/ci/variables.json") || digests=""
dg() {  # exactly one 64-hex digest for the file, or nothing
  local m; m=$(grep -F "/$1) = " <<< "$digests" | grep -oE '[0-9a-f]{64}$' || true)
  [ "$(grep -c . <<< "$m")" = 1 ] && echo "$m" || true
}
for s in $stacks; do
  want=$(dg "$s.tfstate")
  if [ "$s" = network ]; then
    raw=$(sha256sum < "$ROOT/stacks/network/terraform.tfstate" | cut -c1-64) || raw=""
  else
    raw=$(aws --endpoint-url "$S3_ENDPOINT" s3 cp s3://tfstate/app/terraform.tfstate - | sha256sum | cut -c1-64) || raw=""
  fi
  add "${s}_raw_sha256_match" "$(eq "$want" "$raw")"
  pulled=$($TF -chdir="$ROOT/stacks/$s" state pull | sha256sum | cut -c1-64) || pulled=""
  add "${s}_pull_sha256_match" "$(eq "$want" "$pulled")"
  add "${s}_matches_apply_log" "$(eq "$(ledger_latest "$s" | awk '{print $2}')" "$pulled")"
  gen=$(cat "$WORK/generation-$s" 2>/dev/null || echo 0)
  set +e; $TF -chdir="$ROOT/stacks/$s" plan -detailed-exitcode -input=false -no-color -lock=false -var "generation=$gen" > "$WORK/verify-plan-$s.log" 2>&1; rc=$?; set -e
  add "${s}_plan_exit" "$rc"
done
if [ "$mode" != states ]; then
  have=$(CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" export | sha256sum | cut -c1-64) || have=""
  add ci_sha256_match "$(eq "$(dg variables.json)" "$have")"
fi
set +e; chk=$(pk at "$STORE" check "$snap" 2>&1); crc=$?; set -e
if [ "$crc" -eq 0 ] && grep -q 'OK' <<< "$chk" && ! grep -q 'KO' <<< "$chk"; then add plakar_check '"OK"'; else add plakar_check "\"FAIL exit $crc\""; fi
echo "{$(IFS=,; echo "${res[*]}")}"
exit "$failed"
