#!/usr/bin/env bash
# Start S3, create two Plakar stores, apply both stacks once, seed the CI variables.
source "$(dirname "$0")/env.sh"
bash "$ROOT/scripts/s3-up.sh"
mkdir -p "$WORK/secrets" && chmod 700 "$WORK/secrets"
[ -f "$PASSFILE" ] || { head -c 32 /dev/urandom | base64 > "$PASSFILE"; chmod 600 "$PASSFILE"; }
[ -d "$STORE" ] || pk at "$STORE" create
[ -d "$OFFSITE" ] || pk at "$OFFSITE" create
# Name the second store so sync can open it without a prompt.
plakar store add offsite "$OFFSITE" passphrase_cmd="cat $PASSFILE" 2>/dev/null || true
bash "$ROOT/scripts/apply.sh" network 0
bash "$ROOT/scripts/apply.sh" app 0
CANARY="DUMMY-CANARY-$(head -c 8 /dev/urandom | od -An -tx1 | tr -d ' \n')"
echo "$CANARY" > "$WORK/secrets/canary"
CI_STORE="$CI_STORE" python3 "$ROOT/tools/ci_vars.py" seed 3 42 "$CANARY"
echo "ready"
