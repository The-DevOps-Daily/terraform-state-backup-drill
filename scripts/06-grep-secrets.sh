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
snap=$(pk at "$STORE" ls -name tfstate-and-ci | sort | tail -1 | awk '{print $2}')
PLAKAR_INSECURE_PLAINTEXT=1 plakar at "$plain" create -plaintext >/dev/null 2>&1
PLAKAR_INSECURE_PLAINTEXT=1 pk at "$STORE" sync "$snap" to "$plain" >/dev/null 2>&1 || true
hits() { grep -r -a -l -F -e "$2" "$1" 2>/dev/null | wc -l; }
{
  echo "{"
  # Anyone holding the bucket credentials reads the state object as JSON.
  obj=$(aws --endpoint-url "$S3_ENDPOINT" s3 cp s3://tfstate/app/terraform.tfstate -)
  printf '  "%s": {"password_readable": %s},\n' "s3_state_object_via_api" "$( [ "$(grep -cF -e "$password" <<< "$obj")" -gt 0 ] && echo true || echo false)"
  for loc in "ci_store:$WORK/ci-store" "plakar_primary:$STORE" \
             "plakar_offsite:$OFFSITE" "ptar:$PTAR" "plaintext_plakar_control:$plain"; do
    name="${loc%%:*}"; path="${loc#*:}"
    printf '  "%s": {"files_with_password": %d, "files_with_canary": %d},\n' "$name" "$(hits "$path" "$password")" "$(hits "$path" "$canary")"
  done
  printf '  "snapshot": "%s"\n}\n' "$snap"
} | tee "$ROOT/results/secrets-grep.json"
