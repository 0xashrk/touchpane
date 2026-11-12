#!/usr/bin/env python3
"""Explain a Touchpane calibration session: how far the wrist actually turned between targets versus how much two
touches of the same target differed, and whether the stream had holes during the touches.

Usage: python3 scripts/analyze-calibration.py [session.json]   (default: newest in ~/Library/Application Support/Touchpane/Sessions)
"""
import glob
import json
import math
import os
import sys


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return [aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz]


def conj(q):
    return [-q[0], -q[1], -q[2], q[3]]


def angle_deg(a, b):
    """Rotation between two orientations, degrees."""
    r = qmul(conj(a), b)
    w = min(1.0, abs(r[3]))
    return math.degrees(2 * math.acos(w))


def mean_q(qs):
    """Average of nearby orientations: each flipped to the first one's hemisphere (q and -q are the same turn),
    summed, normalised."""
    first = qs[0]
    acc = [0.0, 0.0, 0.0, 0.0]
    for q in qs:
        sign = 1.0 if sum(a * b for a, b in zip(q, first)) >= 0 else -1.0
        acc = [a + sign * b for a, b in zip(acc, q)]
    n = math.sqrt(sum(a * a for a in acc)) or 1.0
    return [a / n for a in acc]


def main():
    folder = os.path.expanduser("~/Library/Application Support/Touchpane/Sessions")
    path = sys.argv[1] if len(sys.argv) > 1 else max(glob.glob(os.path.join(folder, "*.json")), key=os.path.getmtime)
    s = json.load(open(path))
    print(f"session {s['id']}  notes: {s.get('notes', '')}")
    d = s["display"]
    print(f"display {d['width']:.0f} x {d['height']:.0f} pt; clock offset ±{(s.get('offsetUncertainty') or 0) * 1000:.0f} ms; "
          f"heading reference: {s.get('frame') or 'arbitrary (before 0.2.8)'}")

    pts = s["points"]
    acc = [p for p in pts if p["accepted"]]
    rej = [p for p in pts if not p["accepted"]]
    print(f"touches: {len(acc)} accepted, {len(rej)} asked again")
    for p in rej:
        print(f"   retry at ({p['target']['u']:.1f},{p['target']['v']:.1f}) pass {p['pass']}: {p['reason']}")

    by_target = {}
    for p in acc:
        key = (round(p["target"]["u"], 2), round(p["target"]["v"], 2))
        by_target.setdefault(key, []).append(p["orientation"])

    # Same-target repeatability vs. spacing between neighbouring targets, in degrees of wrist rotation.
    repeat = {k: angle_deg(v[0], v[1]) for k, v in by_target.items() if len(v) >= 2}
    means = {k: mean_q(v) for k, v in by_target.items()}
    keys = sorted(means)
    spacing = []
    for a in keys:
        for b in keys:
            if a < b and (abs(a[0] - b[0]) < 1e-6 or abs(a[1] - b[1]) < 1e-6):
                da = abs(a[0] - b[0]) + abs(a[1] - b[1])
                if abs(da - 0.4) < 1e-6:  # neighbours on the 3x3 grid
                    spacing.append(angle_deg(means[a], means[b]))
    print("\nwrist rotation, degrees:")
    print(f"   two touches of the same target differ by: median {sorted(repeat.values())[len(repeat) // 2]:.1f}, "
          f"max {max(repeat.values()):.1f}" if repeat else "   (no target touched twice)")
    if spacing:
        spacing.sort()
        print(f"   neighbouring targets differ by:          median {spacing[len(spacing) // 2]:.1f}, min {spacing[0]:.1f}")
        if repeat:
            ratio = spacing[len(spacing) // 2] / max(sorted(repeat.values())[len(repeat) // 2], 0.1)
            print(f"   => spots are {ratio:.1f}x further apart than the repeat noise "
                  f"({'enough' if ratio >= 4 else 'too close to tell apart reliably'})")
            noise = sorted(repeat.values())[len(repeat) // 2]
            if ratio < 4:
                if noise > 3:
                    print("   cause: two touches of the same spot point the wrist differently (posture or hand moved)")
                elif spacing[len(spacing) // 2] < 3:
                    print("   cause: the wrist barely turns between spots (reaching by moving the hand, not tilting)")
                else:
                    print("   cause: both: modest turns and inconsistent repeats")
    for k in keys:
        r = repeat.get(k)
        print(f"   target ({k[0]:.1f},{k[1]:.1f}): repeat {r:.1f}°" if r is not None else f"   target {k}: one touch")

    # Holes in the stream around each touch.
    samples = s["samples"]
    off = s.get("offset")
    if off is not None and samples:
        times = sorted(x["watchUptime"] + off for x in samples)
        import bisect
        short = 0
        for p in pts:
            t = p["macTime"]
            n = bisect.bisect_left(times, t + 0.25) - bisect.bisect_left(times, t - 0.25)
            if n < 18:
                short += 1
        print(f"\nstream: {len(samples)} samples; {short} of {len(pts)} touch windows had fewer than 18 readings")


if __name__ == "__main__":
    main()
