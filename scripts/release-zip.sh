#!/usr/bin/env bash
# The release artifact from a built "Offlane Launcher.app" (scripts/make-app.sh):
# checks the app (its name, identifier, version and signature), zips it as
# dist/Offlane-Launcher-<version>.zip with its SHA-256 beside it
# (<zip>.sha256, as `shasum -a 256 -c` reads it), and checks that the zip
# opens to an app that still verifies. Run by the release workflow on a tag,
# and by every Mac build so it is known to work before a tag needs it.
#   scripts/release-zip.sh "<path to Offlane Launcher.app>"
# Prints the zip's path on its last line.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app="${1:?give the path of Offlane Launcher.app}"
version="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$root/Sources/LauncherKit/LauncherKit.swift")"
plist="$app/Contents/Info.plist"

test "$(basename "$app")" = "Offlane Launcher.app"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")" = app.offlane.launcher
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" = "$version"
codesign --verify --strict "$app"
codesign -dv "$app" 2>&1 | grep -E "^(Identifier|Signature|TeamIdentifier|Runtime)" >&2 || true

dist="$root/dist"
name="Offlane-Launcher-$version.zip"
rm -rf "$dist"
mkdir -p "$dist"
ditto -c -k --keepParent "$app" "$dist/$name"
(cd "$dist" && shasum -a 256 "$name" >"$name.sha256" && shasum -a 256 -c "$name.sha256" >&2)
cat "$dist/$name.sha256" >&2

check="$(mktemp -d)"
trap 'rm -rf "$check"' EXIT
ditto -x -k "$dist/$name" "$check"
codesign --verify --strict "$check/Offlane Launcher.app"
echo "$dist/$name"
