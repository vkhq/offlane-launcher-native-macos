# Offlane Launcher (native macOS)

Offlane's launcher as a native macOS app in Swift (AppKit panel, SwiftUI
content). It is only the launcher's face: the panel, hotkeys, pasting into the
front app, Quick Look and the menu bar item. Everything it shows, and what each
action does, comes from Offlane Core over its local socket.

It must look and behave exactly like the Electron launcher in Offlane today.
Parity is measured: the Electron launcher's page renders reference screenshots
from fixtures, and the native views are diffed against them on CI.

Status: foundations (a menu bar app, generated design tokens and art). The
plan is in `docs/plan/launcher-plan.md`.

macOS 14 or later. Built by Claude Code cloud sessions and tested on a
GitHub-hosted Mac.

## Licence

GPL-3.0, the same as Offlane. See `LICENSE`.
