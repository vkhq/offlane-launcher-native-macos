#!/usr/bin/env bash
# Starts the core's launcher test server from the release in CORE_PIN, for
# the end-to-end tests (Tests/LauncherAppTests/EndToEnd): plain Node,
# development mode, fixture apps and files, on a temporary socket.
#
# Waiting: a release with the server (and the launcher principal it lets
# the launcher in as) is due from the core; until CORE_PIN names one, this
# says so and starts nothing, and the end-to-end tests skip. Moving
# CORE_PIN to such a release switches them on.
#
# What it takes the server to be (to check against the release that has
# it): the package's `launcher-test-server` bin, run with
# `--socket <path>`, the development secret in OFFLANE_DEV_SECRET, and the
# socket made once it is ready.
#
# Writes OFFLANE_E2E_SOCKET and OFFLANE_DEV_SECRET to $GITHUB_ENV (or
# prints them), and the server's pid to .e2e/server.pid.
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
  echo "Waiting: core $pin has no launcher test server; the end-to-end tests skip until CORE_PIN names a release with it."
  exit 0
fi

(cd "$work/package" && npm install --omit=dev --ignore-scripts --no-audit --no-fund >/dev/null)
socket="/tmp/ofl-e2e-$$.sock"
secret="$(node -e 'process.stdout.write(require("crypto").randomBytes(16).toString("hex"))')"
OFFLANE_DEV_SECRET="$secret" nohup node "$work/package/$bin" --socket "$socket" >"$work/server.log" 2>&1 &
echo $! >"$work/server.pid"
for _ in $(seq 1 100); do
  [ -S "$socket" ] && break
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
