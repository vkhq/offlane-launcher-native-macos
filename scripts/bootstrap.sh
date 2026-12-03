#!/usr/bin/env bash
# Prepares a cloud session (Linux) to build and test LauncherKit and run the
# generators: Swift for Linux in ~/.swift, and the Node tools (Tailwind,
# esbuild) in node_modules. Safe to run again: each part is skipped when it is
# already there. Writes .bootstrap/log.txt, and .bootstrap/done when everything
# succeeded or .bootstrap/failed naming what did not.
# On the Mac (CI) Swift comes with Xcode, so only the Node part runs there.
set -uo pipefail

SWIFT_VERSION=6.4.3

root="$(cd "$(dirname "$0")/.." && pwd)"
state="$root/.bootstrap"
mkdir -p "$state"
rm -f "$state/done" "$state/failed"
log="$state/log.txt"
# On CI the output stays on the console; in a cloud session it goes to the log.
[ -n "${CI:-}" ] || exec >>"$log" 2>&1
echo "=== bootstrap $(date -u +%FT%TZ)"

fail() { echo "FAILED: $*"; echo "$*" >"$state/failed"; exit 1; }
step() { echo; echo "--- $*"; }

if [ "$(uname)" = Linux ]; then
  SWIFT_DIR="$HOME/.swift"
  if ! "$SWIFT_DIR/usr/bin/swift" --version 2>/dev/null | grep -q "Swift version $SWIFT_VERSION"; then
    step "swift $SWIFT_VERSION"
    . /etc/os-release
    case "$ID-$VERSION_ID-$(uname -m)" in
      ubuntu-24.04-x86_64) plat=ubuntu2404; tag=ubuntu24.04 ;;
      ubuntu-24.04-aarch64) plat=ubuntu2404-aarch64; tag=ubuntu24.04-aarch64 ;;
      ubuntu-22.04-x86_64) plat=ubuntu2204; tag=ubuntu22.04 ;;
      ubuntu-22.04-aarch64) plat=ubuntu2204-aarch64; tag=ubuntu22.04-aarch64 ;;
      *) fail "no Swift build chosen for $ID $VERSION_ID $(uname -m)" ;;
    esac
    name="swift-$SWIFT_VERSION-RELEASE-$tag"
    url="https://download.swift.org/swift-$SWIFT_VERSION-release/$plat/swift-$SWIFT_VERSION-RELEASE/$name.tar.gz"
    tmp="$(mktemp -d)"
    # A large download through the session's proxy can be cut off: resume it.
    got=
    for try in 1 2 3 4 5 6; do
      if curl -fsSL --retry 3 -C - -o "$tmp/swift.tar.gz" "$url"; then got=1; break; fi
      echo "download interrupted (try $try), resuming"; sleep $((try * 2))
    done
    [ -n "$got" ] || fail "download of $url (host download.swift.org)"
    tar -xzf "$tmp/swift.tar.gz" -C "$tmp" || fail "unpacking $name"
    rm -rf "$SWIFT_DIR" && mv "$tmp/$name" "$SWIFT_DIR" || fail "moving Swift into $SWIFT_DIR"
    rm -rf "$tmp"
  fi
  export PATH="$SWIFT_DIR/usr/bin:$PATH"
  swift --version || fail "swift does not run (missing system libraries?)"
fi

step "node tools (npm ci)"
cd "$root" || fail "no checkout"
if [ -f package-lock.json ]; then
  npm ci --no-audit --no-fund || fail "npm ci (host registry.npmjs.org)"
fi

if [ "$(uname)" = Linux ]; then
  step "first LauncherKit build"
  swift build --target LauncherKit || fail "swift build --target LauncherKit"
fi

date -u +%FT%TZ >"$state/done"
echo; echo "=== bootstrap done $(date -u +%FT%TZ)"
