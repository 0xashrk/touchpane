# Design

The look of Touchpane. Tokens here match `ios/Touchpane/App/DesignSystem.swift`; change both together.

## Scene
Where and in what light the app is used.

## Appearance
Light and dark rules. Every colour has one job.

| Token | Dark | Light | Job |
|---|---|---|---|
| `bg` | #000000 | #FFFFFF | background |
| `surface` | #1C1C1E | #F2F2F7 | grouped sections, cards |
| `hairline` | #38383A | #D1D1D6 | separators |
| `ink` | #F5F5F7 | #1C1C1E | primary text |
| `ink2` | #AEAEB2 | #636366 | secondary text |
| `ink3` | #8E8E93 | #8E8E93 | tertiary text |
| `accent` | #0A84FF | #007AFF | the one thing to do next |
| `onAccent` | #FFFFFF | #FFFFFF | text on accent |

## Type
| Role | Style |
|---|---|
| Screen title | 34 pt semibold |
| Body | 17 pt |
| Eyebrow | 12 pt semibold, uppercase, tracking 1.2, `ink2` |

## Space, shape, motion
Spacing 4 8 12 16 24 32 48, margins 20; radii controls 14, cards 18; state changes 150 to 250 ms; haptics on success.

## Components
`PrimaryButton`, `SecondaryButton`, `Eyebrow`, `PressStyle`, What's new (`Features/WhatsNew`).
