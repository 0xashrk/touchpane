# Decisions

Numbered and dated. A decision that replaces an earlier one says so and the earlier row is marked replaced.
Source spec: `docs/spec/Apple_Watch_Mac_Control_Spec.pdf` (Draft v0.1, 10 Nov 2026).

| # | Date | Decision | Why |
|---|---|---|---|
| D1 | 2026-11-10 | Built with Ash's iOS harness: XcodeGen, logic in `ios/TouchpaneLogic`, a release note every install. | Same tested setup as Ace. |
| D2 | 2026-11-10 | Name: Touchpane. | Ash: it makes any MacBook screen a touch screen; the Watch is the sensor. |
| D3 | 2026-11-10 | Display: the MacBook's built-in screen (Mac16,5, 3456 x 2234 Retina, macOS 27.0.1). | Ash. Touching can nudge the lid: each confirmed touch must hold still or is rejected. |
| D4 | 2026-11-10 | Transport: Watch to Mac directly first (URLSession over Wi-Fi); relay through the iPhone only if the direct path misses the latency target or is unreliable. | Ash: the iPhone is usually nearby. Spec section 4. |
| D5 | 2026-11-10 | First milestone = spec step 1 "record and replay": Watch logger, Mac targets, stage 1 touch calibration, stage 2 traces, a first fitted check, saved sessions with export and delete. No control of the Mac. | Ash. Prove the data and timing are usable first. |
| D6 | 2026-11-10 | Three apps in one project: macOS (Touchpane), watchOS (motion logger), iOS (small companion that carries the Watch app and can become the relay). | Installing a Watch app through its iPhone app is the path proven with Ace; direct Watch installs over Bluetooth fail. |
| D7 | 2026-11-10 | Watch on the left wrist: the left fingertip touches targets, the right hand presses Space. | Ash wears it on the left (Ace). |
| D8 | 2026-11-10 | The Mac only accepts a Watch paired with a one-time code it shows, only on the local network, and every request is signed with the pairing key. The Mac never posts input in milestone 1. Before live control (step 3): add TLS with a pinned certificate, an armed-only control endpoint and replay protection. | Spec section 4: never an unauthenticated control endpoint. A 6-digit code alone is fine for motion data on a home network, not for control. |
| D9 | 2026-11-10 | The Watch runs while the app is in front with the wrist raised; no fake workout or audio session to keep it alive. | Spec section 7. |
