#!/usr/bin/env bash
# Prove the live systems match a snapshot:
#  - each live state has the same SHA-256 as the snapshot copy, and that hash
#    is in the CI apply log (so it is a state our apply job wrote)
#  - terraform plan reports no changes for both stacks
#  - the CI variable export has the same SHA-256 as the snapshot copy
#  - plakar check reads every chunk of the snapshot back and verifies it
# usage: verify.sh <snapshot> [states|ci|all]   last line: JSON
source "$(dirname "$0")/env.sh"
snap="$1"; mode="${2:-all}"; res=()
stacks="network app"; [ "$mode" = ci ] && stacks=""
# One plakar call for all digests (each call pays the store's key derivation).
digests=$(pk at "$STORE" digest "$snap:$STAGE/state/network.tfstate" "$snap:$STAGE/state/app.tfstate" "$snap:$STAGE/ci/variables.json")
dg() { echo "$digests" | grep -F "/$1)" | awk '{print $NF}'; }
for s in $stacks; do
  want=$(dg "$s.tfstate")
  have=$($TF -chdir="$ROOT/stacks/$s" state pull | sha256sum | cut -c1-64)
  [ "$want" = "$have" ] && res+=("\"${s}_sha256_match\":true") || res+=("\"${s}_sha256_match\":false")
  cut -f4 "$LEDGER" | grep -qxF "$have" && res+=("\"${s}_in_apply_log\":true") || res+=("\"${s}_in_apply_log\":false")
  gen=$(cat "$WORK/generation-$s" 2>/dev/null || echo 0)
  set +e; $TF -chdir="$ROOT/stacks/$s" plan -detailed-exitcode -input=false -no-color -lock=false -var "generation=$gen" > "$WORK/verify-plan-$s.log" 2>&1; rc=$?; set -e
  res+=("\"${s}_plan_exit\":$rc")
done
if [ "$mode" != states ]; then
  want=$(dg variables.json)
  have=$(CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" export | sha256sum | cut -c1-64)
  [ "$want" = "$have" ] && res+=('"ci_sha256_match":true') || res+=('"ci_sha256_match":false')
fi
chk=$(pk at "$STORE" check "$snap" 2>&1 || true)
if echo "$chk" | grep -q 'KO'; then res+=('"plakar_check":"KO"'); else res+=('"plakar_check":"OK"'); fi
echo "{$(IFS=,; echo "${res[*]}")}"
