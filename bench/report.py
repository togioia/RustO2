#!/usr/bin/env python3
"""Aggregate the raw oha JSON files in the bench results tree.

Usage: python3 bench/report.py [RESULTS_DIR]

Produces <RESULTS>/summary.md and <RESULTS>/summary.json. Every table reports
the median over the repetitions and the min-max spread, never the best run.
"""
from __future__ import annotations

import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def median(values):
    return statistics.median(values) if values else 0.0


def read_meta(path: Path) -> dict:
    meta = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            meta[key] = value
    return meta


def load_records(root: Path):
    records = []
    for meta_path in sorted(root.rglob("*.meta")):
        json_path = meta_path.with_suffix(".json")
        meta = read_meta(meta_path)
        if not json_path.exists():
            continue
        try:
            data = json.loads(json_path.read_text(encoding="utf-8", errors="replace"))
        except json.JSONDecodeError:
            continue
        metrics = data.get("metrics", {})
        latency = metrics.get("latency_ms", {})
        percentiles = data.get("latencyPercentiles", {})
        status = data.get("statusCodeDistribution", {}) or {}
        errors = data.get("errorDistribution", {}) or {}
        requests = sum(int(v) for v in status.values()) + sum(int(v) for v in errors.values())
        clk = float(meta.get("clk_tck") or 100)
        ticks = float(meta.get("cpu_ticks_delta") or 0)
        cpu_us = (ticks / clk) / requests * 1_000_000 if requests and ticks else None
        records.append(
            {
                "phase": meta.get("phase", ""),
                "scenario": meta.get("scenario", ""),
                "conns": int(float(meta.get("conns") or 0)),
                "rate": meta.get("rate", "none"),
                "requests": requests,
                "rps": float(metrics.get("requests_per_sec") or 0),
                "p50": float(latency.get("p50") or 0),
                "p95": float(latency.get("p95") or 0),
                "p99": float(latency.get("p99") or 0),
                "p999": float(percentiles.get("p99.9") or 0) * 1000,
                "max": float(latency.get("max") or 0),
                "cpu_us_req": cpu_us,
                "gw_rss_mib": float(meta.get("gw_rss_kib") or 0) / 1024,
                "gw_hwm_mib": float(meta.get("gw_hwm_kib") or 0) / 1024,
                "extra": meta.get("extra", ""),
                "status": status,
                "errors": errors,
            }
        )
    return records


def group(records, *keys):
    out = defaultdict(list)
    for record in records:
        out[tuple(record[k] for k in keys)].append(record)
    return out


def agg(records):
    rps = [r["rps"] for r in records]
    cpu = [r["cpu_us_req"] for r in records if r["cpu_us_req"]]
    return {
        "n": len(records),
        "rps": median(rps),
        "rps_min": min(rps) if rps else 0,
        "rps_max": max(rps) if rps else 0,
        "p50": median([r["p50"] for r in records]),
        "p95": median([r["p95"] for r in records]),
        "p99": median([r["p99"] for r in records]),
        "p999": median([r["p999"] for r in records]),
        "max": median([r["max"] for r in records]),
        "cpu_us_req": median(cpu),
        "gw_rss_mib": median([r["gw_rss_mib"] for r in records]),
        "gw_hwm_mib": max((r["gw_hwm_mib"] for r in records), default=0),
        "requests": sum(r["requests"] for r in records),
    }


def fmt(value, digits=1):
    return f"{value:,.{digits}f}".replace(",", " ")


def table(headers, rows):
    lines = ["| " + " | ".join(headers) + " |", "|" + "|".join(["---"] * len(headers)) + "|"]
    lines += ["| " + " | ".join(str(c) for c in row) + " |" for row in rows]
    return "\n".join(lines)


def main():
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "rusto2-lab" / "results"
    records = load_records(root)
    if not records:
        print(f"no results under {root}", file=sys.stderr)
        return 1

    out = ["# Benchmark summary", ""]
    out.append(f"Raw runs: {len(records)}. Values are the median over repetitions; "
               "the range is the min-max across those repetitions.")
    out.append("")

    # --- cold start ---------------------------------------------------------
    cold_path = root / "coldstart.tsv"
    if cold_path.exists():
        rows = []
        values = defaultdict(list)
        rss = defaultdict(list)
        for line in cold_path.read_text().splitlines()[1:]:
            parts = line.split("\t")
            if len(parts) < 4:
                continue
            name, _rep, ms, rss_kib = parts[0], parts[1], float(parts[2]), float(parts[3])
            values[name].append(ms)
            rss[name].append(rss_kib / 1024)
        for name, series in values.items():
            rows.append([name, fmt(median(series), 1), f"{min(series):.0f}-{max(series):.0f}",
                         fmt(median(rss[name]), 2)])
        out += ["## Cold start", "", table(
            ["Process", "Median ms to ready", "Range", "Idle RSS (MiB)"], rows), ""]

    # --- sweep --------------------------------------------------------------
    sweep = group([r for r in records if r["phase"] == "sweep"], "scenario", "conns")
    if sweep:
        rows = []
        for (scenario, conns), recs in sorted(sweep.items(), key=lambda kv: (kv[0][0], kv[0][1])):
            a = agg(recs)
            rows.append([scenario, conns, fmt(a["rps"], 0), f'{a["rps_min"]:.0f}-{a["rps_max"]:.0f}',
                         fmt(a["p50"], 2), fmt(a["p99"], 2), fmt(a["p999"], 2)])
        out += ["## Closed-loop sweep", "", table(
            ["Scenario", "Conns", "Req/s", "Range", "p50 ms", "p99 ms", "p99.9 ms"], rows), ""]

    # --- features -----------------------------------------------------------
    feature = group([r for r in records if r["phase"] == "feature"], "scenario")
    if feature:
        rows = []
        for (scenario,), recs in sorted(feature.items()):
            a = agg(recs)
            cpu = f'{a["cpu_us_req"]:.1f}' if a["cpu_us_req"] and scenario != "direct" else "-"
            rss = fmt(a["gw_rss_mib"], 1) if scenario != "direct" else "-"
            rows.append([scenario, fmt(a["rps"], 0), fmt(a["p50"], 3), fmt(a["p99"], 3),
                         fmt(a["p999"], 3), cpu, rss])
        out += ["## Feature matrix (64 connections, 10 s)", "", table(
            ["Scenario", "Req/s", "p50 ms", "p99 ms", "p99.9 ms", "CPU us/req", "GW RSS MiB"], rows), ""]

    # --- identity -----------------------------------------------------------
    idp = group([r for r in records if r["phase"] == "idp"], "scenario")
    if idp:
        rows = []
        for (scenario,), recs in sorted(idp.items()):
            a = agg(recs)
            rows.append([scenario, fmt(a["rps"], 0), fmt(a["p50"], 3), fmt(a["p99"], 3),
                         fmt(a["p999"], 3), f'{a["cpu_us_req"]:.1f}' if a["cpu_us_req"] else "-",
                         fmt(a["gw_rss_mib"], 1)])
        out += ["## Identity server (32 connections)", "", table(
            ["Scenario", "Req/s", "p50 ms", "p99 ms", "p99.9 ms", "CPU us/req", "IS RSS MiB"], rows), ""]

    # --- open loop ----------------------------------------------------------
    openloop = group([r for r in records if r["phase"] == "openloop"], "scenario", "rate")
    if openloop:
        rows = []
        for (scenario, rate), recs in sorted(openloop.items(), key=lambda kv: (kv[0][0], int(kv[0][1]))):
            a = agg(recs)
            rows.append([scenario, rate, fmt(a["rps"], 0), fmt(a["p50"], 2), fmt(a["p99"], 2),
                         fmt(a["p999"], 2), fmt(a["max"], 2),
                         f'{a["cpu_us_req"]:.1f}' if a["cpu_us_req"] else "-"])
        out += ["## Open-loop (fixed arrival rate)", "", table(
            ["Scenario", "Target req/s", "Achieved", "p50 ms", "p99 ms", "p99.9 ms", "max ms", "CPU us/req"], rows), ""]

    # --- quota --------------------------------------------------------------
    quota = group([r for r in records if r["phase"] == "quota"], "scenario")
    if quota:
        rows = []
        for (scenario,), recs in sorted(quota.items()):
            a = agg(recs)
            rows.append([scenario, fmt(a["rps"], 0), fmt(a["p50"], 3), fmt(a["p99"], 3),
                         f'{a["cpu_us_req"]:.1f}' if a["cpu_us_req"] else "-"])
        out += ["## Quota backend at saturation (64 connections)", "", table(
            ["Scenario", "Req/s", "p50 ms", "p99 ms", "CPU us/req"], rows), ""]

    quota_rate = group([r for r in records if r["phase"] == "quota-rate"], "scenario")
    if quota_rate:
        rows = []
        for (scenario,), recs in sorted(quota_rate.items()):
            a = agg(recs)
            rows.append([scenario, fmt(a["rps"], 0), fmt(a["p50"], 3), fmt(a["p95"], 3),
                         fmt(a["p99"], 3), fmt(a["p999"], 3)])
        out += ["## Quota backend at a fixed 5 000 req/s", "", table(
            ["Scenario", "Achieved", "p50 ms", "p95 ms", "p99 ms", "p99.9 ms"], rows), ""]

    # --- body ---------------------------------------------------------------
    body = group([r for r in records if r["phase"] == "body"], "scenario")
    if body:
        rows = []
        for (scenario,), recs in sorted(
            body.items(),
            key=lambda kv: (
                int(kv[1][0]["extra"].split("=", 1)[1]) if "bytes=" in kv[1][0]["extra"] else 0,
                kv[0],
            ),
        ):
            a = agg(recs)
            size = int(recs[0]["extra"].split("=", 1)[1]) if "bytes=" in recs[0]["extra"] else 0
            label = f"{size / 1024:.0f} KiB" if size < 1024 * 1024 else f"{size / 1024 / 1024:.0f} MiB"
            rss = fmt(a["gw_rss_mib"], 1) if not scenario.startswith("direct") else "-"
            rows.append([scenario, label, fmt(a["rps"], 0), fmt(a["p50"], 2), fmt(a["p99"], 2), rss])
        out += ["## Large-body streaming (16 connections)", "", table(
            ["Scenario", "Request body", "Req/s", "p50 ms", "p99 ms", "GW RSS MiB"], rows), ""]

    # --- soak ---------------------------------------------------------------
    soak_rows = []
    for soak_dir, label in (("soak", "purge delay 10 s"), ("soak-purge0", "purge delay 0 (compose default)")):
        soak_path = root / soak_dir / "soak.json"
        rss_path = root / soak_dir / "rss.tsv"
        if not soak_path.exists() or not rss_path.exists():
            continue
        data = json.loads(soak_path.read_text())
        metrics = data.get("metrics", {})
        latency = metrics.get("latency_ms", {})
        percentiles = data.get("latencyPercentiles", {})
        rss = []
        for line in rss_path.read_text().splitlines()[1:]:
            parts = line.split("\t")
            if len(parts) >= 2:
                rss.append(float(parts[1]) / 1024)
        soak_rows.append([
            label,
            fmt(float(metrics.get("requests_per_sec") or 0), 0),
            fmt(float(latency.get("p50") or 0), 2),
            fmt(float(latency.get("p99") or 0), 2),
            fmt(float(percentiles.get("p99.9") or 0) * 1000, 1),
            fmt(float(latency.get("max") or 0), 1),
            f"{min(rss):.1f}-{max(rss):.1f}" if rss else "-",
        ])
    if soak_rows:
        out += ["## Soak (300 s at 5 000 req/s, 128 connections)", "", table(
            ["MIMALLOC_PURGE_DELAY", "Req/s", "p50 ms", "p99 ms", "p99.9 ms", "max ms", "RSS MiB"], soak_rows), ""]

    summary = "\n".join(out)
    (root / "summary.md").write_text(summary, encoding="utf-8")
    (root / "summary.json").write_text(json.dumps(records, indent=2), encoding="utf-8")
    print(summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
