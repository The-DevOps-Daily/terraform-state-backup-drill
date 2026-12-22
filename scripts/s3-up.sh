#!/usr/bin/env bash
# Start a local SeaweedFS (S3 on 127.0.0.1:8333) and create the state bucket.
source "$(dirname "$0")/env.sh"
mkdir -p "$WORK/s3/data"
cat > "$WORK/s3/s3.json" <<JSON
{"identities":[{"name":"drill","credentials":[{"accessKey":"$AWS_ACCESS_KEY_ID","secretKey":"$AWS_SECRET_ACCESS_KEY"}],"actions":["Admin","Read","Write","List","Tagging"]}]}
JSON
if ! { [ -f "$WORK/s3/weed.pid" ] && kill -0 "$(cat "$WORK/s3/weed.pid")" 2>/dev/null; }; then
  nohup weed mini -dir="$WORK/s3/data" -ip=127.0.0.1 -ip.bind=127.0.0.1 -admin.ui=false \
    -master.volumeSizeLimitMB=64 -volume.max=8 \
    -s3.port=8333 -s3.config="$WORK/s3/s3.json" > "$WORK/s3/weed.log" 2>&1 &
  echo $! > "$WORK/s3/weed.pid"
fi
for i in $(seq 1 60); do
  s3 list-buckets >/dev/null 2>&1 && break
  sleep 1
done
s3 head-bucket --bucket tfstate 2>/dev/null || s3 create-bucket --bucket tfstate >/dev/null
echo "S3 up at $S3_ENDPOINT, bucket tfstate"
