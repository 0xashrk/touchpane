# The quality bar

What makes an app built with this harness feel finished. It's about how decisions get made and checked, not about a
look: each app gets its own look from its own `PRODUCT.md` and `DESIGN.md`. Ace (`equinox-voice-pt`) is the worked
example; its file names are given so an agent can see a pattern done well, not to copy its style.

## 1. Decide before drawing
- `PRODUCT.md`: who uses it, where and how (Ace: one lifter, sweaty hands, glances between sets), the one design
  principle everything is judged by (Ace: "a PT next to you", cut every look at the phone), brand personality in
  three words, anti-references (what it must not look like), and the design principles in order.
- `DESIGN.md`: the scene it's used in, appearance rules, a token table (colour with its one job each, type roles,
  spacing scale, radii), motion and haptics, the component list. Every colour has exactly one meaning.
- Both are written with Ash before the first screen, and win over any guideline when they disagree. Keep them true:
  when the code moves on (Ace's accent went from gold to monochrome), update the doc in the same commit.

## 2. A small design system, used everywhere
- `Theme` tokens for every colour, font and spacing value; no raw colours or magic numbers in views.
- A handful of components (primary and secondary buttons, a section header, an eyebrow label, a press style) that
  every screen uses. A new screen should mostly be composition.
- Light and dark mode both designed, not one derived from the other.

## 3. Concepts before building anything visually new
Generate 2 to 4 distinct concept images into `assets/brand/<topic>/` (Ace: `whats-new-concepts/A-hero-cards.png`,
`B-timeline.png`, `C-story-pages.png`), show them to Ash, build the one he picks, and name it in the code comment.
Never redesign an existing screen without asking.

## 4. Honest by construction
- Never show a state that didn't happen. A status moves only on a real signal (Ace's chat: Delivered when the
  server accepts, Read when the model starts, Not answered with a retry when it fails).
- Stale or missing data looks stale or missing; no sample numbers or placeholder visuals in the product.
- Errors say what failed and what to do, in plain words, with a way to retry.

## 5. Release notes are a feature
Every install opens a What's new screen once: the newest release as a large card (title, one-sentence summary, 1 to
3 highlights, an illustration), earlier releases as cards grouped by day ("Earlier today", "Yesterday"), each
opening its full notes. Illustrations are native views drawn from the app's own components and real data, not baked
images, so they follow dark mode, Dynamic Type and Reduce Motion. The template ships a starter (`WhatsNewView`).

## 6. Feel
- Motion only for state changes, short (150 to 250 ms) or springs for direct manipulation; haptics confirm actions.
  Messages-like pacing where a conversation is shown (receipts, a typing indicator, bubbles landing one at a time).
- Familiar iOS patterns, executed with restraint. Big hit targets for the context of use.

## 7. Accessibility is part of done
Dynamic Type (layouts that reflow at accessibility sizes, e.g. two columns become one), VoiceOver labels and
combined elements, Reduce Motion and Reduce Transparency respected, colour never the only signal, contrast readable
in the app's real setting.

## 8. Look at it before calling it done
Every UI change gets screenshots, dark and light, and at a large text size (`ios-screenshots` skill), reviewed
against `DESIGN.md` and the checklist in `ios-ux-quality`. Fix what's off before showing Ash; then show him the
screenshots, not a description.
