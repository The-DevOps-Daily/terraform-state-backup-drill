#!/usr/bin/env bash
# How long does one plakar command take to open a store? Same tiny snapshot in
# an encrypted store and a plaintext store, `plakar ls` timed 5 times each.
# Writes results/open-cost.jsonl.
source "$(dirname "$0")/env.sh"
out="$ROOT/results/open-cost.jsonl"; : > "$out"
for kind in encrypted plaintext; do
  tmpd=$(mktemp -d /dev/shm/open-cost.XXXXXX); trap 'rm -rf "$tmpd"' EXIT; d="$tmpd/store"
  if [ "$kind" = plaintext ]; then
    PLAKAR_INSECURE_PLAINTEXT=1 plakar at "$d" create -plaintext >/dev/null 2>&1
    echo x | PLAKAR_INSECURE_PLAINTEXT=1 plakar at "$d" backup stdin:/x >/dev/null 2>&1
  else
    pk at "$d" create >/dev/null 2>&1; echo x | pk at "$d" backup stdin:/x >/dev/null 2>&1
  fi
  for i in 1 2 3 4 5; do
    t0=$(now_ms)
    if [ "$kind" = plaintext ]; then PLAKAR_INSECURE_PLAINTEXT=1 plakar at "$d" ls >/dev/null; else pk at "$d" ls >/dev/null; fi
    printf '{"store":"%s","run":%d,"ms":%d}\n' "$kind" "$i" $(( $(now_ms) - t0 )) | tee -a "$out"
  done
  rm -rf "$tmpd"
done
