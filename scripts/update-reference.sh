#!/usr/bin/env bash
# Refreshes reference/offlane-app: a read-only copy of the Electron launcher's
# files from offlane-app at the commit in APP_PIN. The generators and the
# parity harness read only this copy. Change APP_PIN, run this, then run
# the generators again (npm run gen:tokens, npm run gen:art).
#   scripts/update-reference.sh            copy at APP_PIN
#   scripts/update-reference.sh <commit>   write <commit> to APP_PIN first
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
repo="https://github.com/vkhq/offlane-app"
[ $# -ge 1 ] && echo "$1" >"$root/APP_PIN"
pin="$(tr -d '[:space:]' <"$root/APP_PIN")"

# What is copied, as paths inside offlane-app (folders are copied whole).
paths=(
  src/renderer/launcher
  src/shared/launcher
  src/renderer/components/icons.tsx
  src/renderer/components/LauncherSettings.tsx
  src/renderer/components/settingsParts.tsx
  src/renderer/theme.css
  src/renderer/index.css
  src/renderer/declarations.d.ts
  src/preload/launcher.ts
  # The screen side of main: how the panel window is made, placed, shown
  # and hidden, and what it asks of macOS natively.
  src/main/launcher/screen/window.ts
  src/main/launcher/screen/appearance.ts
  src/main/launcher/native_modules/window_appearance.mm
  # The menu bar item (its gauges and the muted microphones' sign) and the
  # overlays' windows, which main draws.
  src/main/launcher/screen/tray.ts
  src/main/launcher/screen/trayMenu.ts
  # The menu's Quit Offlane item's words, which trayMenu.ts imports.
  src/main/quitting.ts
  src/main/launcher/screen/gauges.ts
  src/main/launcher/screen/overlay.ts
  src/main/launcher/screen/overlayWindow.ts
  # The Top-Edge Tray's window, and how main gathers what it shows.
  src/main/launcher/screen/edgeTray.ts
  src/main/launcher/screen/edgeTrayWindow.ts
  src/tests/unit/dragPhase.test.ts
  # The launcher's own look and access tests: what the tokens promise.
  src/tests/unit/launcher/look.test.ts
  src/tests/unit/launcher/access.test.ts
  src/tests/unit/launcher/corner.test.ts
  # What the launcher page and Settings › Launcher import from elsewhere in
  # the app: the parity harness bundles the real page, so it needs them all.
  src/renderer/components/LauncherChoices.tsx
  src/renderer/components/LauncherPins.tsx
  src/renderer/components/LauncherPanel.tsx
  src/renderer/components/LauncherMoveKeys.tsx
  src/renderer/components/LauncherMacSwitches.tsx
  src/renderer/components/LauncherGauges.tsx
  src/renderer/components/LauncherWindows.tsx
  src/renderer/components/LauncherWorkSessions.tsx
  src/renderer/components/LauncherSpeakHistory.tsx
  src/renderer/settings/keys/group.ts
  src/renderer/settings/launcher/group.ts
  src/renderer/settings/folder/group.ts
  src/renderer/settings/schemes
  src/renderer/settingsModal.ts
  src/renderer/usage/track.ts
  src/renderer/coreState.ts
  src/renderer/liveStore.ts
  src/renderer/toolkit/styles.ts
  src/renderer/tools/fromCatalog.ts
  src/renderer/tools/icons.ts
  src/shared/coreState.ts
  src/renderer/components/LauncherAgenda.tsx
  src/renderer/components/LauncherBreaks.tsx
  src/renderer/components/LauncherCaptures.tsx
  src/renderer/components/LauncherFileSearch.tsx
  src/renderer/components/LauncherNotesFolder.tsx
  src/renderer/components/LauncherProjects.tsx
  src/renderer/components/LauncherRecordingSearch.tsx
  src/renderer/components/LauncherSpeakSettings.tsx
  src/renderer/toolkit/Recorder.tsx
  src/renderer/toolkit/engines.ts
  src/renderer/toolkit/playerIcons.tsx
  src/renderer/tools/appTools.ts
  src/shared/acceptFiles.ts
  src/shared/capture/cardScreen.ts
  src/shared/capture/keptList.ts
  src/shared/recordScreen.ts
  src/renderer/engines/downloads.ts
  src/renderer/toolkit/SelectMenu.tsx
  src/renderer/toolkit/leftover.ts
  src/renderer/toolkit/readiness.ts
  src/renderer/toolkit/ready.ts
  src/renderer/toolkit/wavRecorder.ts
  src/shared/agenda.ts
  src/shared/breakNudges.ts
  src/shared/notesFolder.ts
  src/shared/projects.ts
  src/shared/recordingSearch.ts
  src/renderer/toolkit/Canvas.tsx
  src/renderer/toolkit/jobs.ts
  src/renderer/tools/index.ts
  src/shared/recordings.ts
  src/renderer/tabState.tsx
  src/renderer/toolkit/canvasReveal.ts
  package.json
  assets/brand/trayTemplate.png
  assets/brand/trayTemplate@2x.png
  LICENSE
)

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q
git -C "$tmp" remote add origin "$repo"
git -C "$tmp" fetch -q --depth 1 origin "$pin"
git -C "$tmp" -c advice.detachedHead=false checkout -q FETCH_HEAD -- "${paths[@]}"

dest="$root/reference/offlane-app"
[ -d "$dest" ] && chmod -R u+w "$dest"
rm -rf "$dest"
mkdir -p "$dest"
for p in "${paths[@]}"; do
  mkdir -p "$dest/$(dirname "$p")"
  cp -R "$tmp/$p" "$dest/$p"
done
# The offlane-core package the launcher's files import (`offlane-core/...`),
# at the version offlane-app's package.json pins, checked against its SHA-256.
core_url="$(node -p "require('$dest/package.json').dependencies['offlane-core']")"
curl -fsSL -o "$tmp/core.tgz" "$core_url"
want="$(curl -fsSL "$core_url.sha256" | cut -d' ' -f1)"
got="$( (sha256sum "$tmp/core.tgz" 2>/dev/null || shasum -a 256 "$tmp/core.tgz") | cut -d' ' -f1)"
if [ "$want" != "$got" ]; then
  echo "$core_url: SHA-256 $got, expected $want" >&2
  exit 1
fi
mkdir -p "$tmp/core"
tar -xzf "$tmp/core.tgz" -C "$tmp/core"
node "$root/scripts/copy-app-core.mjs" "$tmp/core/package" "$dest"

cat >"$dest/PIN.md" <<NOTE
Read-only copy of files from $repo at \`$pin\`,
made by \`scripts/update-reference.sh\`. Do not edit: change \`APP_PIN\` and run
the script again. The files keep offlane-app's licence (LICENSE here).
\`offlane-core/\` holds the files of the offlane-core package it imports, from
\`$core_url\` (SHA-256 \`$got\`).
NOTE
chmod -R a-w "$dest"
echo "reference/offlane-app now at $pin ($(find "$dest" -type f | wc -l) files)"
