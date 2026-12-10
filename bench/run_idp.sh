#!/usr/bin/env bash
# Identity server microbenchmarks: OAuth2 token issuance (Ed25519 signature on
# every request) and the cached JWKS endpoint.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
require_lab

REPS="${REPS:-3}"
DUR="${DUR:-10s}"
CONNS="${CONNS:-32}"
PHASE="${PHASE:-idp}"

stop_stack
trap stop_stack EXIT
start_is
IS_PID="$(pid_of is)"

run_idp() {
  local scenario="$1" url="$2"
  shift 2
  local rep out t0 t1
  for rep in $(seq 1 "$REPS"); do
    out="$RESULTS/$PHASE/${scenario}__c${CONNS}__qnone__r${rep}"
    mkdir -p "$RESULTS/$PHASE"
    t0="$(cpu_ticks "$IS_PID")"
    taskset -c "$PIN_LOAD" oha --no-tui -z "$DUR" -c "$CONNS" \
      -o "$out.json" --output-format json "$@" "$url" >"$out.log" 2>&1 || true
    t1="$(cpu_ticks "$IS_PID")"
    {
      echo "phase=$PHASE"
      echo "scenario=$scenario"
      echo "url=$url"
      echo "conns=$CONNS"
      echo "rate=none"
      echo "duration=$DUR"
      echo "rep=$rep"
      echo "cpu_ticks_delta=$(( t1 - t0 ))"
      echo "clk_tck=$(getconf CLK_TCK)"
      echo "gw_rss_kib=$(rss_kib "$IS_PID")"
      echo "gw_hwm_kib=$(hwm_kib "$IS_PID")"
      echo "timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } >"$out.meta"
  done
  log "$scenario done"
}

# Token issuance: form-encoded client_credentials. oha reuses connections, so
# this measures signing + serialization, not TCP setup.
run_idp token-issue "$IS_URL/oauth2/token" \
  -m POST \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=client_credentials&client_id=demo-client&client_secret=demo-secret&scope=read"

run_idp jwks "$IS_URL/.well-known/jwks.json"

log "identity results in $RESULTS/$PHASE"
