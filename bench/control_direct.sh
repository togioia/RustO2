#!/usr/bin/env bash
# Control run: same 5 000 req/s open-loop load against the backend directly.
# If the direct run also shows a high p99 over a long window, the spikes are
# host noise, not RustO2.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
require_lab

DUR="${DUR:-60s}"
RATE="${RATE:-5000}"
CONNS="${CONNS:-128}"
stop_stack
trap stop_stack EXIT
start_backend

taskset -c "$PIN_LOAD" oha --no-tui -z "$DUR" -c "$CONNS" -q "$RATE" --latency-correction \
  -o "$RESULTS/control-direct.json" --output-format json \
  "$BACKEND_URL/get?bench=control" | tail -20
