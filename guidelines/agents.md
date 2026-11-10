# How agents work on Ash's apps

## Every task
- Read the repo's `AGENTS.md`, `harness/README.md`, and the guideline for the topic before editing.
- Work on `main`. Commit and push each step as it works (a module with its tests, a fix, a doc), not one commit at the
  end. Every commit builds and its tests pass.
- No file over 600 lines; split by feature before it gets there.
- Logic that can be pure goes in the logic package with tests (`guidelines/testing.md`).
- Every install on the phone: version bump and a release note (`guidelines/release.md`).
- Security rules in `guidelines/security.md` always apply.

## Deciding
- Default to acting on what the repo, docs and code already say. Ask Ash only when the answer changes what gets
  built (a product choice, a cost, a risk), with options and a recommendation.
- Record decisions in `docs/decisions/README.md` with the date, including ones that replace an earlier one.

## Verifying and reporting
- Prove changes: a test for logic, the phone for anything device-specific (console log, screenshot, Ash trying it).
- Report what was verified and what wasn't, plainly. Never claim something works on the phone without having seen it.
- A failing check is information: find the cause; don't skip the check, weaken the test or special-case the input.
- Bugs Ash reports are true; reproduce them before fixing and keep the test that would have caught them.

## Writing (code comments, docs, release notes, app copy)
- British English, plain words, short sentences, active voice. No em dashes.
- Comments say why, not what. Docs say what to do, with the command.

## Keeping the harness current
- When the code changes a procedure, update the skill in the same commit.
- A lesson for any iOS app goes to `ios-harness`; an app-specific one to the app's `harness/skills`.
