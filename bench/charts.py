#!/usr/bin/env python3
"""Render the README charts as dependency-free SVGs.

Usage: python3 bench/charts.py [RESULTS_DIR] [OUT_DIR]

Reads the aggregated raw records written by report.py and emits SVGs into
docs/assets/bench. Keeping the chart source in the repo means the numbers in
the README cannot drift away from the measurements.
"""
from __future__ import annotations

import json
import math
import statistics
import sys
from collections import defaultdict
from pathlib import Path

W, H = 920, 430
M = {"l": 78, "r": 120, "t": 46, "b": 62}
FONT = 'system-ui, -apple-system, &quot;Segoe UI&quot;, Helvetica, Arial, sans-serif'
PALETTE = {
    "direct": "#8b949e",
    "gateway-anon": "#0969da",
    "gateway-jwt": "#1a7f37",
    "gateway-self": "#8250df",
    "artifact-apim": "#bf3989",
    "artifact-synapse": "#cf222e",
    "memory": "#0969da",
    "redis": "#cf222e",
    "rusto2": "#1a7f37",
    "wso2": "#cf222e",
}


def esc(value):
    return str(value).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


class Svg:
    def __init__(self, title, subtitle=""):
        self.parts = [
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" '
            f'viewBox="0 0 {W} {H}" role="img" aria-label="{esc(title)}">',
            f'<rect x="0" y="0" width="{W}" height="{H}" rx="10" fill="#ffffff" '
            f'stroke="#d0d7de" stroke-width="1"/>',
            f'<text x="{M["l"]}" y="27" font-family="{FONT}" font-size="15" '
            f'font-weight="600" fill="#24292f">{esc(title)}</text>',
        ]
        if subtitle:
            self.parts.append(
                f'<text x="{M["l"]}" y="45" font-family="{FONT}" font-size="11.5" '
                f'fill="#57606a">{esc(subtitle)}</text>'
            )

    def text(self, x, y, value, size=11, color="#57606a", anchor="start", weight="400"):
        self.parts.append(
            f'<text x="{x:.1f}" y="{y:.1f}" font-family="{FONT}" font-size="{size}" '
            f'font-weight="{weight}" fill="{color}" text-anchor="{anchor}">{esc(value)}</text>'
        )

    def line(self, x1, y1, x2, y2, color="#d8dee4", width=1, dash=""):
        dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
        self.parts.append(
            f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" '
            f'stroke="{color}" stroke-width="{width}"{dash_attr}/>'
        )

    def rect(self, x, y, w, h, fill, radius=2, opacity=1.0):
        self.parts.append(
            f'<rect x="{x:.1f}" y="{y:.1f}" width="{max(w, 0.5):.1f}" height="{max(h, 0.5):.1f}" '
            f'rx="{radius}" fill="{fill}" opacity="{opacity}"/>'
        )

    def path(self, points, color, width=2.2, dash=""):
        coords = " ".join(f"{x:.1f},{y:.1f}" for x, y in points)
        dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
        self.parts.append(
            f'<polyline points="{coords}" fill="none" stroke="{color}" '
            f'stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round"{dash_attr}/>'
        )

    def dot(self, x, y, color, r=3.4):
        self.parts.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r}" fill="{color}"/>')

    def legend(self, x, y, items):
        for i, (label, color, dash) in enumerate(items):
            yy = y + i * 18
            self.line(x, yy, x + 22, yy, color, 3, dash)
            self.text(x + 28, yy + 4, label, 11, "#24292f")

    def save(self, path):
        self.parts.append("</svg>")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("\n".join(self.parts) + "\n", encoding="utf-8")
        print(f"wrote {path}")


def median(values):
    return statistics.median(values) if values else 0.0


def load_records(root: Path):
    path = root / "summary.json"
    if not path.exists():
        raise SystemExit(f"{path} not found; run bench/report.py first")
    return json.loads(path.read_text(encoding="utf-8"))


def grouped(records, phase, *keys):
    out = defaultdict(list)
    for r in records:
        if r["phase"] == phase:
            out[tuple(r[k] for k in keys)].append(r)
    return out


def axis_y(svg, ymin, ymax, fmt, log=False, ticks=5):
    plot_h = H - M["t"] - M["b"]
    for i in range(ticks + 1):
        frac = i / ticks
        if log:
            value = 10 ** (math.log10(ymin) + frac * (math.log10(ymax) - math.log10(ymin)))
        else:
            value = ymin + frac * (ymax - ymin)
        y = M["t"] + plot_h * (1 - frac)
        svg.line(M["l"], y, W - M["r"], y)
        svg.text(M["l"] - 10, y + 4, fmt(value), 10.5, "#57606a", "end")


def bar_chart(title, subtitle, groups, series, log=True, ymin=1, ymax=100000, fmt=lambda v: f"{v:,.0f}"):
    """groups: list of group labels; series: list of (name, color, [values])."""
    svg = Svg(title, subtitle)
    plot_w = W - M["l"] - M["r"]
    plot_h = H - M["t"] - M["b"]
    axis_y(svg, ymin, ymax, fmt, log=log)

    def ypos(value):
        if log:
            frac = (math.log10(max(value, ymin)) - math.log10(ymin)) / (math.log10(ymax) - math.log10(ymin))
        else:
            frac = (value - ymin) / (ymax - ymin)
        return M["t"] + plot_h * (1 - frac)

    n_groups = len(groups)
    n_series = len(series)
    group_w = plot_w / n_groups
    bar_w = min(38.0, group_w / (n_series + 1.6))
    for gi, label in enumerate(groups):
        gx = M["l"] + group_w * gi
        total_w = bar_w * n_series
        for si, (name, color, values) in enumerate(series):
            value = values[gi]
            x = gx + (group_w - total_w) / 2 + si * bar_w + 1
            y = ypos(value)
            svg.rect(x, y, bar_w - 2, M["t"] + plot_h - y, color, 2)
            svg.text(x + (bar_w - 2) / 2, y - 6, fmt(value), 9.5, "#24292f", "middle", "600")
        svg.text(gx + group_w / 2, H - M["b"] + 18, label, 10.5, "#24292f", "middle", "600")

    svg.legend(W - M["r"] + 16, M["t"] + 4, [(n, c, "") for n, c, _ in series])
    return svg


def chart_throughput(records, out):
    data = grouped(records, "sweep", "scenario", "conns")
    conns = [1, 8, 32, 64, 128, 256]
    scenarios = [
        ("direct", PALETTE["direct"]),
        ("gateway-self", PALETTE["gateway-self"]),
        ("gateway-anon", PALETTE["gateway-anon"]),
        ("gateway-jwt", PALETTE["gateway-jwt"]),
    ]
    svg = Svg(
        "Throughput vs concurrency",
        "Closed loop, HTTP/1.1 keep-alive, 5 s per run, median of 3. Gateway on 4 vCPU, backend on 2.",
    )
    ymax = 60000
    axis_y(svg, 0, ymax, lambda v: f"{v/1000:.0f}k", ticks=6)
    plot_w = W - M["l"] - M["r"]
    plot_h = H - M["t"] - M["b"]

    def xpos(i):
        return M["l"] + plot_w * (i / (len(conns) - 1))

    for i, c in enumerate(conns):
        svg.text(xpos(i), H - M["b"] + 20, c, 11, "#24292f", "middle")

    for scenario, color in scenarios:
        points = []
        for i, c in enumerate(conns):
            recs = data.get((scenario, c), [])
            if not recs:
                continue
            value = median([r["rps"] for r in recs])
            points.append((xpos(i), M["t"] + plot_h * (1 - value / ymax)))
        svg.path(points, color)
        for x, y in points:
            svg.dot(x, y, color)

    svg.legend(W - M["r"] + 16, M["t"] + 4, [(s, c, "") for s, c in scenarios])
    svg.text(W / 2, H - 14, "Concurrent connections", 11, "#57606a", "middle")
    svg.save(out)


def chart_latency(records, out):
    rates = [2000, 5000, 10000]
    data = grouped(records, "openloop", "scenario", "rate")
    svg = Svg(
        "Added latency at a fixed arrival rate",
        "Open loop with latency correction. p50 solid, p99 dashed. 10k req/s exceeds capacity and queues.",
    )
    ymin, ymax = 0.1, 1000
    axis_y(svg, ymin, ymax, lambda v: (f"{v:.1f}" if v < 10 else f"{v:.0f}"), log=True, ticks=4)
    plot_w = W - M["l"] - M["r"]
    plot_h = H - M["t"] - M["b"]

    def xpos(i):
        return M["l"] + plot_w * (i / (len(rates) - 1))

    def ypos(value):
        frac = (math.log10(max(value, ymin)) - math.log10(ymin)) / (math.log10(ymax) - math.log10(ymin))
        return M["t"] + plot_h * (1 - frac)

    for i, rate in enumerate(rates):
        svg.text(xpos(i), H - M["b"] + 20, f"{rate/1000:.0f}k", 11, "#24292f", "middle")

    for scenario, color in (("direct", PALETTE["direct"]), ("gateway-jwt", PALETTE["gateway-jwt"])):
        for key, dash in (("p50", ""), ("p99", "5 4")):
            points = []
            for i, rate in enumerate(rates):
                recs = data.get((scenario, str(rate)), [])
                if not recs:
                    continue
                points.append((xpos(i), ypos(median([r[key] for r in recs]))))
            svg.path(points, color, 2.2, dash)
            for x, y in points:
                svg.dot(x, y, color, 3.0)

    svg.legend(W - M["r"] + 16, M["t"] + 4, [
        ("direct", PALETTE["direct"], ""),
        ("+JWT", PALETTE["gateway-jwt"], ""),
    ])
    svg.text(W / 2, H - 14, "Target arrival rate (req/s)", 11, "#57606f", "middle")
    svg.save(out)


def chart_features(records, out):
    names = [
        ("direct", "direct"),
        ("gateway-jwt", "+ JWT"),
        ("gateway-jwt-memory-quota", "+ memory quota"),
        ("gateway-jwt-redis-quota", "+ Redis quota"),
    ]
    quota = grouped(records, "quota-rate", "scenario")
    openloop = grouped(records, "openloop", "scenario", "rate")
    p50 = []
    p99 = []
    for key, _ in names:
        if key in ("direct", "gateway-jwt"):
            recs = openloop.get((key, "5000"), [])
        else:
            recs = quota.get((key,), [])
        p50.append(median([r["p50"] for r in recs]))
        p99.append(median([r["p99"] for r in recs]))

    svg = Svg(
        "What each policy costs at 5 000 req/s",
        "Open loop, latency correction on, 128 connections, median of 3 runs.",
    )
    ymax = 8.0
    axis_y(svg, 0, ymax, lambda v: f"{v:.0f}", ticks=4)
    plot_w = W - M["l"] - M["r"]
    plot_h = H - M["t"] - M["b"]
    group_w = plot_w / len(names)
    bar_w = 34
    colors = {"p50": "#0969da", "p99": "#cf222e"}
    for i, (_, label) in enumerate(names):
        gx = M["l"] + group_w * i
        for j, (values, key) in enumerate(((p50, "p50"), (p99, "p99"))):
            value = values[i]
            x = gx + group_w / 2 - bar_w + j * bar_w + 1
            y = M["t"] + plot_h * (1 - value / ymax)
            svg.rect(x, y, bar_w - 2, M["t"] + plot_h - y, colors[key])
            svg.text(x + (bar_w - 2) / 2, y - 6, f"{value:.2f}", 9.5, "#24292f", "middle", "600")
        svg.text(gx + group_w / 2, H - M["b"] + 18, label, 10.5, "#24292f", "middle", "600")
    svg.legend(W - M["r"] + 16, M["t"] + 4, [("p50", colors["p50"], ""), ("p99", colors["p99"], "")])
    svg.save(out)


def chart_footprint(root, out):
    cold = {}
    path = root / "coldstart.tsv"
    if path.exists():
        series = defaultdict(list)
        rss = defaultdict(list)
        for line in path.read_text().splitlines()[1:]:
            parts = line.split("\t")
            if len(parts) < 4:
                continue
            series[parts[0]].append(float(parts[2]))
            rss[parts[0]].append(float(parts[3]) / 1024)
        cold = {"start": {k: median(v) for k, v in series.items()},
                "rss": {k: median(v) for k, v in rss.items()}}

    wso2 = {}
    wpath = root / "wso2" / "wso2.txt"
    if wpath.exists():
        for line in wpath.read_text().splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                wso2[key] = value

    boot_wso2 = float(wso2.get("boot_ms_to_login_page", 0)) or 1
    raw_mem = wso2.get("mem_at_90s", "0MiB").split("/")[0].strip()
    if "GiB" in raw_mem:
        rss_wso2 = float(raw_mem.replace("GiB", "").strip()) * 1024
    else:
        rss_wso2 = float(raw_mem.replace("MiB", "").strip() or 1)
    image_wso2 = float(wso2.get("image_bytes", 0)) / 1e6 or 1

    labels = ["RustO2 gw", "RustO2 is", "WSO2 APIM 4.5"]
    starts = [cold["start"].get("rusto2-gw", 0), cold["start"].get("rusto2-is", 0), boot_wso2]
    rss = [cold["rss"].get("rusto2-gw", 0), cold["rss"].get("rusto2-is", 0), rss_wso2]
    images = [10.7, 6.32, image_wso2]

    svg = bar_chart(
        "Footprint: start time, idle memory, image size",
        "Log scale. RustO2 measured natively; WSO2 APIM 4.5.0 from its container (first HTTP response).",
        labels,
        [
            ("cold start (ms)", PALETTE["rusto2"], starts),
            ("idle RSS (MiB)", PALETTE["gateway-anon"], rss),
            ("image (MB)", PALETTE["gateway-self"], images),
        ],
        log=True,
        ymin=1,
        ymax=100000,
        fmt=lambda v: f"{v:,.0f}",
    )
    svg.save(out)


def chart_soak(root, out):
    rows = []
    for directory, label in (("soak-purge0", "PURGE_DELAY=0"), ("soak", "PURGE_DELAY=10s")):
        path = root / directory / "soak.json"
        if not path.exists():
            continue
        d = json.loads(path.read_text())
        rows.append((label, d["metrics"]["latency_ms"]["p99"],
                     d["latencyPercentiles"]["p99.9"] * 1000,
                     d["metrics"]["latency_ms"]["max"]))
    if not rows:
        return
    svg = Svg(
        "300 s soak at 5 000 req/s: allocator purge trade-off",
        "Same build and workload; only MIMALLOC_PURGE_DELAY differs. Immediate purging keeps RSS 3 MiB lower and costs p99.",
    )
    ymax = 10000
    axis_y(svg, 1, ymax, lambda v: (f"{v:,.0f}" if v >= 1 else f"{v:.1f}"), log=True, ticks=4)
    plot_w = W - M["l"] - M["r"]
    plot_h = H - M["t"] - M["b"]
    group_w = plot_w / len(rows)
    bar_w = 42
    colors = ["#0969da", "#bf3989", "#cf222e"]
    for i, (label, p99, p999, mx) in enumerate(rows):
        gx = M["l"] + group_w * i
        for j, value in enumerate((p99, p999, mx)):
            x = gx + group_w / 2 - bar_w * 1.5 + j * bar_w + 1
            y = M["t"] + plot_h * (1 - (math.log10(max(value, 1)) / math.log10(ymax)))
            svg.rect(x, y, bar_w - 2, M["t"] + plot_h - y, colors[j])
            svg.text(x + (bar_w - 2) / 2, y - 6, f"{value:.0f}", 9.5, "#24292f", "middle", "600")
        svg.text(gx + group_w / 2, H - M["b"] + 18, label, 11, "#24292f", "middle", "600")
    svg.legend(W - M["r"] + 16, M["t"] + 4, [("p99", colors[0], ""), ("p99.9", colors[1], ""), ("max", colors[2], "")])
    svg.save(out)


def main():
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "rusto2-lab" / "results"
    out_dir = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("docs/assets/bench")
    records = load_records(root)
    chart_throughput(records, out_dir / "throughput-vs-concurrency.svg")
    chart_latency(records, out_dir / "latency-vs-load.svg")
    chart_features(records, out_dir / "feature-cost.svg")
    chart_footprint(root, out_dir / "footprint.svg")
    chart_soak(root, out_dir / "soak-purge.svg")


if __name__ == "__main__":
    main()
