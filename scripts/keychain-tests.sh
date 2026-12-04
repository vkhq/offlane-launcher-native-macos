#!/usr/bin/env bash
# The launcher's real-keychain tests (LauncherKeychainTests), each in its own
# `swift test` run with a time limit: a keychain call that waits on a dialog
# no one will answer is killed and named, and leaves nothing running behind
# it for the steps after. Run by the Mac build after the other tests.
set -uo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
limit="${KEYCHAIN_TEST_LIMIT:-60}"
tests="$(sed -n 's/^ *\(@MainActor \)\{0,1\}func \(test[A-Za-z]*\)(.*/\2/p' Tests/LauncherAppTests/Core/LauncherKeychainTests.swift)"
failed=0
passed=0
for name in $tests; do
  echo "=== $name"
  swift test --skip-build --filter "LauncherKeychainTests/$name" >"keychain-$name.log" 2>&1 &
  pid=$!
  waited=0
  while kill -0 "$pid" 2>/dev/null && [ "$waited" -lt "$limit" ]; do sleep 1; waited=$((waited + 1)); done
  if kill -0 "$pid" 2>/dev/null; then
    echo "$name: still running after ${limit}s, killed"
    pkill -P "$pid" 2>/dev/null; kill "$pid" 2>/dev/null
    pkill -f "xctest.*LauncherKeychainTests" 2>/dev/null
    pkill -x xctest 2>/dev/null
    sleep 2
    failed=$((failed + 1))
  elif wait "$pid"; then
    passed=$((passed + 1))
  else
    failed=$((failed + 1))
  fi
  grep -E "keychain test:|error|passed|failed" "keychain-$name.log" | grep -v "warning:" | tail -25
  cat "keychain-$name.log" >>keychain-log.txt
  rm -f "keychain-$name.log"
done
echo "Keychain tests: $passed passed, $failed failed"
[ "$failed" -eq 0 ] && [ "$passed" -ge 7 ]
