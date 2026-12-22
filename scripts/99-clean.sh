#!/usr/bin/env bash
# Stop S3 and delete everything the demo created (keeps results/ and .tools/).
source "$(dirname "$0")/env.sh"
bash "$ROOT/scripts/s3-down.sh"
sleep 2
rm -rf "$WORK" "$STAGE" "$XDG_CACHE_HOME" "$ROOT"/stacks/*/terraform.tfstate* "$ROOT"/stacks/*/.terraform
echo "clean"
