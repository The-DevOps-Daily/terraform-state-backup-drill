#!/usr/bin/env bash
# Download the exact Plakar and SeaweedFS releases into .tools/bin and verify
# them. Terraform is not downloaded: bring your own (we used 1.15.8). The app
# stack's random provider (3.9.1) is pinned by stacks/app/.terraform.lock.hcl.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLAKAR=1.1.8; WEED=4.59
case "$(uname -m)" in aarch64|arm64) A=arm64 ;; x86_64|amd64) A=amd64 ;; *) echo "unsupported arch"; exit 1 ;; esac
mkdir -p "$ROOT/.tools/bin"
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
cd "$d"
curl -fsSLO "https://github.com/PlakarKorp/plakar/releases/download/v$PLAKAR/plakar_${PLAKAR}_linux_$A.tar.gz"
curl -fsSLO "https://github.com/PlakarKorp/plakar/releases/download/v$PLAKAR/plakar_${PLAKAR}_checksums.txt"
grep " plakar_${PLAKAR}_linux_$A.tar.gz\$" "plakar_${PLAKAR}_checksums.txt" | sha256sum -c -
tar xzf "plakar_${PLAKAR}_linux_$A.tar.gz" plakar && mv plakar "$ROOT/.tools/bin/"
curl -fsSLO "https://github.com/seaweedfs/seaweedfs/releases/download/$WEED/linux_$A.tar.gz"
curl -fsSLO "https://github.com/seaweedfs/seaweedfs/releases/download/$WEED/linux_$A.tar.gz.md5"
[ "$(md5sum < "linux_$A.tar.gz" | cut -c1-32)" = "$(cut -c1-32 "linux_$A.tar.gz.md5")" ] || { echo "seaweedfs checksum mismatch"; exit 1; }
tar xzf "linux_$A.tar.gz" weed && mv weed "$ROOT/.tools/bin/"
"$ROOT/.tools/bin/plakar" version; "$ROOT/.tools/bin/weed" version | head -1
command -v terraform >/dev/null && terraform version | head -1 || echo "install Terraform (we used 1.15.8)"
command -v aws jq python3 script >/dev/null || echo "also needed: aws CLI, jq, python3, script (util-linux)"
