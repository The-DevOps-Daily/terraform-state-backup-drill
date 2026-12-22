#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
if [ -f "$WORK/s3/weed.pid" ]; then kill "$(cat "$WORK/s3/weed.pid")" 2>/dev/null || true; rm -f "$WORK/s3/weed.pid"; fi
echo "S3 stopped"
