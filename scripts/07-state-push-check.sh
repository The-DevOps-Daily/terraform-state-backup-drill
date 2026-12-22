#!/usr/bin/env bash
# Restoring with `terraform state push` vs putting the object back. Delete the
# app state object, push the snapshot copy with state push, and compare lineage,
# serial and SHA-256 with the snapshot. Then put the exact bytes back.
# Writes results/state-push-check.json.
source "$(dirname "$0")/env.sh"
snap=$(pk at "$STORE" ls -name tfstate-and-ci | sort | tail -1 | awk '{print $2}')
rst=/dev/shm/push-check; rm -rf "$rst"; mkdir -p "$rst"; trap 'rm -rf "$rst"' EXIT
pk at "$STORE" restore -to "$rst" "$snap:$STAGE/state" >/dev/null
f=$(find "$rst" -name app.tfstate)
s3 delete-object --bucket tfstate --key app/terraform.tfstate >/dev/null
$TF -chdir="$ROOT/stacks/app" state push "$f"
after=$($TF -chdir="$ROOT/stacks/app" state pull)
same_resources=$( [ "$(jq -S '.resources, .outputs' "$f" | sha256sum)" = "$(echo "$after" | jq -S '.resources, .outputs' | sha256sum)" ] && echo true || echo false)
jq -n --arg snap "$snap" --argjson same "$same_resources" \
  --arg l0 "$(jq -r .lineage "$f")" --arg l1 "$(echo "$after" | jq -r .lineage)" \
  --argjson s0 "$(jq .serial "$f")" --argjson s1 "$(echo "$after" | jq .serial)" \
  --arg h0 "$(sha256sum < "$f" | cut -c1-64)" --arg h1 "$(echo "$after" | sha256sum | cut -c1-64)" \
  '{snapshot:$snap, terraform_version:"'"$($TF version -json | jq -r .terraform_version)"'", snapshot_lineage:$l0, pushed_lineage:$l1, snapshot_serial:$s0, pushed_serial:$s1, resources_and_outputs_identical:$same, sha256_identical:($h0==$h1)}' \
  | tee "$ROOT/results/state-push-check.json"
aws --endpoint-url "$S3_ENDPOINT" s3 cp --quiet "$f" s3://tfstate/app/terraform.tfstate
echo "exact bytes put back: $( [ "$($TF -chdir="$ROOT/stacks/app" state pull | sha256sum | cut -c1-64)" = "$(sha256sum < "$f" | cut -c1-64)" ] && echo yes || echo no)"
