#!/usr/bin/env bash
# Compare quota backends at a fixed arrival rate, below the gateway's
# saturation point, so the delta is latency cost and not queueing.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
require_lab

export RUSTO2_ARTIFACTS_DIR="$LAB/examples-wso2"
RATE="${RATE:-5000}"
REPS="${REPS:-3}"
DUR="${DUR:-15s}"

stop_stack
trap stop_stack EXIT
start_backend
start_is
TOKEN="$(token read)"

start_gw gw-artifacts.yaml RUSTO2_RATE_LIMIT_RPS=100000 RUSTO2_RATE_LIMIT_BURST=200000 \
  RUSTO2_RATE_LIMIT_BACKEND=memory
run_matrix quota-rate gateway-jwt-memory-quota "$GW_URL/api/get?bench=mem" "128" "$RATE" "$DUR" "$REPS" "$TOKEN"

docker rm -f rusto2-bench-redis >/dev/null 2>&1 || true
docker run -d --rm --name rusto2-bench-redis -p "$REDIS_PORT:6379" redis:7-alpine >/dev/null
for _ in $(seq 1 50); do
  if docker exec rusto2-bench-redis redis-cli ping >/dev/null 2>&1; then break; fi
  sleep 0.2
done

stop_gw
start_gw gw-artifacts.yaml RUSTO2_RATE_LIMIT_RPS=100000 RUSTO2_RATE_LIMIT_BURST=200000 \
  RUSTO2_RATE_LIMIT_BACKEND=redis RUSTO2_REDIS_URL="redis://127.0.0.1:$REDIS_PORT/0"
run_matrix quota-rate gateway-jwt-redis-quota "$GW_URL/api/get?bench=redis" "128" "$RATE" "$DUR" "$REPS" "$TOKEN"

docker rm -f rusto2-bench-redis >/dev/null 2>&1 || true
log "quota-rate results in $RESULTS/quota-rate"
