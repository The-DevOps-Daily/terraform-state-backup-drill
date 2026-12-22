#!/usr/bin/env bash
# Check the newest snapshot against the CI apply log. A state whose SHA-256 is
# not in the log was written by something other than the apply job. Walk back
# to the newest snapshot whose states are all in the log and show the diff.
# Last line: JSON {"latest","latest_ok","changed":[...],"last_good"}
source "$(dirname "$0")/env.sh"
mapfile -t snaps < <(pk at "$STORE" ls -name tfstate-and-ci | sort | awk '{print $2}' | tac)
in_ledger() { cut -f4 "$LEDGER" | grep -qxF "$1"; }
state_ok() {  # prints the stacks whose state is not in the log
  local snap="$1" bad=() s d
  while read -r s d; do in_ledger "$d" || bad+=("$s"); done < <(
    pk at "$STORE" digest "$snap:$STAGE/state/network.tfstate" "$snap:$STAGE/state/app.tfstate" \
      | sed -E 's|^SHA256 \(.*/([a-z]+)\.tfstate\) = |\1 |')
  echo "${bad[*]:-}"
}
latest="${snaps[0]}"; changed=$(state_ok "$latest"); good=""
if [ -z "$changed" ]; then good="$latest"; else
  for s in "${snaps[@]:1}"; do [ -z "$(state_ok "$s")" ] && { good="$s"; break; }; done
  echo "== changed outside the apply job: $changed (plakar diff $good $latest)"
  pk at "$STORE" diff -recursive "$good:$STAGE/state" "$latest:$STAGE/state" || true
fi
printf '{"latest":"%s","latest_ok":%s,"changed":%s,"last_good":"%s"}\n' "$latest" \
  "$([ -z "$changed" ] && echo true || echo false)" \
  "$(printf '%s\n' $changed | jq -R . | jq -sc 'map(select(length>0))')" "$good"
