#!/usr/bin/env bash
# Builds "Offlane Launcher.app" on a Mac from the Swift package: the release
# binary, Info.plist (a menu bar app, LSUIElement), the resources, and an
# ad-hoc signature with the hardened runtime. Offlane's packaging signs the
# copy it embeds; this one is for testing.
#   scripts/make-app.sh                 release build into build/
#   scripts/make-app.sh --debug         debug build
# Prints the .app's path on its last line.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
config=release
[ "${1:-}" = --debug ] && config=debug

name="Offlane Launcher"
bundle_id="app.offlane.launcher"
version="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$root/Sources/LauncherKit/LauncherKit.swift")"
build_number="$(git -C "$root" rev-list --count HEAD 2>/dev/null || echo 1)"

cd "$root"
swift build -c "$config" --product OfflaneLauncher >&2
bin="$(swift build -c "$config" --show-bin-path)/OfflaneLauncher"

app="$root/build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
cp "$root/reference/offlane-app/assets/brand/trayTemplate.png" \
   "$root/reference/offlane-app/assets/brand/trayTemplate@2x.png" \
   "$app/Contents/Resources/"
[ -d "$root/Sources/LauncherApp/Resources" ] && cp -R "$root/Sources/LauncherApp/Resources/." "$app/Contents/Resources/"
chmod -R u+w "$app"
# Fixture mode's states (--fixture <state>): what each launcher shot shows.
if command -v node >/dev/null && ls "$root"/reference/shots/*.json >/dev/null 2>&1; then
  mkdir -p "$app/Contents/Resources/Fixtures"
  node -e '
    const fs = require("fs"), path = require("path");
    const [from, to] = process.argv.slice(1);
    for (const file of fs.readdirSync(from).filter((f) => /^\d\d-.*\.json$/.test(f))) {
      const shot = JSON.parse(fs.readFileSync(path.join(from, file), "utf8"));
      if (!shot.shown) continue;
      const { name, title, page, viewport, scale } = shot;
      const kept = { name, title, page, viewport, scale, probes: { named: {}, elements: [] }, shown: shot.shown };
      fs.writeFileSync(path.join(to, file), JSON.stringify(kept));
    }' "$root/reference/shots" "$app/Contents/Resources/Fixtures"
fi

cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>$name</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build_number</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist" >&2

codesign --force --options runtime --timestamp=none \
  --entitlements "$root/scripts/launcher.entitlements" \
  --sign - "$app" >&2
codesign --verify --strict --verbose=2 "$app" >&2
echo "$app"
