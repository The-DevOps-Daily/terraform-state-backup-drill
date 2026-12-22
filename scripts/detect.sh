#!/usr/bin/env bash
# Check the newest snapshot against the CI apply log. Each state in a snapshot
# must equal the NEWEST log entry for its stack at the snapshot's time: a hash
# the apply job never logged is an edit, and an older logged hash is a rollback.
# A digest that cannot be read counts as changed. Walk back to the newest
# snapshot that passes and show the diff.
# Last line: JSON {"latest","latest_ok","changed":[...],"last_good"}
source "$(dirname "$0")/env.sh"
listing=$(pk at "$STORE" ls -name tfstate-and-ci)
mapfile -t snaps < <(sort <<< "$listing" | awk '{print $2}' | tac)
[ "${#snaps[@]}" -gt 0 ] || { echo "no snapshots" >&2; exit 1; }
snap_time() { awk -v id="$1" '$2 == id { print $1 }' <<< "$listing"; }
changed_in() {  # prints the stacks whose state is not the expected one
  local snap="$1" t bad=() s d expect
  t=$(snap_time "$snap")
  if ! d=$(state_digests "$snap"); then echo "network app"; return; fi
  for s in network app; do
    expect=$(ledger_latest "$s" "$t" | awk '{print $2}')
    [ -n "$expect" ] && [ "$(awk -v st="$s" '$1 == st { print $2 }' <<< "$d")" = "$expect" ] || bad+=("$s")
  done
  echo "${bad[*]:-}"
}
latest="${snaps[0]}"; changed=$(changed_in "$latest"); good=""
if [ -z "$changed" ]; then good="$latest"; else
  for s in "${snaps[@]:1}"; do [ -z "$(changed_in "$s")" ] && { good="$s"; break; }; done
  echo "== not what the apply job last wrote: $changed (plakar diff $good $latest)"
  [ -n "$good" ] && { pk at "$STORE" diff -recursive "$good:$STAGE/state" "$latest:$STAGE/state" || true; }
fi
printf '{"latest":"%s","latest_ok":%s,"changed":%s,"last_good":"%s"}\n' "$latest" \
  "$([ -z "$changed" ] && echo true || echo false)" \
  "$(printf '%s\n' $changed | jq -R . | jq -sc 'map(select(length>0))')" "$good"
