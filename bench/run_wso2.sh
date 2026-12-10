#!/usr/bin/env bash
# WSO2 API Manager reference point: cold start to an open 9443 listener and
# resident memory once booted. This is not a throughput comparison: the feature
# sets are not equivalent and a shared WSL2 host cannot rank them fairly.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh

IMAGE="${IMAGE:-wso2/wso2am:4.5.0}"
OUT="$RESULTS/wso2"
mkdir -p "$OUT"

docker rm -f wso2am-bench >/dev/null 2>&1 || true
start_us="${EPOCHREALTIME/./}"
docker run -d --name wso2am-bench -p 9443:9443 "$IMAGE" >/dev/null

# Docker publishes the host port before the JVM listens, so wait for the
# Carbon login page to answer over HTTPS instead of for the socket.
deadline=$(( SECONDS + 900 ))
code="000"
while [ "$SECONDS" -lt "$deadline" ]; do
  code="$(curl -k -sS -m 2 -o /dev/null -w '%{http_code}' https://127.0.0.1:9443/carbon/admin/login.jsp 2>/dev/null || true)"
  if [ -n "$code" ] && [ "$code" != "000" ]; then break; fi
  sleep 1
done
end_us="${EPOCHREALTIME/./}"
if [ -z "$code" ] || [ "$code" = "000" ]; then
  echo "wso2am login page did not answer within 15 minutes" >&2
  docker logs --tail 50 wso2am-bench >&2 || true
  exit 1
fi

boot_ms=$(( (end_us - start_us) / 1000 ))
sleep 30
mem_30s="$(docker stats --no-stream --format '{{.MemUsage}}' wso2am-bench)"
sleep 60
mem_90s="$(docker stats --no-stream --format '{{.MemUsage}}' wso2am-bench)"
image_size="$(docker image inspect "$IMAGE" --format '{{.Size}}')"

{
  echo "image=$IMAGE"
  echo "image_bytes=$image_size"
  echo "login_http_code=$code"
  echo "boot_ms_to_login_page=$boot_ms"
  echo "mem_at_30s=$mem_30s"
  echo "mem_at_90s=$mem_90s"
} | tee "$OUT/wso2.txt"

docker rm -f wso2am-bench >/dev/null 2>&1 || true
