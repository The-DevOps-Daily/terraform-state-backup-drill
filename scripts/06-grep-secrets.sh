#!/usr/bin/env bash
# Where can someone with disk or bucket access read the secrets? Read the S3
# state object with the bucket credentials, then search every Plakar
# location for two known dummy values: the CI canary variable and the
# "orders" database password from the app state. As a control, the same
# latest snapshot is also synced into a plaintext Plakar store, to show that
# compression alone does not hide the values. Writes results/secrets-grep.json.
source "$(dirname "$0")/env.sh"
canary=$(cat "$WORK/secrets/canary")
password=$($TF -chdir="$ROOT/stacks/app" state pull | jq -r '.resources[] | select(.type=="random_password") | .instances[] | select(.index_key=="orders") | .attributes.result')
tmpd=$(mktemp -d /dev/shm/plaintext-control.XXXXXX); trap 'rm -rf "$tmpd"' EXIT
plain="$tmpd/store"
snap=$(latest_snapshot)
[ -n "$snap" ] || { echo "no snapshot" >&2; exit 1; }
[ -n "$password" ] && [ "$password" != null ] && [ -n "$canary" ] || { echo "missing search values" >&2; exit 1; }
PLAKAR_INSECURE_PLAINTEXT=1 plakar at "$plain" create -plaintext >/dev/null 2>&1
# The control must hold the snapshot, or a zero there would mean nothing.
PLAKAR_INSECURE_PLAINTEXT=1 pk at "$STORE" sync "$snap" to "$plain" </dev/null >/dev/null 2>&1
PLAKAR_INSECURE_PLAINTEXT=1 plakar at "$plain" ls | snap_lines | awk '{print $2}' | grep -qx "$snap" || { echo "control sync failed" >&2; exit 1; }
hits() {  # files under $1 containing $2; a read error ends the script instead of counting 0
  [ -e "$1" ] || { echo "missing $1" >&2; return 1; }
  local out rc=0; out=$(grep -r -a -l -F -e "$2" "$1") || rc=$?
  [ "$rc" -le 1 ] || { echo "grep failed on $1" >&2; return 1; }
  grep -c . <<< "$out" || true
}
# Count first, in plain assignments, so a failure stops the script under set -e.
declare -A pw cn
for loc in "ci_store:$WORK/ci-store" "plakar_primary:$STORE" "plakar_offsite:$OFFSITE" "ptar:$PTAR" "plaintext_plakar_control:$plain"; do
  name="${loc%%:*}"; path="${loc#*:}"
  n=$(hits "$path" "$password"); pw[$name]=$n
  n=$(hits "$path" "$canary"); cn[$name]=$n
done
{
  echo "{"
  # Anyone holding the bucket credentials reads the state object as JSON.
  obj=$(aws --endpoint-url "$S3_ENDPOINT" s3 cp s3://tfstate/app/terraform.tfstate -)
  [ -n "$obj" ] || { echo "could not read the S3 object" >&2; exit 1; }
  printf '  "%s": {"password_readable": %s, "canary_readable": %s},\n' "s3_state_object_via_api" \
    "$( [ "$(grep -cF -e "$password" <<< "$obj")" -gt 0 ] && echo true || echo false)" \
    "$( [ "$(grep -cF -e "$canary" <<< "$obj")" -gt 0 ] && echo true || echo false)"
  for name in ci_store plakar_primary plakar_offsite ptar plaintext_plakar_control; do
    printf '  "%s": {"files_with_password": %d, "files_with_canary": %d},\n' "$name" "${pw[$name]}" "${cn[$name]}"
  done
  printf '  "snapshot": "%s"\n}\n' "$snap"
} | tee "$ROOT/results/secrets-grep.json"
