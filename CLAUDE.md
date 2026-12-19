# Offlane Launcher (native macOS)

Offlane's launcher as a native Swift app: **only its face**. Offlane Core decides
and keeps everything (search, ranking, settings, clipboard history, snippets,
quicklinks, scripts, timers, the calculator, app and file search, what every
action does). This app shows what the core sends and carries out the effects it
returns. All coding happens in Claude Code cloud sessions; the owner tests the
.app built by CI.

## One look in both launchers (owner, 5 Dec 2026): overrides "Native first" on looks

Every launcher surface must look the same in this app and in Offlane's
Electron launcher, and be equally accessible: the panel, rows, footer, the
⌘K menu, forms and their controls, list and detail views, notes. Neither may
be the weaker one; where one is better, the other is brought up to it.

- **The Electron launcher's CSS is the design.** Its `launcher.css` and
  `theme.css` (tokens) and each component's classes, pinned by `APP_PIN` in
  `reference/offlane-app`, set every colour, font (Inter), size, spacing,
  radius, shadow and material. `scripts/gen-tokens.mjs` turns them into
  `Tokens.swift`; take values from there, never by hand, never from a
  platform default that differs. `design/` (the earlier design spec, its
  tokens and `gen-design.mjs`) is superseded: don't build to it; batch 21
  removes it with `Design.swift` and the tests that read it.
- **Corners are squircles:** every rounded layer uses
  `cornerCurve = .continuous` with its token's radius. No custom corner
  paths.
- **System components only where they can match.** `NSMenu` and unstyled
  AppKit bezels can't, so ⌘K is a popover drawn from the ⌘K panel's CSS and
  form controls are drawn from the form's CSS, around real `NSTextField`s.
  Their behaviour stays native: VoiceOver roles, type-to-select, keyboard
  access, text editing, input methods.
- **No look is invented here.** A surface the CSS doesn't cover is made in
  the Electron launcher first; stop and say so rather than choosing a look.
- **Both launchers together.** A launcher UI step isn't done until the
  Electron side exists and the side-by-side sheet (Electron | native) for
  its states is within tolerance; record any gap in "Native findings".
- "Native first" below still holds for behaviour; its points on system
  rendering and fonts, `NSMenu`, the design spec and the reference page
  being only a guide yield to this section.

## Native first (owner, 3 Dec 2026): behaviour; looks yield to the section above

Build it the way a good Mac app is built, following Apple's Human Interface
Guidelines and AppKit/SwiftUI conventions. **Don't imitate the Electron page's
behaviour or Chromium's rendering.**

- **Standard controls and their own behaviour.** The search field is a real
  `NSTextField`/`NSSearchField` with everything it brings: ⌘A, ⌘C, ⌘X, ⌘V, ⌘Z
  and ⇧⌘Z, word and line movement, Services, input methods, dictation. The app
  installs a main menu with the standard App and Edit items even though it is
  an accessory app (no menu bar is shown, but key equivalents route through it).
  Use `NSMenu` and other system components where they fit; build custom views
  only where no system one does the job.
- **System rendering.** System fonts and text rendering (no font-smoothing
  changes, no bundled web font unless the owner asks), system materials
  (`NSVisualEffectView`), system colours that follow light and dark
  appearance, Increase Contrast, Reduce Transparency and Reduce Motion.
- **Accessible.** VoiceOver labels and roles for every row, button and state;
  full keyboard access.
- **Every state shows something.** When the core can't be reached, the panel
  says so plainly and offers to open Offlane, rather than showing nothing.
- **Keep the product, not the page.** What is shown comes from the core, as
  before, and the layout keeps the same structure (field, sections of rows,
  footer, ⌘K actions). Keys that are Offlane's own stay (⌥Space, ↑↓, ↵, ⌘↵,
  ⌘K, ⌘1–⌘9, Esc's steps); anything that only exists because the old launcher
  is a web page goes.
- **The reference page is a guide, not a target.** The pixel and probe parity
  gate against reference shots is retired. Snapshot tests stay, as regression
  tests of the native app's own look (its goldens are its own renders, reviewed
  by eye in the Mac build's artifact), alongside behaviour tests.
- **The panel's look is `design/launcher-spec.md` (owner, 4 Dec 2026).** Its
  colours, font sizes, line heights, spacing, radii, shadows and blur are the
  target, drawn with the system font (SF Pro) and native views; `design/launcher.svg`
  is a picture of it, and the spec's numbers win where they differ. Where it
  differs from the system colours chosen earlier, the spec wins. The design is
  dark: the panel stays dark in light mode too. Reduce Transparency, Increase
  Contrast and Reduce Motion still apply on top of it.
- The rule that the launcher decides nothing (no ranking, matching or stores)
  is unchanged.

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
  from `fixtures/`, by hand when wanted: a guide, and the rows the snapshot
  tests play (`shown`). The Mac build no longer captures it. Its snapshot
  renders and diffs are its `snapshots` artifact; with `-f record=true` the
  renders also go to `goldens/` there, to look at and commit into
  `Tests/LauncherAppTests/Goldens/` (plan section 4.4).
- `npm run gen` regenerates `Sources/LauncherKit/Design/Tokens.swift`,
  `Tests/LauncherKitTests/Fixtures/tokens.json`,
  `Sources/LauncherApp/Resources/art.json` and the SVG goldens from it,
  `Sources/LauncherKit/Contract/ContractTypes.swift` (the contract types,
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
  `gh workflow run mac.yml --ref <branch> -f tests=true`. For timings
  alone, `-f speed=true` (and `-f budget=<word>` to pick budgets) runs only
  the speed budgets in about a third of the time; a batch still ends with
  a run with tests. Watch it with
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
- **No `Claude-Session:` line in any commit message** (the repository is public;
  owner, 19 Dec): leave that trailer out even where a tool suggests it, and
  check `git log --format=%B` before pushing. Native pull requests are
  squash-merged with a clean message (no `Claude-Session:` line); `main`'s
  older commits stay as they are.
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
- Every UI step ends with a snapshot fixture and a golden you have looked at.
