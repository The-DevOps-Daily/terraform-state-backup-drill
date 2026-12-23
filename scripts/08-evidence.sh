#!/usr/bin/env bash
# Untimed evidence for the write-up, run after run-all.sh: what Terraform plans
# when both states are gone, and one delete -> restore -> verify session.
# Writes results/evidence/delete-plans-summary.txt, session.txt and copies-check.txt.
source "$(dirname "$0")/env.sh"
ev="$ROOT/results/evidence"; mkdir -p "$ev"
snap=$(newest_good)
bash "$ROOT/scripts/break.sh" delete > /dev/null
plan_summary() {
  gen=$(cat "$WORK/generation-$1")
  $TF -chdir="$ROOT/stacks/$1" plan -no-color -input=false -lock=false -var "generation=$gen" 2>&1 \
    | grep -E 'Plan:|Error:' | sort -u || true
}
{
  echo "== network plan, both states deleted"; plan_summary network
  echo "== app plan, both states deleted"; plan_summary app
  # Put only the network state back, to see the app plan with just its S3 state gone.
  rst=$(mktemp -d /dev/shm/evidence.XXXXXX); trap 'rm -rf "$rst"' EXIT
  pk at "$STORE" restore -to "$rst" "$snap:$STAGE/state" >/dev/null
  cp "$(find "$rst" -name network.tfstate)" "$ROOT/stacks/network/terraform.tfstate"; rm -rf "$rst"
  echo "== app plan, only the app state (S3) deleted"; plan_summary app
} > "$ev/delete-plans-summary.txt"
{
  echo '$ bash scripts/scheduled.sh'; { bash "$ROOT/scripts/scheduled.sh" 2>&1 || echo "(exit $?)"; }
  echo "\$ bash scripts/restore.sh $snap states"; bash "$ROOT/scripts/restore.sh" "$snap" states 2>&1
  echo "\$ bash scripts/verify.sh $snap states"; { bash "$ROOT/scripts/verify.sh" "$snap" states 2>&1 || true; } | tail -1 | jq .
} > "$ev/session.txt"
cat "$ev/delete-plans-summary.txt" "$ev/session.txt"
# The copies: a second sync sends nothing new, and plakar check reads every
# snapshot in the ptar back.
{
  echo "\$ plakar version"; plakar version 2>&1 | grep plakar/
  echo "\$ plakar at <primary> sync to @offsite   # second time"; pk at "$STORE" sync to @offsite </dev/null 2>&1 | grep -E 'completed|synchroniz' | tail -1
  echo "\$ plakar at <ptar> check"; out=$(pk at "$PTAR" check 2>&1 || true)
  echo "snapshots in ptar: $(pk at "$PTAR" ls | snap_lines | wc -l), lines with OK: $(grep -c 'OK' <<< "$out"), lines with KO: $(grep -c 'KO' <<< "$out")"
} > "$ev/copies-check.txt"
cat "$ev/copies-check.txt"
# Sizes of the backed-up files and the store's key-derivation settings.
{
  echo "network_state_bytes=$($TF -chdir="$ROOT/stacks/network" state pull | wc -c)"
  echo "app_state_bytes=$($TF -chdir="$ROOT/stacks/app" state pull | wc -c)"
  echo "ci_export_bytes=$(CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" export | wc -c)"
  echo "\$ plakar info (encryption section)"
  pk at "$STORE" info 2>&1 | sed -n '/^Encryption:/,/^Snapshots:/p' | grep -vE 'Canary|Salt:'
} > "$ev/sizes-and-kdf.txt"
cat "$ev/sizes-and-kdf.txt"
