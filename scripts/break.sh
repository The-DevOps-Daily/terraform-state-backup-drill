#!/usr/bin/env bash
# Three ways to lose trust in your state or secrets. Run as someone who holds
# the bucket credentials and the runner's disk, not through Terraform.
# usage: break.sh <delete|tamper|wipe>
source "$(dirname "$0")/env.sh"
case "$1" in
  delete)
    # Local backend: the state file and the .backup Terraform keeps next to it.
    rm -f "$ROOT/stacks/network/terraform.tfstate" "$ROOT/stacks/network/terraform.tfstate.backup"
    # S3 backend: the object and, if the bucket is versioned, every version.
    s3 list-object-versions --bucket tfstate --prefix app/ --output json \
      | jq -r '((.Versions // []) + (.DeleteMarkers // []))[] | [.Key, .VersionId] | @tsv' \
      | while IFS=$'\t' read -r key vid; do s3 delete-object --bucket tfstate --key "$key" --version-id "$vid" >/dev/null; done
    s3 delete-object --bucket tfstate --key app/terraform.tfstate >/dev/null
    echo "deleted both states" ;;
  tamper)
    # Network (local file): swap an attacker CIDR into the egress output that the
    # app stack reads through terraform_remote_state. Serial unchanged.
    f="$ROOT/stacks/network/terraform.tfstate"
    jq '.outputs.egress_cidrs.value[1] = "203.0.113.0/24"' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
    # App (S3 object): drop one generated database password from the state.
    tmp=/dev/shm/tamper.$$.json
    $TF -chdir="$ROOT/stacks/app" state pull \
      | jq '.resources |= map(if .type == "random_password" then .instances |= map(select(.index_key != "orders")) else . end)' > "$tmp"
    s3 put-object --bucket tfstate --key app/terraform.tfstate --body "$tmp" >/dev/null
    rm -f "$tmp"
    echo "tampered both states (serials unchanged)" ;;
  wipe)
    CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" wipe ;;
  *) echo "usage: break.sh <delete|tamper|wipe>"; exit 2 ;;
esac
