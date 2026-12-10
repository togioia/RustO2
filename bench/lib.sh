#!/usr/bin/env bash
# Shared helpers for the native RustO2 benchmark lab.
#
# Layout (outside the repo, so results never pollute the working tree):
#   ~/rusto2-lab/rusto2-gw, rusto2-is, go-httpbin, gw.yaml, is.yaml
#
# CPU pinning: servers on cores 0-3, load generator on 4-7. On a shared WSL2
# host this is the only way to keep the generator from stealing the server's
# CPU, which otherwise dominates the tail latency.
set -euo pipefail

LAB="${LAB:-$HOME/rusto2-lab}"
RESULTS="${RESULTS:-$LAB/results}"
GW_PORT="${GW_PORT:-28080}"
IS_PORT="${IS_PORT:-29000}"
BACKEND_PORT="${BACKEND_PORT:-28081}"
REDIS_PORT="${REDIS_PORT:-26379}"
GW_URL="http://127.0.0.1:$GW_PORT"
IS_URL="http://127.0.0.1:$IS_PORT"
BACKEND_URL="http://127.0.0.1:$BACKEND_PORT"
PIN_BACKEND="${PIN_BACKEND:-0-1}"
PIN_GW="${PIN_GW:-2-5}"
PIN_LOAD="${PIN_LOAD:-6-7}"
export RUST_LOG="${RUST_LOG:-warn}"
# Same allocator tuning as docker-compose.yml: purge freed arenas immediately so
# RSS reflects live data rather than allocator caching.
export MIMALLOC_PURGE_DELAY="${MIMALLOC_PURGE_DELAY:-0}"
export MIMALLOC_ARENA_EAGER_COMMIT="${MIMALLOC_ARENA_EAGER_COMMIT:-0}"

mkdir -p "$RESULTS"
METRIC_PIDFILE="${METRIC_PIDFILE:-$LAB/gw.pid}"

log() { printf '[bench] %s\n' "$*" >&2; }

stop_pidfile() {
  local f="$1"
  [ -f "$f" ] || return 0
  local pid
  pid="$(cat "$f" 2>/dev/null || true)"
  if [ -n "${pid:-}" ]; then
    kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 100); do
      if ! kill -0 "$pid" 2>/dev/null; then break; fi
      sleep 0.02
    done
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$f"
}

stop_stack() {
  stop_pidfile "$LAB/gw.pid"
  stop_pidfile "$LAB/is.pid"
  stop_pidfile "$LAB/httpbin.pid"
  pkill -x -f "$LAB/rusto2-gw" 2>/dev/null || true
  pkill -x -f "$LAB/rusto2-is" 2>/dev/null || true
  pkill -f "go-httpbin -port $BACKEND_PORT" 2>/dev/null || true
}

# Verify the lab is assembled; setup.sh creates it.
require_lab() {
  local missing=0
  for f in rusto2-gw rusto2-is go-httpbin gw.yaml gw-artifacts.yaml gw-soak.yaml is.yaml; do
    if [ ! -e "$LAB/$f" ]; then log "missing $LAB/$f (run bench/setup.sh)"; missing=1; fi
  done
  [ "$missing" = 0 ] || exit 1
}

wait_url() {
  local url="$1" timeout="${2:-30}"
  local deadline=$(( $(date +%s) + timeout ))
  while [ "$(date +%s)" -lt "$deadline" ]; do
    if curl -fsS -m 1 "$url" >/dev/null 2>&1; then return 0; fi
    sleep 0.02
  done
  return 1
}

start_backend() {
  local old_pwd="$PWD"
  cd "$LAB"
  taskset -c "$PIN_BACKEND" ./go-httpbin -port "$BACKEND_PORT" >httpbin.log 2>&1 &
  echo $! >httpbin.pid
  cd "$old_pwd"
  wait_url "$BACKEND_URL/get" 20 || { log "backend failed to start"; tail -20 "$LAB/httpbin.log" >&2; return 1; }
}

start_is() {
  local old_pwd="$PWD"
  cd "$LAB"
  taskset -c "$PIN_BACKEND" env RUSTO2_CONFIG=is.yaml ./rusto2-is >is.log 2>&1 &
  echo $! >is.pid
  cd "$old_pwd"
  wait_url "$IS_URL/.well-known/jwks.json" 25 || { log "identity failed to start"; tail -20 "$LAB/is.log" >&2; return 1; }
}

# start_gw <config> [env assignments...]
start_gw() {
  local config="${1:-gw.yaml}"
  shift || true
  local old_pwd="$PWD"
  cd "$LAB"
  taskset -c "$PIN_GW" env RUSTO2_CONFIG="$config" "$@" "${GW_BIN:-$LAB/rusto2-gw}" >gw.log 2>&1 &
  echo $! >gw.pid
  cd "$old_pwd"
  wait_url "$GW_URL/readyz" 25 || { log "gateway failed to start"; tail -20 "$LAB/gw.log" >&2; return 1; }
}

token() {
  local scope="${1:-read}"
  curl -fsS -X POST "$IS_URL/oauth2/token" \
    -d grant_type=client_credentials -d client_id=demo-client \
    -d client_secret=demo-secret --data-urlencode "scope=$scope" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])'
}

stop_gw() {
  stop_pidfile "$LAB/gw.pid"
  pkill -x -f "$LAB/rusto2-gw" 2>/dev/null || true
  # Wait for the listener to disappear so the next bind cannot race.
  for _ in $(seq 1 50); do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$GW_PORT") 2>/dev/null; then return 0; fi
    sleep 0.02
  done
}

pid_of() { cat "$LAB/$1.pid" 2>/dev/null || true; }
rss_kib() { awk '/^VmRSS:/{print $2}' "/proc/$1/status" 2>/dev/null || echo 0; }
# Fork-free RSS for the soak sampler: a builtin read of /proc/<pid>/statm.
rss_kib_fast() {
  local -a fields
  read -r -a fields <"/proc/$1/statm" 2>/dev/null || { echo 0; return; }
  echo $(( ${fields[1]:-0} * 4 ))
}
hwm_kib() { awk '/^VmHWM:/{print $2}' "/proc/$1/status" 2>/dev/null || echo 0; }
cpu_ticks() { awk '{print $14+$15}' "/proc/$1/stat" 2>/dev/null || echo 0; }

# run_one <phase> <scenario> <url> <conns> <rate|none> <duration> <rep> <token|->
run_one() {
  local phase="$1" scenario="$2" url="$3" conns="$4" rate="$5" dur="$6" rep="$7" tok="$8"
  local dir="$RESULTS/$phase"
  mkdir -p "$dir"
  local out="$dir/${scenario}__c${conns}__q${rate}__r${rep}"
  local metric_pid
  metric_pid="$(cat "$METRIC_PIDFILE" 2>/dev/null || true)"
  local t_before
  t_before="$(cpu_ticks "$metric_pid")"

  local -a args=(--no-tui -z "$dur" -c "$conns" -o "$out.json" --output-format json)
  if [ "$rate" != "none" ]; then
    args+=(-q "$rate" --latency-correction)
  fi
  if [ "$tok" != "-" ]; then
    args+=(-H "Authorization: Bearer $tok")
  fi
  taskset -c "$PIN_LOAD" oha "${args[@]}" "$url" >"$out.log" 2>&1 || true

  local t_afte
  t_after="$(cpu_ticks "$metric_pid")"
  {
    echo "phase=$phase"
    echo "scenario=$scenario"
    echo "url=$url"
    echo "conns=$conns"
    echo "rate=$rate"
    echo "duration=$dur"
    echo "rep=$rep"
    echo "cpu_ticks_delta=$(( t_after - t_before ))"
    echo "clk_tck=$(getconf CLK_TCK)"
    echo "gw_rss_kib=$(rss_kib "$metric_pid")"
    echo "gw_hwm_kib=$(hwm_kib "$metric_pid")"
    echo "timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    if [ -n "${EXTRA_META:-}" ]; then echo "extra=$EXTRA_META"; fi
  } >"$out.meta"
}

warmup() {
  local url="$1" conns="$2" tok="$3"
  local -a args=(--no-tui -z 2s -c "$conns")
  if [ "$tok" != "-" ]; then args+=(-H "Authorization: Bearer $tok"); fi
  taskset -c "$PIN_LOAD" oha "${args[@]}" "$url" >/dev/null 2>&1 || true
}

# run_matrix <phase> <scenario> <url> <conns-list> <rate|none> <duration> <reps> <token|->
run_matrix() {
  local phase="$1" scenario="$2" url="$3" conns_list="$4" rate="$5" dur="$6" reps="$7" tok="$8"
  local c 
  for c in $conns_list; do
    warmup "$url" "$c" "$tok"
    for r in $(seq 1 "$reps"); do
      run_one "$phase" "$scenario" "$url" "$c" "$rate" "$dur" "$r" "$tok"
    done
    log "$scenario c=$c done"
  done
}
