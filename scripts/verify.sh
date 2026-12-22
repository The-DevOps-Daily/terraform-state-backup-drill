#!/usr/bin/env bash
# Prove the live systems match a snapshot:
#  - each live state has the same SHA-256 as the snapshot copy, and equals the
#    newest entry for its stack in the CI apply log
#  - terraform plan reports no changes for both stacks
#  - the CI variable export has the same SHA-256 as the snapshot copy
#  - plakar check reads every chunk of the snapshot back and verifies it
# Anything that cannot be read counts as a failed check.
# usage: verify.sh <snapshot> [states|ci|all]   last line: JSON
source "$(dirname "$0")/env.sh"
snap="$1"; mode="${2:-all}"; res=()
stacks="network app"; [ "$mode" = ci ] && stacks=""
# One plakar call for all digests (each call pays the store's key derivation).
digests=$(pk at "$STORE" digest "$snap:$STAGE/state/network.tfstate" "$snap:$STAGE/state/app.tfstate" "$snap:$STAGE/ci/variables.json") || digests=""
dg() {  # exactly one 64-hex digest for the file, or nothing
  local m; m=$(grep -F "/$1) = " <<< "$digests" | grep -oE '[0-9a-f]{64}$' || true)
  [ "$(grep -c . <<< "$m")" = 1 ] && echo "$m" || true
}
for s in $stacks; do
  want=$(dg "$s.tfstate")
  have=$($TF -chdir="$ROOT/stacks/$s" state pull | sha256sum | cut -c1-64) || have=""
  res+=("\"${s}_sha256_match\":$( [ -n "$want" ] && [ "$want" = "$have" ] && echo true || echo false)")
  logged=$(ledger_latest "$s" | awk '{print $2}')
  res+=("\"${s}_matches_apply_log\":$( [ -n "$logged" ] && [ "$logged" = "$have" ] && echo true || echo false)")
  gen=$(cat "$WORK/generation-$s" 2>/dev/null || echo 0)
  set +e; $TF -chdir="$ROOT/stacks/$s" plan -detailed-exitcode -input=false -no-color -lock=false -var "generation=$gen" > "$WORK/verify-plan-$s.log" 2>&1; rc=$?; set -e
  res+=("\"${s}_plan_exit\":$rc")
done
if [ "$mode" != states ]; then
  want=$(dg variables.json)
  have=$(CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" export | sha256sum | cut -c1-64) || have=""
  res+=("\"ci_sha256_match\":$( [ -n "$want" ] && [ "$want" = "$have" ] && echo true || echo false)")
fi
set +e; chk=$(pk at "$STORE" check "$snap" 2>&1); crc=$?; set -e
if [ "$crc" -eq 0 ] && ! grep -q 'KO' <<< "$chk"; then res+=('"plakar_check":"OK"'); else res+=("\"plakar_check\":\"FAIL exit $crc\""); fi
echo "{$(IFS=,; echo "${res[*]}")}"
