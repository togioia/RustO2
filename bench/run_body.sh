#!/usr/bin/env bash
# Large-body streaming: POST bodies of 1 KiB .. 8 MiB through the native
# (streaming) route and directly to the backend. MB/s is derived by report.py.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
require_lab

export RUSTO2_ARTIFACTS_DIR="$LAB/examples-wso2"
REPS="${REPS:-3}"
DUR="${DUR:-10s}"
CONNS="${CONNS:-16}"

stop_stack
trap stop_stack EXIT
start_backend
start_is
start_gw gw-artifacts.yaml RUSTO2_RATE_LIMIT_RPS=0
TOKEN="$(token read)"

mkdir -p "$LAB/bodies"
for spec in 1k:1024 64k:65536 1m:1048576 8m:8388608; do
  name="${spec%%:*}"
  bytes="${spec##*:}"
  head -c "$bytes" /dev/urandom >"$LAB/bodies/$name.bin"
  log "body $name ($bytes bytes): direct vs gateway"
  EXTRA_META="bytes=$bytes" run_matrix body "direct-${name}" "$BACKEND_URL/anything" "$CONNS" none "$DUR" "$REPS" -
  EXTRA_META="bytes=$bytes" run_matrix body "gateway-${name}" "$GW_URL/api/anything" "$CONNS" none "$DUR" "$REPS" "$TOKEN"
done

log "body results in $RESULTS/body"
