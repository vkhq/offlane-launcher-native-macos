#!/usr/bin/env bash
# The launcher's bench on a Mac (the perf job in mac.yml): the release app
# built, the core's launcher test server from CORE_PIN started, the app run
# against it with the trace on, and scripts/perf/bench.swift driving it
# with keys posted as a keyboard sends them. Writes to build/perf:
#   results.json  what was measured (scripts/perf-gate.mjs judges it)
#   sample-rest.txt  a sample of the launcher at rest after use
#   sample-show.txt  a sample of it shown and typed in at once, again and again
#   launcher.log  the launcher's own output
#   profile.txt  with "profile", where the launcher's main thread spent its
#                time (its own sampler; the bench's numbers are then slower);
#                profile.txt.1 to .4 the CPU split's parts alone
#   scripts/perf/run.sh [quick] [profile]
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
out="$root/build/perf"
rm -rf "$out"
mkdir -p "$out"
mode="${1:-}"
profile=""
if [ "${2:-}" = profile ] || [ "$mode" = profile ]; then profile="$out/profile.txt"; fi
[ "$mode" = profile ] && mode=""

app="$(scripts/make-app.sh | tail -1)"
exe="$app/Contents/MacOS/$(defaults read "$app/Contents/Info" CFBundleExecutable)"
swiftc -O -o "$out/bench" scripts/perf/bench.swift

# The core test server writes its socket and secret to GITHUB_ENV, or prints them.
line="$(GITHUB_ENV= scripts/core-test-server.sh | tail -1)"
socket="$(sed -n 's/.*OFFLANE_E2E_SOCKET=\([^ ]*\).*/\1/p' <<<"$line")"
secret="$(sed -n 's/.*OFFLANE_DEV_SECRET=\([^ ]*\).*/\1/p' <<<"$line")"
core_pid="$(cat .e2e/server.pid)"
[ -n "$socket" ] && [ -n "$secret" ] || { echo "no core test server" >&2; exit 1; }

# The test world's timer would tick beside the menu bar icon every second.
node scripts/perf/cancel-timers.mjs "$socket" "$secret" || true

OFFLANE_CORE_SOCKET="$socket" OFFLANE_DEV_SECRET="$secret" OFFLANE_TRACE=launcher OFFLANE_PROFILE="$profile" \
  "$exe" >"$out/launcher.log" 2>&1 &
pid=$!
cleanup() {
  kill "$pid" 2>/dev/null || true
  kill "$core_pid" 2>/dev/null || true
}
trap cleanup EXIT
# Started, connected and settled, as between uses.
sleep 20
kill -0 "$pid"

status=0
BENCH_PROFILE="$([ -n "$profile" ] && echo 1 || echo 0)" "$out/bench" "$pid" "$core_pid" "$out/results.json" "${mode:-full}" "$out/sample-show.txt" || status=$?

if kill -0 "$pid" 2>/dev/null; then
  sample "$pid" 10 -mayDie -file "$out/sample-rest.txt" >/dev/null 2>&1 || true
fi
tail -100 .e2e/server.log >"$out/core.log" 2>/dev/null || true
exit "$status"
