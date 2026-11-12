# Design

macOS app plus a minimal Watch app. Tokens match `DesignSystem.swift` (shared with the companion iPhone app).

## Scene
A desk, indoors, ordinary lighting. During calibration the Mac shows one target on a plain full-screen background.

## Appearance
Follows the system appearance. Neutral greys; one accent (system blue) only for the current target and the primary
action; green only for an accepted capture or a good connection, orange for a slow connection, red only for a rejected
capture or a failed connection. Every state also has
words, never colour alone.

| Token | Dark | Light | Job |
|---|---|---|---|
| `bg` | #000000 | #FFFFFF | background, calibration canvas |
| `surface` | #1C1C1E | #F2F2F7 | panels |
| `hairline` | #38383A | #D1D1D6 | separators |
| `ink` | #F5F5F7 | #1C1C1E | primary text |
| `ink2` | #AEAEB2 | #636366 | secondary text |
| `ink3` | #8E8E93 | #8E8E93 | tertiary text |
| `accent` | #0A84FF | #007AFF | current target, primary action |
| `onAccent` | #FFFFFF | #FFFFFF | text on accent |
| `good` | #30D158 | #248A3D | accepted capture |
| `bad` | #FF453A | #D70015 | rejected capture, lost connection |
| `warn` | #FF9F0A | #C93400 | working but not well enough: a slow connection |

## Type
Screen title 28 pt semibold; body 15 pt (Mac) / 16 pt (Watch); numbers monospaced digits.

## Calibration target
A 44 pt ring with a 6 pt centre dot in `accent`, on `bg`; the instruction below it in `ink2`. Accepted: ring turns
`good` with "Accepted"; retry: `bad` with the reason.

## Components
`PrimaryButton`, `SecondaryButton`, `Eyebrow`, `PressStyle`, What's new.

## Connection status
Apple's connected-device pattern, the same words on Mac, iPhone and Watch (`LinkStatus`): the device's name, one status
("Connected", "Connected, slow", "Connecting…", "Not connected", "Not paired") with a dot in `good`, `warn`, `ink3` or
`bad`, and the numbers underneath. On the Mac it's a capsule in the window toolbar and a device card at the top of
Overview; on the iPhone, an Apple Watch row and a Mac row; on the Watch, the line above Start control.
