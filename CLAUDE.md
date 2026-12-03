# Offlane Launcher (native macOS)

Offlane's launcher as a native Swift app: **only its face**. Offlane Core decides
and keeps everything (search, ranking, settings, clipboard history, snippets,
quicklinks, scripts, timers, the calculator, app and file search, what every
action does). This app shows what the core sends and carries out the effects it
returns. All coding happens in Claude Code cloud sessions; the owner tests the
.app built by CI.

## Read first

- `docs/plan/launcher-plan.md`: the plan (phases N0–N10, batches in section 8,
  the visual spec in Appendix A, the keyboard map in Appendix B).
- `docs/plan/step-prompt.md`: what a batch session does.

## Before building anything

The SessionStart hook starts `scripts/bootstrap.sh` in the background (once it
exists). Wait until `.bootstrap/done` exists, checking every few minutes with a
single `ls`; don't poll in a tight loop. If `.bootstrap/failed` appears, read the
end of `.bootstrap/log.txt`, fix what you can and rerun `bash scripts/bootstrap.sh`.
If a download is blocked by the network, say exactly which host, so the owner
can allow it in the cloud environment.

## Generated files

- `reference/offlane-app` is the Electron launcher at `APP_PIN`
  (`scripts/update-reference.sh [commit]`).
- `reference/offlane-core` is the core's wire at `CORE_PIN`
  (`scripts/update-core-reference.sh [commit]`).
- `reference/shots` is drawn by `node reference/harness/capture-reference.mjs`
  from `fixtures/`. The Mac build captures its own before the tests; parity
  results (actual, reference, diff, `parity.md`) are its `parity` artifact.
- `npm run gen` regenerates `Sources/LauncherKit/Design/Tokens.swift`,
  `Tests/LauncherKitTests/Fixtures/tokens.json`,
  `Sources/LauncherApp/Resources/art.json`, the SVG goldens and
  `Sources/LauncherApp/Resources/Fonts` (the reference's own Inter files) from
  it, `Sources/LauncherKit/Contract/ContractTypes.swift` (the contract types,
  from the preload and `shared/launcher` until the core publishes its own) and
  `Tests/LauncherKitTests/Fixtures/golden/wire.json` (from the core's
  encoder and reader) and `golden/keys.json` (key sequences through the
  reference's own key rules). The Mac build fails if they are out of date. Never
  edit them by hand.

## What you can check here, and what only the Mac can

- **Here (Linux):** `LauncherKit` builds and tests (wire codec, contract types,
  presentation state, SVG parsing, goldens), the reference harness and
  generators. `LauncherApp` is behind `#if canImport(AppKit)` and builds only
  on the Mac.
- **On the Mac, through CI:** push, then
  `gh workflow run mac.yml --ref <branch> -f tests=true`. Watch it with
  `gh run list --workflow mac.yml --branch <branch> --limit 1` and
  `gh run view <id> --log-failed`.
- **Only the owner:** anything needing a person at the Mac (the hotkey over
  other apps, Accessibility, pasting into other apps, login). Add each to
  "Owner checks" in the plan. Don't stop to ask.

## Rules

- **No logic that belongs to the core.** No ranking, storing, matching or
  deciding what an action does. If a step seems to need it, stop and write it
  down in the plan as a request for the core.
- Work on the branch the session gives you; commit after each step with a plain
  message saying what now works. Never push to `main` unless told to.
- Keep code, comments, identifiers, commit messages and branch names free of
  competing products' names and of plan step numbers. Plan files may use them.
- `reference/offlane-app` and `reference/offlane-core` are read-only; change
  them only with `scripts/update-reference.sh` and
  `scripts/update-core-reference.sh`. `reference/harness` (the capture harness) and
  `reference/shots` (its output) are ours.
- No third-party Swift packages.
- macOS only (14 or later). Nothing for Linux, Windows or iOS beyond what
  `LauncherKit` needs to be testable here.
- No literal colours or sizes in views: use the generated tokens.
- Every UI step ends with a snapshot fixture.
