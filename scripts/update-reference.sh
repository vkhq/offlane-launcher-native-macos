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
  src/main/launcher/window.ts
  src/main/launcher/appearance.ts
  src/main/launcher/native_modules/window_appearance.mm
  src/main/launcher/native_modules/launcher_native.mm
  src/tests/unit/dragPhase.test.ts
  # What the launcher page and Settings › Launcher import from elsewhere in
  # the app: the parity harness bundles the real page, so it needs them all.
  src/renderer/components/LauncherChoices.tsx
  src/renderer/components/LauncherPins.tsx
  src/renderer/toolkit/types.ts
  src/renderer/toolkit/styles.ts
  src/shared/fileKinds.ts
  src/shared/helper/reasons.ts
  src/shared/llama.ts
  src/shared/whisper.ts
  src/shared/engines.ts
  src/shared/languages.ts
  src/shared/tools.ts
  src/shared/undecodable.ts
  src/shared/textResult.ts
  src/shared/externalTools.ts
  src/shared/media/engines.ts
  src/tools/manifest.ts
  src/tools/groups.ts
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
cat >"$dest/PIN.md" <<NOTE
Read-only copy of files from $repo at \`$pin\`,
made by \`scripts/update-reference.sh\`. Do not edit: change \`APP_PIN\` and run
the script again. The files keep offlane-app's licence (LICENSE here).
NOTE
chmod -R a-w "$dest"
echo "reference/offlane-app now at $pin ($(find "$dest" -type f | wc -l) files)"
