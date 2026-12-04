#!/usr/bin/env bash
# The launcher idle, against its speed budgets: the built app started with
# `--fixture idle` (its fake core served over a Unix socket in the app, the
# panel not shown, as between uses), left to settle, then measured:
#   idle memory: physical footprint under 40 MB;
#   idle CPU: 0% (at most 0.03 s of CPU time over 30 s, which Activity
#   Monitor shows as 0.0%).
# Writes what it measured to $1 (default build/snapshots/budgets.txt) and
# fails if a budget isn't met.
#   scripts/idle-budget.sh <app> [out]
set -euo pipefail

app="$1"
out="${2:-build/snapshots/budgets.txt}"
mkdir -p "$(dirname "$out")"
exe="$app/Contents/MacOS/$(defaults read "$app/Contents/Info" CFBundleExecutable)"

"$exe" --fixture idle >/dev/null 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 10
kill -0 "$pid"

# CPU time as ps gives it ([[hh:]mm:]ss.cc), in seconds.
cpu() {
  ps -o time= -p "$pid" | tr -d ' ' | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; printf "%.2f", s }'
}

before="$(cpu)"
sleep 30
after="$(cpu)"
used="$(awk -v a="$after" -v b="$before" 'BEGIN { printf "%.2f", a - b }')"

# Physical footprint (what Activity Monitor calls Memory), in MB; the
# resident size if footprint isn't there.
mb=""
if command -v footprint >/dev/null; then
  mb="$(footprint -p "$pid" 2>/dev/null | grep -Eo 'Footprint: [0-9.]+ [KMG]B' | head -1 \
    | awk '{ v = $2; if ($3 == "KB") v /= 1024; if ($3 == "GB") v *= 1024; printf "%.1f", v }')" || true
fi
how="physical footprint"
if [ -z "$mb" ]; then
  mb="$(ps -o rss= -p "$pid" | awk '{ printf "%.1f", $1 / 1024 }')"
  how="resident size"
fi

{
  echo "idle memory: $mb MB ($how; budget under 40 MB)"
  echo "idle CPU: $used s of CPU time over 30 s (budget 0%: at most 0.03 s)"
} | tee -a "$out"

ok=1
awk -v m="$mb" 'BEGIN { exit !(m < 40) }' || { echo "idle memory over budget" >&2; ok=0; }
awk -v u="$used" 'BEGIN { exit !(u <= 0.03) }' || { echo "idle CPU over budget" >&2; ok=0; }
[ "$ok" = 1 ]
