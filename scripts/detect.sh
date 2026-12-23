#!/usr/bin/env bash
# Check the newest snapshot against the CI apply log (changed_in in env.sh).
# Walk back to the newest snapshot that passes and show the diff, with secret
# values redacted. Last line: JSON {"latest","latest_ok","changed":[...],"last_good"}.
# Exit 0: the newest snapshot matches. Exit 3: it does not. Exit 1: error.
source "$(dirname "$0")/env.sh"
listing=$(snapshot_listing)
mapfile -t snaps < <(sort <<< "$listing" | awk '{print $2}' | tac)
[ "${#snaps[@]}" -gt 0 ] || { echo "no snapshots" >&2; exit 1; }
latest="${snaps[0]}"; changed=$(changed_in "$latest" "$(snap_time "$listing" "$latest")"); good=""
if [ -z "$changed" ]; then good="$latest"; else
  for s in "${snaps[@]:1}"; do [ -z "$(changed_in "$s" "$(snap_time "$listing" "$s")")" ] && { good="$s"; break; }; done
  echo "== not what the apply job last wrote: $changed (plakar diff $good $latest)"
  [ -n "$good" ] && { pk at "$STORE" diff -recursive "$good:$STAGE/state" "$latest:$STAGE/state" | redact_secrets || true; }
fi
printf '{"latest":"%s","latest_ok":%s,"changed":%s,"last_good":"%s"}\n' "$latest" \
  "$([ -z "$changed" ] && echo true || echo false)" \
  "$(printf '%s\n' $changed | jq -R . | jq -sc 'map(select(length>0))')" "$good"
[ -z "$changed" ] || exit 3
