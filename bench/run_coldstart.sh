#!/usr/bin/env bash
# Cold start: process spawn -> listening socket -> /readyz 200.
# The timestamp is taken with the bash builtin EPOCHREALTIME and the socket is
# polled with /dev/tcp, so the measurement is not inflated by curl startup.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
require_lab

export LC_NUMERIC=C
OUT="$RESULTS/coldstart.tsv"
printf 'process\trep\tms_to_ready\trss_kib\n' >"$OUT"

stop_stack
trap stop_stack EXIT
start_backend

now_us() { local t="${EPOCHREALTIME/./}"; printf '%s' "$t"; }

port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

# measure <binary> <rep> <port> <ready-url> <pidfile> <cpu-list> [env...]
measure() {
  local binary="$1" rep="$2" port="$3" url="$4" pidfile="$5" cpus="$6"
  shift 6
  local start end pid ms rss
  start="$(now_us)"
  cd "$LAB"
  taskset -c "$cpus" env "$@" "$LAB/$binary" >"$LAB/$binary.cold.log" 2>&1 &
  pid=$!
  echo "$pid" >"$pidfile"
  cd - >/dev/null
  local deadline=$(( SECONDS + 30 ))
  while [ "$SECONDS" -lt "$deadline" ]; do
    if port_open "$port"; then break; fi
    sleep 0.001
  done
  end="$(now_us)"
  if ! port_open "$port"; then
    log "$binary did not listen on $port"
    stop_pidfile "$pidfile"
    return 1
  fi
  # Readiness must follow immediately; if it does not, the number is not a
  # time-to-ready and the run is marked.
  if ! curl -fsS -m 2 "$url" >/dev/null 2>&1; then
    log "$binary listens but is not ready"
    stop_pidfile "$pidfile"
    return 1
  fi
  sleep 0.2
  rss="$(rss_kib "$pid")"
  if [ "$rss" = "0" ]; then rss="$(ps -o rss= -p "$pid" 2>/dev/null | tr -d ' ' || true)"; fi
  ms=$(( (end - start) / 1000 ))
  printf '%s\t%s\t%s\t%s\n' "${LABEL:-$binary}" "$rep" "$ms" "${rss:-0}" | tee -a "$OUT"
  stop_pidfile "$pidfile"
  sleep 0.3
}

# Identity server first: no instance must be running on its port.
for rep in $(seq 1 10); do
  measure rusto2-is "$rep" "$IS_PORT" "$IS_URL/.well-known/jwks.json" "$LAB/is.pid" "$PIN_BACKEND" \
    RUSTO2_CONFIG=is.yaml
done

# Keep one identity server up so the gateway can load the JWKS quickly.
start_is

for rep in $(seq 1 10); do
  measure rusto2-gw "$rep" "$GW_PORT" "$GW_URL/readyz" "$LAB/gw.pid" "$PIN_GW" \
    RUSTO2_CONFIG=gw-artifacts.yaml RUSTO2_ARTIFACTS_DIR="$LAB/examples-wso2"
done

# Same binary without WSO2 artifacts: isolates the cost of loading the demo
# APIM/Synapse definitions.
LABEL=rusto2-gw-minimal
for rep in $(seq 1 10); do
  measure rusto2-gw "$rep" "$GW_PORT" "$GW_URL/readyz" "$LAB/gw.pid" "$PIN_GW" \
    RUSTO2_CONFIG=gw.yaml
done
unset LABEL

log "cold start results: $OUT"
