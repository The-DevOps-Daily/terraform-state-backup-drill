#!/usr/bin/env bash
# Download the exact Plakar and SeaweedFS releases into .tools/bin and check
# them against SHA-256 values pinned here before extracting. Plakar's values
# are from its release checksums file; SeaweedFS publishes only MD5, so its
# values are the SHA-256 of the tarballs we downloaded on 2026-12-22 (their
# MD5 matched the published files). Terraform is not downloaded: bring your own
# (we used 1.15.8). The app stack's random provider (3.9.1) is pinned by
# stacks/app/.terraform.lock.hcl.
set -euo pipefail
umask 077
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLAKAR=1.1.8; WEED=4.59
case "$(uname -m)" in aarch64|arm64) A=arm64 ;; x86_64|amd64) A=amd64 ;; *) echo "unsupported arch"; exit 1 ;; esac
declare -A SHA=(
  [plakar-arm64]=bf368df15f325e6e59ca21d574e1b7d0c78f52e63221cfc3e7b59b3f31a1db1b
  [plakar-amd64]=67c6237eb26ef2cb864941e8444b8877fa6531a0fc9b2a332653b455ea2831b4
  [weed-arm64]=671fec214cf7ffcd92be414524790d726f77676e874d12f7d0f58d504456bf08
  [weed-amd64]=6d4d63ecde9772b34aea4a23d159179dab050ad5d0163d2718d619c88728d8ab
)
check() { echo "$2  $1" | sha256sum -c - >/dev/null || { echo "SHA-256 mismatch for $1" >&2; exit 1; }; }
mkdir -p "$ROOT/.tools/bin"
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
cd "$d"
curl -fsSLo plakar.tgz "https://github.com/PlakarKorp/plakar/releases/download/v$PLAKAR/plakar_${PLAKAR}_linux_$A.tar.gz"
check plakar.tgz "${SHA[plakar-$A]}"
tar xzf plakar.tgz plakar && install -m 755 plakar "$ROOT/.tools/bin/plakar"
curl -fsSLo weed.tgz "https://github.com/seaweedfs/seaweedfs/releases/download/$WEED/linux_$A.tar.gz"
check weed.tgz "${SHA[weed-$A]}"
tar xzf weed.tgz weed && install -m 755 weed "$ROOT/.tools/bin/weed"
"$ROOT/.tools/bin/plakar" version; "$ROOT/.tools/bin/weed" version | head -1
command -v terraform >/dev/null && terraform version | head -1 || echo "install Terraform (we used 1.15.8)"
command -v aws jq python3 script >/dev/null || echo "also needed: aws CLI, jq, python3, script (util-linux)"
