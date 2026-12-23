#!/usr/bin/env bash
# Copies that survive losing the primary store:
#  1. plakar sync to a second store (an offsite disk or another server)
#  2. plakar ptar: one encrypted, self-contained file for cold storage
# Then lose the live data and the primary store at once (both states, the CI
# store, the primary Plakar store) and restore from each copy, timed. The copies,
# the passphrase, the apply log and the stack configs stay on this host. Writes results/offline.jsonl.
# usage: 04-offline.sh <runs-per-copy>
source "$(dirname "$0")/env.sh"
runs="${1:-5}"; out="$ROOT/results/offline.jsonl"; mkdir -p "$(dirname "$PTAR")"
t0=$(now_ms); pk at "$STORE" sync to @offsite </dev/null >/dev/null; t1=$(now_ms)
rm -f "$PTAR"
# plakar ptar asks for the source store passphrase on a terminal, so a script
# runs it under script(1) and types it in. The ptar itself is encrypted with
# PLAKAR_PASSPHRASE (the same passphrase here, so -keyfile opens both).
( sleep 2; cat "$PASSFILE" ) | PLAKAR_PASSPHRASE="$(cat "$PASSFILE")" \
  script -qec "plakar ptar -k '$STORE' -o '$PTAR'" /dev/null >/dev/null; t2=$(now_ms)
[ -s "$PTAR" ] || { echo "ptar failed" >&2; exit 1; }
printf '{"step":"copies","sync_ms":%d,"ptar_ms":%d,"primary_bytes":%d,"offsite_bytes":%d,"ptar_bytes":%d,"snapshots":%d}\n' \
  $((t1 - t0)) $((t2 - t1)) "$(du -sb "$STORE" | cut -f1)" "$(du -sb "$OFFSITE" | cut -f1)" "$(stat -c %s "$PTAR")" \
  "$(pk at "$STORE" ls | snap_lines | wc -l)" | tee -a "$out"
primary="$STORE"
mv "$primary" "$primary.gone"      # the primary store is lost too
trap 'mv "$primary.gone" "$primary" 2>/dev/null || true' EXIT
for r in $(seq 1 "$runs"); do
  for copy in offsite ptar; do
    src="$OFFSITE"; [ "$copy" = ptar ] && src="$PTAR"
    clear_plakar_cache
    bash "$ROOT/scripts/break.sh" delete >/dev/null
    bash "$ROOT/scripts/break.sh" wipe >/dev/null
    t0=$(now_ms)
    snap=$(STORE="$src" newest_good)   # newest snapshot that matches the apply log
    STORE="$src" bash "$ROOT/scripts/restore.sh" "$snap" states >/dev/null
    STORE="$src" bash "$ROOT/scripts/restore.sh" "$snap" ci >/dev/null
    t1=$(now_ms)
    set +e; ver=$(STORE="$src" bash "$ROOT/scripts/verify.sh" "$snap" all | tail -1); vrc=$?; set -e
    t2=$(now_ms)
    printf '{"step":"total-loss","run":%d,"copy":"%s","snapshot":"%s","restore_ms":%d,"verify_ms":%d,"verify_exit":%d,"verify":%s}\n' \
      "$r" "$copy" "$snap" $((t1 - t0)) $((t2 - t1)) "$vrc" "$ver" | tee -a "$out"
  done
done
