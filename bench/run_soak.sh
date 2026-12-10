#!/usr/bin/env bash
# Soak: steady 5000 req/s with JWT for SOAK_SECS, sampling the gateway RSS.
# A flat RSS curve is the evidence that there is no per-request leak and no GC
# sawtooth. The oha run itself is the regular benchmark record.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
require_lab

export RUSTO2_ARTIFACTS_DIR="$LAB/examples-wso2"
SOAK_SECS="${SOAK_SECS:-300}"
RATE="${RATE:-5000}"
CONNS="${CONNS:-128}"

stop_stack
trap stop_stack EXIT
start_backend
start_is
start_gw "${SOAK_CONFIG:-gw-soak.yaml}" RUSTO2_RATE_LIMIT_RPS=0
TOKEN="$(token read)"

GW_PID="$(pid_of gw)"
OUT="$RESULTS/soak"
mkdir -p "$OUT"
: >"$OUT/rss.tsv"
printf 'elapsed_s\trss_kib\n' >>"$OUT/rss.tsv"

warmup "$GW_URL/api/get?bench=soak" "$CONNS" "$TOKEN"

( start=$SECONDS
  while [ $(( SECONDS - start )) -lt "$SOAK_SECS" ]; do
    printf '%s\t%s\n' "$(( SECONDS - start ))" "$(rss_kib_fast "$GW_PID")" >>"$OUT/rss.tsv"
    sleep 5
  done
) &
SAMPLER=$!

taskset -c "$PIN_LOAD" oha --no-tui -z "${SOAK_SECS}s" -c "$CONNS" -q "$RATE" --latency-correction \
  -H "Authorization: Bearer $TOKEN" -o "$OUT/soak.json" --output-format json \
  "$GW_URL/api/get?bench=soak" >"$OUT/soak.log" 2>&1 || true

wait "$SAMPLER" 2>/dev/null || true
{
  echo "phase=soak"
  echo "scenario=gateway-jwt-soak"
  echo "url=$GW_URL/api/get"
  echo "conns=$CONNS"
  echo "rate=$RATE"
  echo "duration=${SOAK_SECS}s"
  echo "rep=1"
  echo "cpu_ticks_delta=0"
  echo "clk_tck=$(getconf CLK_TCK)"
  echo "gw_rss_kib=$(rss_kib "$GW_PID")"
  echo "gw_hwm_kib=$(hwm_kib "$GW_PID")"
  echo "purge_delay=${MIMALLOC_PURGE_DELAY:-unset}"
  echo "timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} >"$OUT/soak.meta"

log "soak results in $OUT"
