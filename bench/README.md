# Native benchmark harness

This directory contains the harness behind the numbers in
[`docs/BENCHMARKS.md`](../docs/BENCHMARKS.md). It runs the real static musl
binaries natively, pinned to CPU cores, and produces machine-readable results
plus the SVGs embedded in the README.

The Compose-based `scripts/bench.sh` still exists for the GitHub Actions
release artifact. This harness is the one to use when you want stable numbers:
it removes Docker networking from the path, separates server and load
generator cores, and reports medians over repeated runs.

## Prerequisites

- Linux, or WSL2 (the harness uses `taskset`, `/proc` and `/dev/tcp`)
- Docker (to build the musl binaries in the official Rust image)
- `oha` 1.16+ in `PATH` (`bash scripts/install-oha.sh`)
- `go-httpbin` 2.26.0. `setup.sh` reuses `~/rusto2-bench/go-httpbin` if present;
  otherwise download it from
  <https://github.com/mccutchen/go-httpbin/releases> and drop it in
  `~/rusto2-lab/go-httpbin`.
- Optional: Docker image `wso2/wso2am:4.5.0` for the reference footprint run

## Quick start

```bash
bash bench/setup.sh --build      # build + assemble ~/rusto2-lab
bash bench/run_coldstart.sh      # 10 cold starts per process
bash bench/run_e2e.sh            # sweep, feature matrix, open loop, quotas
bash bench/run_quota_rate.sh     # memory vs Redis quota at a fixed rate
bash bench/run_body.sh           # 1 KiB .. 8 MiB request bodies
bash bench/run_soak.sh           # 300 s at 5 000 req/s
bash bench/run_idp.sh            # token issuance and JWKS
bash bench/control_direct.sh     # 60 s direct-backend control run
bash bench/run_wso2.sh           # optional WSO2 APIM reference point
python3 bench/report.py          # results/summary.md + summary.json
python3 bench/charts.py          # docs/assets/bench/*.svg
```

Each script starts and stops its own stack. Run them sequentially: they all
bind the same ports, and concurrent runs would invalidate the measurements.

## Ports and layout

| Process | Address | CPU |
|---|---|---|
| `rusto2-gw` | `127.0.0.1:28080` | 2-5 |
| `rusto2-is` | `127.0.0.1:29000` | 0-1 |
| `go-httpbin` | `127.0.0.1:28081` | 0-1 |
| Redis (quota run) | `127.0.0.1:26379` | Docker |
| `oha` | — | 6-7 |

Ports are deliberately non-default so the harness can run next to the Compose
demo stack on 8080/9000/6379. Override the pinning with `PIN_BACKEND`,
`PIN_GW`, `PIN_LOAD`, and the sizes with `REPS`, `DUR`, `CONNS`, `SOAK_SECS`.

The lab directory (`~/rusto2-lab`) is disposable: `setup.sh` recreates it from
the working tree. Results land in `~/rusto2-lab/results`.

## Reading the results

- Every throughput table is the **median of `REPS` runs**, with the min-max
  range. A single lucky run is not a benchmark result.
- `openloop/` runs use `oha -q --latency-correction`; these are the numbers to
  quote for added latency. `sweep/` and `feature/` are closed-loop and include
  queueing at the saturation point.
- `cpu_us_req` is the gateway's `utime + stime` delta divided by requests. It
  includes syscalls; it is useful for capacity planning, not as a CPU profile.
- `gw_rss_kib` is sampled after the run. For memory over time use `soak/`, which
  samples `statm` every 5 s.
- The direct-backend rows have no gateway CPU/RSS values on purpose.

## Notes

- `MIMALLOC_PURGE_DELAY` defaults to `0` (matching `docker-compose.yml`). The
  soak A/B in the docs uses `MIMALLOC_PURGE_DELAY=10000`; override it on the
  command line to reproduce that row.
- `gw-soak.yaml` is `gw-artifacts.yaml` with the circuit breaker effectively
  disabled, so a few transient upstream errors cannot turn a memory soak into
  a `503` storm.
- `run_wso2.sh` measures start time to the first HTTP response, idle RSS and
  image size only. It is not a throughput comparison and is not run in CI.
