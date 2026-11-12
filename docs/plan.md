# Plan: milestone 1, record and replay

Spec: `docs/spec/Apple_Watch_Mac_Control_Spec.pdf`. Decisions: `docs/decisions/README.md`.

## 0. Spike: is the direct Watch to Mac path good enough? (first, before any calibration UI)
Watch streams 50 Hz device motion in small timestamped batches over URLSession to a listener on the Mac. Measure:
actual sample rate, batch delivery rate, round-trip time and clock offset, drops, behaviour when the wrist drops.
**Pass:** 95th-percentile one-way delay well under 100 ms and no sustained gaps while the app is in front.
**Fail:** try the iPhone relay (D4) before building further.

## Slices
1. **Shared logic (`TouchpaneLogic`, tested):** motion sample and batch format; clock-offset estimator; pairing and
   request signing; normalised screen coordinates (u, v) to display points.
2. **Transport:** Mac listener (pair, time sync, batches), Watch sender with a small queue, pairing screens.
3. **Watch logger:** Start/Pause, connection status, actual sample rate, queue size.
4. **Stage 1, touch calibration (Mac):** nine targets inside the bezel, one at a time, two passes in different
   orders; Space confirms; 0.5 s of low-motion data around the confirmation; reject movement and ask again; every
   visit stored separately.
5. **Stage 2, trace calibration (Mac):** a marker moving along straight sweeps (horizontal, vertical, diagonal, both
   ways), starting and ending on confirmed still targets; Ash can reject a trace; marker positions and samples
   timestamped and paired with the clock offset.
6. **First fit and check:** a small regularised mapping from orientation (relative to the neutral pose) to (u, v)
   from the confirmed points; report error per target on held-out visits (leave one pass out); flag targets whose
   two visits disagree.
7. **Sessions:** saved per session on the Mac (motion, labels, display, profile, model version); export and delete.

## After milestone 1 (built 12 Nov 2026, version 0.2.0)
Spec steps 2 to 4 on Ash's request: a Test stage (20 unseen targets, three visits each, pointer hidden), a
trace-assisted fit kept only when held-out touches improve, live control (pointer, double-thrust click once taught,
scroll, zoom) behind D10's HTTPS, pinning and arming, and QR pairing through the iPhone (D11).

## Still to measure on the real devices
- Step 0: the Watch to Mac delay and gaps on Wi-Fi (Diagnostics screen; pass is 95th percentile well under 100 ms).
- The held-out Test result across postures and sessions (spec section 6 table).
- Click detection: at least 95 of 100 deliberate double thrusts, at most one false click in ten minutes.
