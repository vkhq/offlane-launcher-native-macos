#!/usr/bin/env bash
# The launcher's bench on a Mac (the perf job in mac.yml): the release app
# built, the core's launcher test server from CORE_PIN started, the app run
# against it with the trace on, and scripts/perf/bench.swift driving it
# with keys posted as a keyboard sends them. With PERF_RUNS=n (the perf
# job: 5) it does so n times, each with a fresh core and launcher, so the
# gate takes each measure's median. Each run writes to build/perf/run-N:
#   results.json  what was measured (scripts/perf-gate.mjs judges it)
#   sample-rest.txt  a sample of the launcher at rest after use
#   sample-show.txt  a sample of it shown and typed in at once, again and again
#   launcher.log  the launcher's own output
#   core-trace.txt  the core's own line for each search (OFFLANE_TRACE=launcher)
#   profile.txt  with "profile", where the launcher's main thread spent its
#                time (its own sampler; the bench's numbers are then slower);
#                profile.txt.1 to .4 the CPU split's parts alone; .5 to .8
#                only from a key to its rows: a first letter "s", a later
#                letter, a first letter "z", and a key that takes a row away
#   heap-*.txt, vmmap-*.txt  the launcher's memory after a show and after use
#   [PERF_RUNS=n] scripts/perf/run.sh [quick|full] [profile]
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

runs="${PERF_RUNS:-1}"

# One run: a fresh core test server and a fresh launcher, driven and
# measured, its files in $1.
one_run() {
  local dir="$1" line socket secret core_pid pid profile_file="" status=0
  mkdir -p "$dir"
  [ -n "$profile" ] && profile_file="$dir/profile.txt"
  # The core test server writes its socket and secret to GITHUB_ENV, or prints them.
  # The core writes its own line for each search (its parts, and when it
  # sent the answer), kept in core-trace.txt beside the launcher's.
  line="$(GITHUB_ENV= OFFLANE_TRACE=launcher scripts/core-test-server.sh | tail -1)"
  socket="$(sed -n 's/.*OFFLANE_E2E_SOCKET=\([^ ]*\).*/\1/p' <<<"$line")"
  secret="$(sed -n 's/.*OFFLANE_DEV_SECRET=\([^ ]*\).*/\1/p' <<<"$line")"
  core_pid="$(cat .e2e/server.pid)"
  [ -n "$socket" ] && [ -n "$secret" ] || { echo "no core test server" >&2; return 1; }

  # The test world's timer would tick beside the menu bar icon every
  # second, and its first-run walkthrough would take the panel over.
  node scripts/perf/cancel-timers.mjs "$socket" "$secret" || true

  OFFLANE_CORE_SOCKET="$socket" OFFLANE_DEV_SECRET="$secret" OFFLANE_TRACE=launcher OFFLANE_PROFILE="$profile_file" \
    "$exe" >"$dir/launcher.log" 2>&1 &
  pid=$!
  # Started, connected and settled, as between uses.
  sleep 20
  if kill -0 "$pid" 2>/dev/null; then
    BENCH_PROFILE="$([ -n "$profile_file" ] && echo 1 || echo 0)" \
      "$out/bench" "$pid" "$core_pid" "$dir/results.json" "${mode:-full}" "$dir/sample-show.txt" || status=$?
    if [ "$status" = 0 ] && kill -0 "$pid" 2>/dev/null; then
      sample "$pid" 10 -mayDie -file "$dir/sample-rest.txt" >/dev/null 2>&1 || true
    fi
  else
    echo "the launcher didn't start" >&2
    status=1
  fi
  grep -v "^launcher-trace " .e2e/server.log | tail -100 >"$dir/core.log" 2>/dev/null || true
  grep "^launcher-trace " .e2e/server.log >"$dir/core-trace.txt" 2>/dev/null || true
  kill "$pid" 2>/dev/null || true
  kill "$core_pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  sleep 2
  return "$status"
}

status=0
for i in $(seq 1 "$runs"); do
  echo "bench: run $i of $runs"
  # A run that fails (the core or the launcher didn't start) is tried once more.
  if ! one_run "$out/run-$i"; then
    echo "bench: run $i failed; trying it again"
    rm -rf "$out/run-$i"
    one_run "$out/run-$i" || status=$?
  fi
done
exit "$status"
