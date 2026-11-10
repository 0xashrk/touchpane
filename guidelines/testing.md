# Testing

## Where tests live
- **Logic package (`ios/<App>Logic`), Swift Testing, `swift test` on the Mac.** Everything that can run without
  UIKit: rules, parsing, storage, networking with an injected transport, auth state machines, file handling. This is
  where nearly all tests go; it runs in seconds and needs no simulator.
- **The device.** Background behaviour, permissions, HealthKit, sign-in pages, audio, Watch transfer. Prove these
  with the console log and screenshots (`ios-device-debug` skill), and say in the report that it was the device.
- **UI tests** (XCUITest) only for flows worth guarding end to end, keyed by `accessibilityIdentifier`.

## What a test must do
- Catch a bug the user could notice: behaviour, boundaries, state transitions, error paths, precedence.
- Inject what's outside the code's control (network as a function returning data and status, the clock, file
  locations) so every path, including failures, is testable.
- For a reported bug: write the test first, watch it fail, fix, watch it pass.
- When unsure a test catches the bug, break the code on purpose and check the test fails.

## What not to test
- Wiring, forwarding, copies of constants, mocks echoing what they were given, or "doesn't throw".
- Tests that pin wording or incidental implementation; delete them when found.

## Live checks against real services
Throwaway tests gated behind an environment variable (so the normal suite skips them), reading keys in-process
without printing them. Delete them after; record results in the app's docs or skill.
