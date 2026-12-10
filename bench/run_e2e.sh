#!/usr/bin/env bash
# End-to-end matrix: feature overhead, concurrency sweep, open-loop latency and
# quota-backend cost.
#
# Phase layout:
#   sweep      closed-loop, baseline vs JWT, 1..256 connections
#   feature    closed-loop at 64 connections, one scenario per gateway feature
#   openloop   fixed arrival rate with --latency-correction (no coordinated omission)
#   quota      rate limiter active, memory vs Redis backend
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
require_lab

export RUSTO2_ARTIFACTS_DIR="$LAB/examples-wso2"
REPS="${REPS:-3}"
FEATURE_DUR="${FEATURE_DUR:-10s}"
SWEEP_DUR="${SWEEP_DUR:-5s}"
OPENLOOP_DUR="${OPENLOOP_DUR:-10s}"

mkdir -p "$RESULTS"
stop_stack
trap stop_stack EXIT
start_backend

log "phase: sweep + feature + open-loop (rate limiting disabled)"
start_is
start_gw gw-artifacts.yaml RUSTO2_RATE_LIMIT_RPS=0

TOKEN="$(token read)"
WTOKEN="$(token write)"

# --- direct backend baseline -------------------------------------------------
run_matrix sweep direct "$BACKEND_URL/get?bench=direct" "1 8 32 64 128 256" none "$SWEEP_DUR" "$REPS" -
run_matrix openloop direct "$BACKEND_URL/get?bench=direct" "128" 2000 "$OPENLOOP_DUR" "$REPS" -
run_matrix openloop direct "$BACKEND_URL/get?bench=direct" "128" 5000 "$OPENLOOP_DUR" "$REPS" -
run_matrix openloop direct "$BACKEND_URL/get?bench=direct" "128" 10000 "$OPENLOOP_DUR" "$REPS" -

# --- gateway: pure overhead --------------------------------------------------
run_matrix sweep gateway-self "$GW_URL/healthz" "1 8 32 64 128 256" none "$SWEEP_DUR" "$REPS" -
run_matrix sweep gateway-anon "$GW_URL/public/get?bench=anon" "1 8 32 64 128 256" none "$SWEEP_DUR" "$REPS" -
run_matrix sweep gateway-jwt "$GW_URL/api/get?bench=jwt" "1 8 32 64 128 256" none "$SWEEP_DUR" "$REPS" "$TOKEN"

# --- feature matrix at 64 connections ---------------------------------------
run_matrix feature direct "$BACKEND_URL/get?bench=direct" "64" none "$FEATURE_DUR" "$REPS" -
run_matrix feature gateway-self "$GW_URL/healthz" "64" none "$FEATURE_DUR" "$REPS" -
run_matrix feature gateway-anon "$GW_URL/public/get?bench=anon" "64" none "$FEATURE_DUR" "$REPS" -
run_matrix feature gateway-jwt "$GW_URL/api/get?bench=jwt" "64" none "$FEATURE_DUR" "$REPS" "$TOKEN"
run_matrix feature artifact-apim "$GW_URL/pizzashack/1.0.0/get?bench=apim" "64" none "$FEATURE_DUR" "$REPS" "$TOKEN"
run_matrix feature artifact-synapse "$GW_URL/demo/1.0.0/items/42?bench=syn" "64" none "$FEATURE_DUR" "$REPS" "$TOKEN"
run_matrix feature artifact-synapse-call "$GW_URL/demo/1.0.0/anything/foo?bench=syn" "64" none "$FEATURE_DUR" "$REPS" "$TOKEN"
run_matrix feature gateway-jwt-introspect "$GW_URL/admin/get?bench=rev" "64" none "$FEATURE_DUR" "$REPS" "$WTOKEN"

# --- open-loop gateway runs --------------------------------------------------
run_matrix openloop gateway-jwt "$GW_URL/api/get?bench=jwt" "128" 2000 "$OPENLOOP_DUR" "$REPS" "$TOKEN"
run_matrix openloop gateway-jwt "$GW_URL/api/get?bench=jwt" "128" 5000 "$OPENLOOP_DUR" "$REPS" "$TOKEN"
run_matrix openloop gateway-jwt "$GW_URL/api/get?bench=jwt" "128" 10000 "$OPENLOOP_DUR" "$REPS" "$TOKEN"

# --- quota backends: limiter active, high enough that nothing is rejected ----
log "phase: quota backends (memory vs redis)"

stop_gw
start_gw gw-artifacts.yaml RUSTO2_RATE_LIMIT_RPS=100000 RUSTO2_RATE_LIMIT_BURST=200000 \
  RUSTO2_RATE_LIMIT_BACKEND=memory
run_matrix quota gateway-jwt-memory-quota "$GW_URL/api/get?bench=mem" "64" none "$FEATURE_DUR" "$REPS" "$TOKEN"

docker rm -f rusto2-bench-redis >/dev/null 2>&1 || true
docker run -d --rm --name rusto2-bench-redis -p "$REDIS_PORT:6379" redis:7-alpine >/dev/null
for _ in $(seq 1 50); do
  if docker exec rusto2-bench-redis redis-cli ping >/dev/null 2>&1; then break; fi
  sleep 0.2
done

stop_gw
start_gw gw-artifacts.yaml RUSTO2_RATE_LIMIT_RPS=100000 RUSTO2_RATE_LIMIT_BURST=200000 \
  RUSTO2_RATE_LIMIT_BACKEND=redis RUSTO2_REDIS_URL="redis://127.0.0.1:$REDIS_PORT/0"
run_matrix quota gateway-jwt-redis-quota "$GW_URL/api/get?bench=redis" "64" none "$FEATURE_DUR" "$REPS" "$TOKEN"

docker rm -f rusto2-bench-redis >/dev/null 2>&1 || true
log "e2e results in $RESULTS"
