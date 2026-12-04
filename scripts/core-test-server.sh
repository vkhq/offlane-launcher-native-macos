#!/usr/bin/env bash
# Starts the core's launcher test server from the release in CORE_PIN, for
# the end-to-end tests (Tests/LauncherAppTests/EndToEnd): plain Node,
# development mode, the fixture world packed with the release
# (tests/fixtures/launcher/world.json), on a temporary socket.
#
# The server (core v1.5.0 on): the package's `launcher-test-server` bin,
# run with `--socket <path>` (absolute), the development secret in
# OFFLANE_DEV_SECRET (32 bytes as 64 lowercase hex digits, which the
# launcher sends as hello's `dev`); the socket appears (a link to the
# core's own) once its world is in place, and goes on SIGTERM.
#
# Writes OFFLANE_E2E_SOCKET and OFFLANE_DEV_SECRET to $GITHUB_ENV (or
# prints them), the server's pid to .e2e/server.pid and its output to
# .e2e/server.log. Stop it with `kill "$(cat .e2e/server.pid)"`.
#   scripts/core-test-server.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
pin="$(tr -d '[:space:]' <"$root/CORE_PIN")"
version="${pin#v}"
repo="https://github.com/vkhq/offlane-core"
work="$root/.e2e"
rm -rf "$work"
mkdir -p "$work"

tarball="offlane-core-$version.tgz"
curl -fsSL -o "$work/$tarball" "$repo/releases/download/$pin/$tarball"
curl -fsSL -o "$work/$tarball.sha256" "$repo/releases/download/$pin/$tarball.sha256"
(cd "$work" && { sha256sum -c --quiet "$tarball.sha256" 2>/dev/null || shasum -a 256 -c "$tarball.sha256"; })
tar -xzf "$work/$tarball" -C "$work"

bin="$(node -e '
  const pkg = require(process.argv[1]);
  const bins = typeof pkg.bin === "string" ? {} : (pkg.bin || {});
  process.stdout.write(bins["launcher-test-server"] || "");
' "$work/package/package.json")"
if [ -z "$bin" ]; then
  echo "Core $pin has no launcher-test-server bin." >&2
  exit 1
fi

(cd "$work/package" && npm install --omit=dev --ignore-scripts --no-audit --no-fund >/dev/null)
socket="/tmp/ofl-e2e-$$.sock"
secret="$(node -e 'process.stdout.write(require("crypto").randomBytes(32).toString("hex"))')"
# On macOS the core checks its peers' code signatures against its own,
# even in development: under a signed node (as on GitHub's runners) the
# server's own connection, made to put its fixtures in place as the
# launcher, is the core's own program and refused as a launcher. A copy of
# node signed ad hoc has no team, so the core checks no signatures, as a
# development checkout runs (a request for the core).
node_bin="$(command -v node)"
if [ "$(uname)" = "Darwin" ]; then
  cp "$node_bin" "$work/node"
  codesign --force --sign - "$work/node" 2>/dev/null
  node_bin="$work/node"
fi
OFFLANE_DEV_SECRET="$secret" nohup "$node_bin" "$work/package/$bin" --socket "$socket" >"$work/server.log" 2>&1 &
echo $! >"$work/server.pid"
for _ in $(seq 1 300); do
  [ -S "$socket" ] && break
  kill -0 "$(cat "$work/server.pid")" 2>/dev/null || break
  sleep 0.2
done
if [ ! -S "$socket" ]; then
  echo "The launcher test server didn't make $socket:" >&2
  tail -50 "$work/server.log" >&2
  exit 1
fi
echo "Launcher test server from core $pin on $socket"
if [ -n "${GITHUB_ENV:-}" ]; then
  { echo "OFFLANE_E2E_SOCKET=$socket"; echo "OFFLANE_DEV_SECRET=$secret"; } >>"$GITHUB_ENV"
else
  echo "OFFLANE_E2E_SOCKET=$socket OFFLANE_DEV_SECRET=$secret"
fi
