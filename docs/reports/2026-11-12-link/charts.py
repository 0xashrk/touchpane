"""Charts and numbers for the 12 Nov link report, from the Mac's [link] log lines.

Export the log first:
  log show --start "2026-11-12 00:30:00" --end "2026-11-12 03:00:00" --style compact \
    --predicate 'subsystem == "dev.ashrk.TouchpaneMac"' | grep "\\[link\\]" > docs/reports/2026-11-12-link/link.log
Then: python charts.py   (needs matplotlib, numpy)
"""
import datetime as dt
import json
import os
import re
import statistics as st

import matplotlib

matplotlib.use("Agg")
import matplotlib.dates as mdates  # noqa: E402
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
IMG = os.path.join(HERE, "img")
os.makedirs(IMG, exist_ok=True)

ACC, GOOD, WARN, BAD, GREY, INK = "#007AFF", "#248A3D", "#C93400", "#D70015", "#8E8E93", "#1C1C1E"
plt.rcParams.update({
    "font.family": "Helvetica Neue", "font.size": 9, "axes.spines.top": False, "axes.spines.right": False,
    "axes.edgecolor": "#C7C7CC", "axes.labelcolor": "#3A3A3C", "xtick.color": "#636366", "ytick.color": "#636366",
    "svg.fonttype": "none",
})


def parse(path):
    rows, events = [], []
    for line in open(path):
        ts = dt.datetime.strptime(line[:23], "%Y-%m-%d %H:%M:%S.%f")
        pid = int(re.search(r"Touchpane\[(\d+):", line).group(1))
        m = re.search(r"rate ([\d.]+)/s delay p50 (\S+) p95 (\S+) ms rtt p95 (\S+) ms offset ±(\S+) ms gaps (\d+) "
                      r"rejected (\d+) received (\d+)( STALE)?", line)
        if not m:
            events.append((ts, pid, line.split("[link] ")[-1].strip()))
            continue
        f = lambda x: None if x == "-" else float(x)  # noqa: E731
        rows.append(dict(t=ts, pid=pid, rate=float(m[1]), p50=f(m[2]), p95=f(m[3]), rtt=f(m[4]), off=f(m[5]),
                         gaps=int(m[6]), rejected=int(m[7]), received=int(m[8]), stale=bool(m[9])))
    return rows, events


def main():
    rows, events = parse(os.path.join(HERE, "link.log"))
    live = [r for r in rows if not r["stale"]]
    rtts = [r["rtt"] for r in live if r["rtt"] is not None]
    offs = [r["off"] for r in live if r["off"] is not None]

    # Timeline
    fig, axs = plt.subplots(3, 1, figsize=(7.2, 4.9), sharex=True)
    t = [r["t"] for r in rows]

    def shade(ax):
        for r in rows:
            if r["stale"]:
                ax.axvspan(r["t"] - dt.timedelta(seconds=1), r["t"] + dt.timedelta(seconds=1), color="#E5E5EA", lw=0, zorder=0)

    pids = sorted({r["pid"] for r in rows}, key=lambda p: min(r["t"] for r in rows if r["pid"] == p))
    ax = axs[0]
    shade(ax)
    for pid in pids:  # one line per Mac app launch: no line joins two launches
        rs = [r for r in rows if r["pid"] == pid]
        ax.plot([r["t"] for r in rs], [r["rate"] for r in rs], color=ACC, lw=1)
    ax.axhline(50, color=GOOD, ls="--", lw=0.8)
    ax.set_ylim(0, 120)
    ax.set_ylabel("readings/s")
    ax.set_title("Readings arriving at the Mac  (grey: none for over 250 ms)", loc="left", fontsize=9.5, fontweight="bold")
    ax = axs[1]
    shade(ax)
    for pid in pids:
        rs = [r for r in live if r["pid"] == pid and r["rtt"]]
        ax.plot([r["t"] for r in rs], [r["rtt"] for r in rs], ".", color=WARN, ms=3)
    ax.set_yscale("log")
    ax.axhline(100, color=GOOD, ls="--", lw=0.8)
    ax.set_ylabel("ms (log)")
    ax.set_title("Round trip, 95th percentile of the last 30 clock checks (about 1 min)", loc="left", fontsize=9.5, fontweight="bold")
    ax = axs[2]
    shade(ax)
    for pid in sorted({r["pid"] for r in rows}):
        rs = [r for r in rows if r["pid"] == pid]
        ax.step([r["t"] for r in rs], [r["gaps"] for r in rs], color=BAD, lw=1.2, where="post")
    ax.set_ylabel("missed")
    ax.set_title("Missed readings, running total (restarts with each Mac app launch)", loc="left", fontsize=9.5, fontweight="bold")
    ax.xaxis.set_major_formatter(mdates.DateFormatter("%H:%M"))
    for ts, _, _ in events:
        for a in axs:
            a.axvline(ts, color=GREY, lw=0.6, ls=":")
    fig.tight_layout()
    fig.savefig(os.path.join(IMG, "timeline.svg"))
    plt.close(fig)

    # Analyzer check on synthetic sessions (labelled as such in the report)
    cases = [("Consistent,\nbig wrist turns", 17.9, 0.5, GOOD), ("Sloppy first round,\nbig wrist turns", 18.2, 10.0, WARN),
             ("Wrist barely\nturns", 0.8, 0.4, BAD)]
    fig, ax = plt.subplots(figsize=(7.2, 2.1))
    x = np.arange(len(cases))
    ax.bar(x - 0.18, [c[1] for c in cases], 0.34, color=ACC, label="between neighbouring spots")
    ax.bar(x + 0.18, [c[2] for c in cases], 0.34, color=GREY, label="two touches of the same spot")
    ax.set_xticks(x)
    ax.set_xticklabels([c[0] for c in cases])
    ax.set_ylabel("wrist turn (°)")
    for i, c in enumerate(cases):
        ax.text(i, max(c[1], c[2]) + 0.8, f"{c[1] / c[2]:.1f}×", ha="center", fontsize=8.5, fontweight="bold", color=c[3])
    ax.legend(frameon=False, fontsize=8)
    ax.set_ylim(0, 22)
    fig.tight_layout()
    fig.savefig(os.path.join(IMG, "analyzer.svg"))
    plt.close(fig)

    runs = []
    for pid in sorted({r["pid"] for r in rows}, key=lambda p: min(r["t"] for r in rows if r["pid"] == p)):
        rs = [r for r in rows if r["pid"] == pid]
        lv = [r for r in rs if not r["stale"]]
        runs.append(dict(start=rs[0]["t"].strftime("%H:%M"), end=rs[-1]["t"].strftime("%H:%M"), streaming_s=len(lv) * 2,
                         missed=max(r["gaps"] for r in rs), received=max(r["received"] for r in rs),
                         rtt=round(st.median([r["rtt"] for r in lv if r["rtt"]])) if lv else None,
                         offset=round(st.median([r["off"] for r in lv if r["off"]])) if lv else None,
                         rejected=max(r["rejected"] for r in rs)))
    # Each logged round trip is a rolling 95th percentile over the last 30 clock checks (about a minute), so
    # neighbouring values overlap: report the range and the typical level, not a distribution.
    stats = dict(windows=len(rows), live=len(live), rtt_median=round(np.median(rtts)), rtt_min=round(min(rtts)),
                 rtt_max=round(max(rtts)), rtt_under_100_count=sum(1 for v in rtts if v <= 100),
                 off_median=round(np.median(offs)), rate_median=round(st.median([r["rate"] for r in live]), 1), runs=runs,
                 first=rows[0]["t"].strftime("%H:%M"), last=rows[-1]["t"].strftime("%H:%M"))
    json.dump(stats, open(os.path.join(HERE, "stats.json"), "w"), indent=1)
    print(json.dumps(stats, indent=1))


if __name__ == "__main__":
    main()
