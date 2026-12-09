#!/usr/bin/env python3
"""Turn build-health.csv into a self-contained build-health dashboard.

No JavaScript, no CDN, no build step: the charts are SVG computed here and
written into the HTML. That means the page renders instantly, works offline,
survives a strict content-security-policy, and has no supply chain to trust.

    ./Scripts/render-health.py build-health.csv site/index.html

Reads the CSV that Scripts/build-health.sh writes. Standard library only.
"""

from __future__ import annotations

import csv
import html
import os
import statistics
import sys
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

JOB_ORDER = ["App", "Server", "Release archive"]
SERIES = ["#c2410c", "#0f766e", "#6d28d9"]


# ---------------------------------------------------------------- loading


def load(path: Path) -> list[dict]:
    with path.open(newline="", encoding="utf-8") as fh:
        rows = list(csv.DictReader(fh))
    if not rows:
        sys.exit(f"{path}: no rows")
    for r in rows:
        r["duration_s"] = int(float(r["duration_s"]))
    return rows


def secs(n: float | None) -> str:
    if n is None:
        return "—"
    n = round(n)
    return f"{n // 60}m {n % 60:02d}s" if n >= 60 else f"{n}s"


# ---------------------------------------------------------------- shaping


def summarise(rows: list[dict]) -> dict:
    runs: dict[str, dict] = {}
    for r in rows:
        run = runs.setdefault(
            r["run_id"],
            {
                "commit": r["commit"],
                "title": r["title"],
                "conclusion": r["run_conclusion"],
                "created": r["run_created"],
                "wall": 0,
            },
        )
        run["wall"] = max(run["wall"], r["duration_s"])

    ordered = sorted(runs.items(), key=lambda kv: kv[1]["created"])

    jobs = []
    for name in JOB_ORDER:
        mine = [r for r in rows if r["job"] == name]
        if not mine:
            continue
        ok = sorted(r["duration_s"] for r in mine if r["job_conclusion"] == "success")
        jobs.append(
            {
                "job": name,
                "n": len(mine),
                "median": statistics.median(ok) if ok else None,
                "worst": max(ok) if ok else None,
                "bad": sum(1 for r in mine if r["job_conclusion"] != "success"),
            }
        )

    green = sum(1 for _, v in ordered if v["conclusion"] == "success")
    walls = sorted(v["wall"] for _, v in ordered)
    ranked = sorted(
        (j for j in jobs if j["median"] is not None),
        key=lambda j: j["median"],
        reverse=True,
    )

    return {
        "runs": ordered,
        "jobs": jobs,
        "total": len(ordered),
        "green": green,
        "rate": round(green / len(ordered) * 100) if ordered else 0,
        "median_wall": statistics.median(walls) if walls else None,
        "slowest": ranked[0] if ranked else None,
        "fastest": ranked[-1] if ranked else None,
    }


# ---------------------------------------------------------------- drawing


def bars(jobs: list[dict]) -> str:
    """Median per job, with the worst run behind it as context."""
    data = [j for j in jobs if j["median"] is not None]
    data.sort(key=lambda j: j["median"], reverse=True)
    if not data:
        return ""

    w, row_h, pad_l, pad_r = 760, 46, 120, 16
    h = len(data) * row_h + 8
    top = max(j["worst"] for j in data) * 1.04
    scale = (w - pad_l - pad_r) / top

    out = [
        f'<svg viewBox="0 0 {w} {h}" role="img" '
        f'aria-label="Median and slowest duration for each job.">'
    ]
    for i, j in enumerate(data):
        y = i * row_h + 6
        bh = 22
        colour = SERIES[JOB_ORDER.index(j["job"]) % len(SERIES)]
        out.append(
            f'<text x="0" y="{y + bh - 5}" class="lab">{html.escape(j["job"])}</text>'
            f'<rect x="{pad_l}" y="{y}" width="{max(j["worst"] * scale, 1):.1f}" '
            f'height="{bh}" rx="3" class="ghost"/>'
            f'<rect x="{pad_l}" y="{y}" width="{max(j["median"] * scale, 1):.1f}" '
            f'height="{bh}" rx="3" fill="{colour}"/>'
            f'<text x="{pad_l + j["median"] * scale + 8:.1f}" y="{y + bh - 6}" '
            f'class="val">{secs(j["median"])}'
            f'<tspan class="dim"> worst {secs(j["worst"])}</tspan></text>'
        )
    out.append("</svg>")
    return "".join(out)


def lines(rows: list[dict], runs: list[tuple[str, dict]]) -> str:
    """Every job's duration, run by run, oldest on the left."""
    if len(runs) < 2:
        return ""

    index = {rid: i for i, (rid, _) in enumerate(runs)}
    w, h = 760, 300
    m_l, m_r, m_t, m_b = 46, 12, 10, 28
    top = max(r["duration_s"] for r in rows) * 1.08
    sx = lambda i: m_l + i * (w - m_l - m_r) / (len(runs) - 1)
    sy = lambda v: h - m_b - (v / top) * (h - m_t - m_b)

    out = [
        f'<svg viewBox="0 0 {w} {h}" role="img" aria-label="Duration of each job '
        f'across {len(runs)} runs, oldest first.">'
    ]

    step = max(60, int(top / 4 // 60 * 60)) or 60
    v = 0
    while v <= top:
        out.append(
            f'<line x1="{m_l}" y1="{sy(v):.1f}" x2="{w - m_r}" y2="{sy(v):.1f}" class="grid"/>'
            f'<text x="{m_l - 8}" y="{sy(v) + 4:.1f}" class="tick" text-anchor="end">'
            f'{v // 60}m</text>'
        )
        v += step

    for i, (_, run) in enumerate(runs):
        if i % max(1, len(runs) // 6) == 0:
            out.append(
                f'<text x="{sx(i):.1f}" y="{h - 8}" class="tick" '
                f'text-anchor="middle">{html.escape(run["commit"])}</text>'
            )

    for name in JOB_ORDER:
        pts = sorted(
            (p for p in rows if p["job"] == name),
            key=lambda p: index[p["run_id"]],
        )
        if not pts:
            continue
        colour = SERIES[JOB_ORDER.index(name) % len(SERIES)]
        path = " ".join(
            f'{"M" if k == 0 else "L"}{sx(index[p["run_id"]]):.1f},{sy(p["duration_s"]):.1f}'
            for k, p in enumerate(pts)
        )
        out.append(f'<path d="{path}" fill="none" stroke="{colour}" stroke-width="2" '
                   f'stroke-linejoin="round"/>')
        for p in pts:
            ok = p["job_conclusion"] == "success"
            out.append(
                f'<circle cx="{sx(index[p["run_id"]]):.1f}" cy="{sy(p["duration_s"]):.1f}" '
                f'r="{3 if ok else 5}" fill="{colour if ok else "var(--bad)"}">'
                f"<title>{html.escape(name)} · {secs(p['duration_s'])} · "
                f"{html.escape(p['commit'])}"
                f"{'' if ok else ' · ' + html.escape(p['job_conclusion'])}</title></circle>"
            )
    out.append("</svg>")
    return "".join(out)


# ---------------------------------------------------------------- page

CSS = """
:root{--fg:#1a1a18;--dim:#6b6b66;--bg:#fbfaf8;--panel:#fff;--line:#e5e3dd;
--ok:#15803d;--bad:#b91c1c;--warn:#a16207;--ghost:#ebe9e4}
@media(prefers-color-scheme:dark){:root{--fg:#ecebe7;--dim:#9b9a94;--bg:#17171a;
--panel:#1f1f22;--line:#303034;--ok:#4ade80;--bad:#f87171;--warn:#fbbf24;--ghost:#2a2a2e}}
*{box-sizing:border-box}
body{margin:0;padding:40px 24px 64px;background:var(--bg);color:var(--fg);
font:16px/1.5 ui-sans-serif,-apple-system,"Segoe UI",Roboto,sans-serif;
-webkit-font-smoothing:antialiased}
.wrap{max-width:820px;margin:0 auto}
h1{font-size:30px;font-weight:600;letter-spacing:-.02em;margin:0 0 8px}
.lede{margin:0 0 32px;color:var(--dim);max-width:62ch}
.lede b{color:var(--fg);font-weight:600}
h2{font-size:18px;font-weight:600;margin:40px 0 4px}
.sub{margin:0 0 16px;font-size:13px;color:var(--dim);max-width:62ch}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px}
.tile{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:16px}
.k{font-size:11px;letter-spacing:.06em;text-transform:uppercase;color:var(--dim)}
.v{font-size:30px;font-weight:600;letter-spacing:-.02em;margin:6px 0 4px;
font-variant-numeric:tabular-nums}
.v.sm{font-size:19px}
.n{font-size:12px;color:var(--dim);line-height:1.35}
svg{width:100%;height:auto;display:block;overflow:visible}
.lab{font-size:13px;fill:var(--fg)}
.val{font-size:12px;fill:var(--fg);font-variant-numeric:tabular-nums}
.dim{fill:var(--dim)}
.ghost{fill:var(--ghost)}
.grid{stroke:var(--line);stroke-width:1}
.tick{font-size:11px;fill:var(--dim)}
.legend{display:flex;gap:16px;flex-wrap:wrap;font-size:12px;color:var(--dim);margin-bottom:10px}
.legend span{display:inline-flex;align-items:center;gap:6px}
.legend i{width:16px;height:3px;border-radius:2px;display:inline-block}
table{width:100%;border-collapse:collapse;font-size:13px}
th{text-align:left;font-weight:600;color:var(--dim);border-bottom:1px solid var(--line);
padding:8px;white-space:nowrap}
td{border-bottom:1px solid var(--line);padding:8px;vertical-align:top}
td.num{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
code{font:12px/1 ui-monospace,SFMono-Regular,Menlo,monospace}
.ok{color:var(--ok)}.bad{color:var(--bad)}.warn{color:var(--warn)}
footer{margin-top:40px;padding-top:16px;border-top:1px solid var(--line);
font-size:12px;color:var(--dim)}
a{color:inherit}
"""


def render(rows: list[dict], s: dict, repo: str) -> str:
    slow, fast = s["slowest"], s["fastest"]
    ratio = (
        f'{slow["median"] / fast["median"]:.1f}×'
        if slow and fast and fast["median"]
        else "—"
    )

    tr = []
    for _, r in reversed(s["runs"]):
        klass = {"success": "ok", "failure": "bad"}.get(r["conclusion"], "warn")
        word = {"success": "passed", "failure": "failed"}.get(
            r["conclusion"], "superseded"
        )
        tr.append(
            f'<tr><td><code>{html.escape(r["commit"])}</code></td>'
            f'<td>{html.escape(r["title"])}</td>'
            f'<td class="{klass}">{word}</td>'
            f'<td class="num">{secs(r["wall"])}</td></tr>'
        )

    legend = "".join(
        f'<span><i style="background:{SERIES[i % len(SERIES)]}"></i>{html.escape(j)}</span>'
        for i, j in enumerate(JOB_ORDER)
        if any(r["job"] == j for r in rows)
    )

    now = datetime.now(timezone.utc)
    return f"""<!DOCTYPE html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>CI build health — {html.escape(repo)}</title>
<style>{CSS}</style>
</head><body><div class="wrap">

<h1>CI build health</h1>
<p class="lede"><b>{s["green"]}</b> of <b>{s["total"]}</b> runs finished green.
The pipeline is gated by one job — <b>{html.escape(slow["job"]) if slow else "—"}</b>,
at a median <b>{secs(slow["median"]) if slow else "—"}</b> — which is
<b>{ratio}</b> the median of {html.escape(fast["job"]) if fast else "—"}
and carries {slow["bad"] if slow else 0} of the
{sum(j["bad"] for j in s["jobs"])} non-green job results.</p>

<div class="tiles">
  <div class="tile"><div class="k">Runs</div><div class="v">{s["total"]}</div>
    <div class="n">CI only, every event. The dashboard&rsquo;s own runs are
    not counted &mdash; they take 40s and never fail.</div></div>
  <div class="tile"><div class="k">Green</div><div class="v">{s["rate"]}%</div>
    <div class="n">{s["green"]} of {s["total"]}; the rest failed or were superseded</div></div>
  <div class="tile"><div class="k">Median wall time</div>
    <div class="v">{secs(s["median_wall"])}</div>
    <div class="n">Longest job in a run; the jobs run in parallel</div></div>
  <div class="tile"><div class="k">Slowest job</div>
    <div class="v sm">{html.escape(slow["job"]) if slow else "—"}</div>
    <div class="n">{ratio} the fastest job&rsquo;s median</div></div>
</div>

<h2>Where the time goes</h2>
<p class="sub">Median seconds per job. The pale bar behind each is its slowest run.</p>
{bars(s["jobs"])}

<h2>Each job, run by run</h2>
<p class="sub">Oldest run on the left. A larger dot is a job that did not pass.</p>
<div class="legend">{legend}<span><i style="background:var(--bad);width:9px;height:9px;border-radius:50%"></i>did not pass</span></div>
{lines(rows, s["runs"])}

<h2>Run history</h2>
<table><thead><tr><th>Commit</th><th>Change</th><th>Result</th>
<th style="text-align:right">Wall time</th></tr></thead>
<tbody>{"".join(tr)}</tbody></table>

<footer>
Generated {now:%Y-%m-%d %H:%M} UTC from the last {s["total"]} CI runs of
<a href="https://github.com/{html.escape(repo)}/actions">{html.escape(repo)}</a>.
Wall time is the longest job in a run, not the sum, because the jobs run in parallel.
Medians use successful runs only, so a job that exits in 13 seconds on a bad
destination does not flatter the average.
</footer>

</div></body></html>
"""


def summary_markdown(s: dict, repo: str) -> str:
    """The same numbers as markdown, for $GITHUB_STEP_SUMMARY.

    Shares the CSV parser and the median with the page, so the summary and the
    dashboard can never disagree — which they would within a week if this were
    a second implementation in awk.
    """
    # The Pages URL is not always https://<owner>.github.io/<repo>/ — an
    # account with a custom domain serves it from there instead, and this repo
    # does. So CI passes the real one in from the Pages API, and the guess is
    # only a fallback for running this by hand.
    owner, _, name = repo.partition("/")
    url = os.environ.get("PAGES_URL") or f"https://{owner}.github.io/{name}/"
    out = [
        "## Build health",
        "",
        f"**{s['green']} of {s['total']}** runs green · "
        f"median wall time **{secs(s['median_wall'])}**",
        "",
        "| job | runs | median | worst | not green |",
        "|---|---:|---:|---:|---:|",
    ]
    for j in sorted(
        s["jobs"], key=lambda j: (j["median"] is None, -(j["median"] or 0))
    ):
        out.append(
            f"| {j['job']} | {j['n']} | {secs(j['median'])} | "
            f"{secs(j['worst'])} | {j['bad'] or '—'} |"
        )
    out += ["", f"[Full dashboard]({url})"]
    return "\n".join(out) + "\n"


def main() -> None:
    args = [a for a in sys.argv[1:] if a != "--summary"]
    want_summary = "--summary" in sys.argv[1:]

    src = Path(args[0] if len(args) > 0 else "build-health.csv")
    dst = Path(args[1] if len(args) > 1 else "site/index.html")
    repo = args[2] if len(args) > 2 else "sandeepvijayarao09/TaxiApp"

    rows = load(src)
    s = summarise(rows)
    page = render(rows, s, repo)
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(page, encoding="utf-8")
    print(f"wrote {dst} ({len(page):,} bytes) from {len(rows)} job rows",
          file=sys.stderr)

    if want_summary:
        sys.stdout.write(summary_markdown(s, repo))


if __name__ == "__main__":
    main()
