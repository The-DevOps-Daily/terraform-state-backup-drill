#!/usr/bin/env bash
# The "CI apply job": apply one stack, then record the SHA-256 of the state it
# wrote in the CI log. The log is the record of every state change we made.
# usage: apply.sh <network|app> [generation]
source "$(dirname "$0")/env.sh"
stack="$1"; gen="${2:-0}"
dir="$ROOT/stacks/$stack"
[ -d "$dir/.terraform" ] || $TF -chdir="$dir" init -lockfile=readonly -input=false >/dev/null
$TF -chdir="$dir" apply -auto-approve -input=false -no-color -var "generation=$gen" > "$WORK/last-apply-$stack.log"
echo "$gen" > "$WORK/generation-$stack"
mkdir -p "$(dirname "$LEDGER")"
sum=$($TF -chdir="$dir" state pull | sha256sum | cut -d' ' -f1)
serial=$($TF -chdir="$dir" state pull | jq .serial)
printf '%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$stack" "$serial" "$sum" >> "$LEDGER"
echo "$stack applied (generation $gen, serial $serial, sha256 ${sum:0:12})"
