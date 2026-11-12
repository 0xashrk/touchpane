"""Builds report.pdf: HTML with inline SVG charts, printed by headless Chrome.

  python charts.py && python build.py
"""
import json
import os
import re
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
S = json.load(open(os.path.join(HERE, "stats.json")))
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
COMMIT = subprocess.run(["git", "rev-parse", "--short", "HEAD"], capture_output=True, text=True, cwd=HERE).stdout.strip()


def svg(name):
    text = open(os.path.join(HERE, "img", name)).read()
    text = re.sub(r"<\?xml[^>]*\?>", "", text)
    text = re.sub(r"<!DOCTYPE[^>]*>", "", text)
    return text


def runs_table():
    rows = []
    for i, r in enumerate(S["runs"], 1):
        rows.append(f"<tr><td>{i}</td><td>{r['start']}–{r['end']}</td><td>{r['streaming_s'] // 60} min {r['streaming_s'] % 60} s</td>"
                    f"<td>{r['received']:,}</td><td class='{'bad' if r['missed'] else ''}'>{r['missed']}</td>"
                    f"<td>{r['rtt']} ms</td><td>±{r['offset']} ms</td><td>{r['rejected']}</td></tr>")
    return "\n".join(rows)


HTML = f"""<!doctype html><html><head><meta charset="utf-8">
<style>
@import url('https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=JetBrains+Mono:wght@400&display=swap');
@page {{ size: A4; margin: 16mm 15mm 15mm; }}
* {{ -webkit-print-color-adjust: exact; print-color-adjust: exact; box-sizing: border-box; }}
body {{ font-family: Inter, -apple-system, sans-serif; color: #1C1C1E; font-size: 10pt; line-height: 1.45; margin: 0; }}
.kicker {{ font-size: 8pt; letter-spacing: .12em; text-transform: uppercase; color: #007AFF; font-weight: 600; }}
h1 {{ font-size: 25pt; line-height: 1.1; margin: 4px 0 6px; font-weight: 700; letter-spacing: -.02em; }}
.byline {{ color: #636366; font-size: 9pt; margin-bottom: 14px; }}
h2 {{ font-size: 14pt; margin: 22px 0 6px; break-after: avoid; letter-spacing: -.01em; }}
h3 {{ font-size: 10.5pt; margin: 14px 0 4px; break-after: avoid; }}
p {{ margin: 0 0 8px; }}
.callout {{ background: #F2F2F7; border-left: 4px solid #007AFF; border-radius: 10px; padding: 12px 14px; margin: 10px 0 14px; }}
.callout .t {{ display: block; font-weight: 700; margin-bottom: 3px; }}
.cards {{ display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; margin: 10px 0 6px; }}
.card {{ border: 1px solid #E5E5EA; border-radius: 10px; padding: 9px 10px; }}
.card .n {{ font-size: 17pt; font-weight: 700; letter-spacing: -.02em; }}
.card .l {{ font-size: 7.8pt; color: #636366; line-height: 1.3; }}
.good {{ color: #248A3D; }} .warn {{ color: #C93400; }} .bad {{ color: #D70015; }}
table {{ width: 100%; border-collapse: separate; border-spacing: 0; border: 1px solid #E5E5EA; border-radius: 10px; overflow: hidden; font-size: 8.8pt; margin: 6px 0 10px; }}
th {{ background: #F2F2F7; text-align: left; font-weight: 600; padding: 6px 8px; }}
td {{ padding: 5px 8px; border-top: 1px solid #E5E5EA; font-variant-numeric: tabular-nums; }}
tr {{ break-inside: avoid; }}
.fig {{ break-inside: avoid; margin: 6px 0 4px; }} .fig svg {{ width: 100%; height: auto; }}
.cap {{ font-size: 8pt; color: #636366; margin-top: 2px; }}
.pill {{ display: inline-block; font-size: 7.5pt; font-weight: 600; padding: 1px 7px; border-radius: 99px; }}
.pill.done {{ background: #E3F3E7; color: #1E6B32; }} .pill.todo {{ background: #FFEFE3; color: #9A3B00; }} .pill.wait {{ background: #EEF4FF; color: #0B4FB3; }}
ul {{ margin: 4px 0 8px 18px; padding: 0; }} li {{ margin: 2px 0; }}
.small {{ font-size: 8.5pt; color: #636366; }}
section {{ break-inside: auto; }}
.pagebreak {{ break-before: page; }}
code {{ font-family: 'JetBrains Mono', monospace; font-size: 8.3pt; background: #F2F2F7; padding: 0 3px; border-radius: 3px; }}
</style></head><body>

<div class="kicker">Touchpane · field report</div>
<h1>The Watch link, and why calibration failed</h1>
<div class="byline">12 November 2026 · Ash's MacBook Pro, Apple Watch Series 10, iPhone 14 Pro · data from the Mac's link log, {S['first']}–{S['last']} · Touchpane 0.2.6–0.2.7 · code at commit {COMMIT}</div>

<div class="callout"><span class="t">Bottom line</span>
Motion reaches the Mac at the full 50 readings a second, and nothing was rejected. But the link is slow: the rolling 95th-percentile round trip stayed above 100 ms in all but one of {S['live']} logged
snapshots while streaming (median of those snapshots {S['rtt_median']} ms). That isn't the spec's measure (one-way delay under
100 ms), but a round trip this slow is a strong warning that pointing will lag.
One possible cause, <b>not yet checked</b>: the Watch sending through the iPhone over Bluetooth. Calibration
data from last night wasn't saved, so <b>why the calibration failed is still unknown</b>; that's fixed, and the next
attempt will answer it.</div>

<div class="cards">
 <div class="card"><div class="n good">{S['rate_median']:.0f}/s</div><div class="l">readings arriving (Watch records 50/s)</div></div>
 <div class="card"><div class="n warn">{S['rtt_median']} ms</div><div class="l">median of the logged rolling 95th-percentile round trips (target: well under 100)</div></div>
 <div class="card"><div class="n bad">{S['live'] - S['rtt_under_100_count']} of {S['live']}</div><div class="l">streaming snapshots with the rolling 95th percentile above 100 ms</div></div>
 <div class="card"><div class="n warn">±{S['off_median']} ms</div><div class="l">typical clock-sync uncertainty between Watch and Mac</div></div>
</div>

<h2>1. What the link did last night</h2>
<p>The Mac logs the link every two seconds. Five stretches of streaming happened between {S['first']} and {S['last']},
each with its own Mac app launch (the app was rebuilt in between).</p>
<div class="fig">{svg('timeline.svg')}<div class="cap">Dotted lines: the Mac opened pairing or saw a new Watch stream. Grey bands: no motion for over 250 ms (wrist down, app paused, or stream stopped).</div></div>

<table><tr><th>Mac app launch</th><th>Time</th><th>Streaming</th><th>Readings*</th><th>Missed*</th><th>Round trip (typical)</th><th>Clock ±</th><th>Rejected</th></tr>
{runs_table()}
</table>
<p class="small">* Running totals for that Mac app launch, across every stream in it (one launch can hold several Starts on the Watch; from
today they restart with each stream). Missed readings are counted from sequence numbers, so they include readings the Watch dropped
when its queue overflowed. "Streaming" counts two-second log windows with fresh motion.</p>

<h3>The round trip is the problem</h3>
<p>Readings keep up (50 a second, nothing rejected), but the rolling 95th-percentile round trip ranged from {S['rtt_min']} ms
(once, at the start of a stream) to {S['rtt_max'] / 1000:.1f} s, with a median of {S['rtt_median']} ms across the logged snapshots. (The Mac logs it every two seconds over
the last 30 clock checks, so neighbouring values overlap; the range and typical level are what it supports.) That's far slower than Wi-Fi between two devices in one room usually is. One explanation, <b>not yet checked</b>, is the
Watch handing its traffic to the iPhone over Bluetooth, which watchOS can do when the iPhone is nearby; the test in section 4
will tell.
The slow, uneven trip also makes the clock sync uncertain (±{S['off_median']} ms), which is why the measured
"delay" sometimes comes out negative.</p>
<p><b>What this means:</b> fine for calibration (each touch waits for its readings to arrive). For pointing, the spec asks for a
one-way delay well under 100 ms. The one-way delay can't be read reliably while the clock sync is this uncertain, so the
round trip is the warning sign here, not a measurement of that target.</p>

<h2>2. Why calibration failed: not known yet</h2>
<p>The attempt in your photo ended at the fit check with every spot marked as disagreeing between your two touches.
Its numbers are too blurred in the photo to read reliably, and nothing else from it, or from the other attempts, was
kept: a session was written only when a whole calibration finished. So there's no record of how your wrist was angled
at each spot.</p>
<p>Two explanations fit what you saw, and they need opposite fixes:</p>
<ul>
<li><b>The wrist barely turns between spots.</b> The fit reads only how the Watch is rotated. Reaching spots by sliding
your hand across the screen moves the Watch but hardly rotates it, so different spots look the same.
Fix: aim by tilting the wrist, or add hand movement to the fit.</li>
<li><b>The two touches of a spot point the wrist differently.</b> Posture, elbow or the lid shifted between rounds.
Fix: a steadier posture, or a fit that allows for it.</li>
</ul>
<p>The slow link isn't a likely cause: a touch is judged only on a still half-second with at least 18 readings, and
a touch with fewer is asked again, not accepted.</p>

<div style="break-inside: avoid"><h3>How the next attempt will be read</h3>
<p>Each attempt is now saved when it reaches the fit check, failed ones included, and each redo is its own file with only
its own readings. A new script, <code>scripts/analyze-calibration.py</code>, compares how far the wrist turns between
neighbouring spots with how much two touches of one spot differ, and names the cause. Checked on three made-up
sessions <i>(not your data)</i>:</p>
<div class="fig">{svg('analyzer.svg')}<div class="cap">Made-up sessions to check the script. Spots need to be several times further apart than the touch-to-touch difference (the script's bar: 4×).</div></div></div>

<h2>3. Where Touchpane stands</h2>
<table><tr><th>Part</th><th>State</th><th>Notes</th></tr>
<tr><td>Pairing by QR code through the iPhone</td><td><span class="pill done">Works</span></td><td>Paired last night; encrypted link pinned to the Mac's certificate</td></tr>
<tr><td>Streaming motion, screen on</td><td><span class="pill done">Works</span></td><td>50/s in the log above</td></tr>
<tr><td>Streaming with the Watch screen off</td><td><span class="pill wait">Built, not checked on the Watch</span></td><td>Up to 1 h per Start, from 0.2.6</td></tr>
<tr><td>Connection status on Mac, iPhone and Watch</td><td><span class="pill wait">Built, not checked on the devices</span></td><td>Same words on all three</td></tr>
<tr><td>Calibration (touches, fit check, markers)</td><td><span class="pill todo">Fails at the check</span></td><td>Cause to be found from the next saved attempt</td></tr>
<tr><td>Accuracy test (20 new spots)</td><td><span class="pill wait">Waiting</span></td><td>Needs a calibration that passes</td></tr>
<tr><td>Pointer, click, scroll, zoom</td><td><span class="pill wait">Waiting</span></td><td>Built and tested in code; needs a calibration and a faster link</td></tr>
</table>

<h2>4. Next</h2>
<ul>
<li><b>One calibration up to the fit check</b>, touching the way you naturally would. Then run the analysis and know the cause.</li>
<li><b>Find the link's route.</b> Turn off Bluetooth on the iPhone for a minute while streaming, and compare the round trip.
If it drops to tens of milliseconds, the Watch was going through the phone.</li>
<li><b>If it stays slow:</b> keep one connection open (WebSocket) instead of a new request per batch, or relay through the iPhone
on purpose over Wi-Fi (decision D4).</li>
</ul>
<p class="small">Rebuild (from the repo root): <code>python3 -m venv .venv-report && .venv-report/bin/pip install -r docs/reports/2026-11-12-link/requirements.txt
&& .venv-report/bin/python docs/reports/2026-11-12-link/charts.py && .venv-report/bin/python docs/reports/2026-11-12-link/build.py</code>
(needs Google Chrome). Source log: <code>link.log</code> next to this report.</p>
</body></html>"""


def main():
    html = os.path.join(HERE, "report.html")
    open(html, "w").write(HTML)
    out = os.path.join(HERE, "Touchpane-link-report-2026-11-12.pdf")
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--no-pdf-header-footer", "--virtual-time-budget=15000",
                    "--run-all-compositor-stages-before-draw", f"--print-to-pdf={out}", f"file://{html}"],
                   check=True, capture_output=True)
    print(out)


if __name__ == "__main__":
    main()
