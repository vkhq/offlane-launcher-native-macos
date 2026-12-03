#!/usr/bin/env bash
# SessionStart hook. In a cloud session, starts scripts/bootstrap.sh in the
# background unless it already finished. Locally it does nothing: this project
# is built in the cloud and on CI. Until scripts/bootstrap.sh exists (the first
# batch writes it), there is nothing to install, so the bootstrap counts as done.
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || exit 0

root="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
state="$root/.bootstrap"
mkdir -p "$state"

if [ ! -f "$root/scripts/bootstrap.sh" ]; then
  echo none >"$state/done"
  echo "Bootstrap: no scripts/bootstrap.sh yet, nothing to install."
  exit 0
fi
if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
  echo 'export PATH="$HOME/.swift/usr/bin:$PATH"' >>"$CLAUDE_ENV_FILE"
fi
# A "none" marker was written before bootstrap.sh existed: it no longer counts.
[ "$(cat "$state/done" 2>/dev/null)" = none ] && rm -f "$state/done"
if [ -f "$state/done" ]; then
  echo "Bootstrap: ready (.bootstrap/done)."
  exit 0
fi
if pgrep -f "scripts/bootstrap.sh" >/dev/null; then
  echo "Bootstrap: already running. Wait for .bootstrap/done (log: .bootstrap/log.txt)."
  exit 0
fi
nohup bash "$root/scripts/bootstrap.sh" >/dev/null 2>&1 &
echo "Bootstrap: started in the background. Wait for .bootstrap/done before building; .bootstrap/failed names a failure; log: .bootstrap/log.txt."
