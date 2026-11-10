# Agent guidelines for Touchpane

Touchpane is built with Ash's iOS harness (private repo `ios-harness`). Repo-wide rules only; topic rules are in
`guidelines/`, procedures in `harness/skills` and the harness's generic skills.

## Rules
- Work on `main`. Commit and push each step as it works, not one commit at the end. Every commit builds and passes.
- No file over 600 lines.
- Tests for new or changed behaviour in `ios/TouchpaneLogic` (`swift test`); keep logic that can be pure there.
- Every phone install bumps the version and adds a release note (`guidelines/release.md`).
- Security rules in `guidelines/security.md` always apply. Never commit, print or paste a secret.
- How agents decide, verify and report: `guidelines/agents.md`. UI to the bar in `guidelines/quality.md`
  (skills `ios-ux-quality`, `ios-screenshots`); `PRODUCT.md` and `DESIGN.md` decide the look. The stages from idea to release: the harness's
  `PLAYBOOK.md`.

## Where things are
- `guidelines/`: agents, security, testing, SwiftUI, release (copied from the harness at creation; see its date below)
- `docs/decisions/README.md`: numbered, dated decisions
- `docs/operations/README.md`: devices, install, data on the phone
- `harness/`: this app's own skills (`harness/skills`, linked with `sh harness/install.sh`)
- `.githooks/pre-commit`: secret scan and logic tests before every commit

Copied from ios-harness on 2026-11-10 (4209a5b).
