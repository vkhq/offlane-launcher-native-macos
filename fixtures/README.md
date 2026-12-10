# Fixtures

Each `NN-name.json` is one state of the launcher: the data the Electron
launcher's main process would send for it, and the keys that lead there. The
parity harness (`reference/harness`) plays them into the real launcher page to
capture the reference (`reference/shots`); the fake core will serve the same
scenarios to the native launcher, so both sides draw the same items.

A fixture is merged over `common.json` (apps, files, clipboard copies,
quicklinks, hidden items) unless it says `"common": false`.

| Key | What it is |
|---|---|
| `title` | What the state shows |
| `page` | `launcher` (default), `settings` (Settings › Launcher), `sheets` (contact sheets; `sheet` is `tiles` or `icons`) or `overlay` (an overlay's window, at the viewport's size) |
| `overlay` | The overlay main tells an `overlay` page, as the core asks for it |
| `viewport` | Over 750 × 475 |
| `state` | Over the page's `launcher.state()` defaults: aliases, pins, hints, quicklinks, frecency… |
| `apps` | The apps main knows; what is typed is matched against them with the reference's own rule |
| `suggested` | With nothing typed: apps main suggests, `{ id, score }` |
| `files`, `filesNote` | What the file search finds (by name, two letters or more), or its note when nothing |
| `clips`, `outputs` | Clipboard history (`c `) and recent outputs |
| `icons` | Icons by key as data URLs; others get a lettered tile (the native side draws real ones and masks them) |
| `context` | What main noticed as it showed (`frontApp`, `note`…) |
| `keptOpen` | Kept open (⌘⇧L) |
| `actions` | ⌘K's actions by item id, where main's own list isn't wanted |
| `run` | Answers to `launcher.run` by `"itemId action"` or `"itemId"`; a list is used in turn |
| `pushView` | A view pushed as the panel shows |
| `held` | What main holds as the panel shows (a `HeldState` with its rows, as the core's rules give them) |
| `submit` | What sending a form answers |
| `settings` | Settings › Launcher's state |
| `dimAll` | Every row the list draws dimmed for this reason (state 33) |
| `steps` | `{type}`, `{press}`, `{down}`, `{up}`, `{wait}`, `{click}`, `{scroll: {selector, top}}`, `{scrollTo: heading}`; each may set `settle` (ms) |

Every fixture is seen at 2026-12-03 10:00 UTC. Words that name features the
native launcher leaves out (decision D4: the placeholder, "Hold ⇥", tool rows
in Settings) are changed in the page before the shot; see `applyD4` in
`reference/harness/capture-reference.mjs`. `command:choose-file` is hidden in
`common.json` for the same reason.

State 33 ("Reconnecting") has no counterpart in the Electron launcher: it is
approximated with every row dimmed (`dimAll`, applied to the list the page
draws) and the note in the footer, as the native launcher shows the rows it
has while the core is away.
