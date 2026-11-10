# Releases

## Every install on the phone, no exceptions
1. Bump `MARKETING_VERSION` (semver) and `CURRENT_PROJECT_VERSION` (+1) in `ios/project.yml` (and the Watch target's
   pair when its code changed).
2. Add a release note at index 0 of `ios/<App>/Resources/whats-new.json`.
3. `swift test` in the logic package: `ReleaseNotesTests` fails if the newest note doesn't match the version or a
   field is missing or too long.
4. Build, install, launch (`ios-ship-to-device` skill).
5. Commit the release note on its own, after the feature commits; push.

## Release note format

```json
{
  "version": "0.1.0",
  "date": "2026-11-10",
  "title": "First build on your iPhone",
  "summary": "One sentence, in the user's words, about what they get.",
  "visual": "firstBuild",
  "highlights": [{ "symbol": "sparkles", "text": "Short line, under 48 characters" }],
  "changes": ["Full sentence per change: what you can now do, and where to tap."]
}
```

| Field | Rule |
|---|---|
| `version` | equals `MARKETING_VERSION`; newest first, no duplicates |
| `date` | `yyyy-MM-dd`, install day, London time |
| `title` | 40 characters at most; what the user gets, not "Fixed X" |
| `summary` | 140 characters at most, one sentence |
| `visual` | a `ReleaseVisual` case: the native illustration on the card; a new kind of picture adds a case and its drawing in `ReleaseVisualView` in the same change |
| `highlights` | 1 to 3, SF Symbol plus 48 characters at most |
| `changes` | plain English, British spelling, no internal names, no em dashes |

Apps can add fields; extend `ReleaseNote` in the logic package and its test.

## Handoff
Say what was verified on the phone and what was only verified on the Mac, and what Ash should try.
