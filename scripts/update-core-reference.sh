#!/usr/bin/env bash
# Refreshes reference/offlane-core: a read-only copy of the core's wire (the
# framing and JSON-RPC shape every client speaks) and of where its socket is
# (the rule every client works the path out by) from offlane-core at the
# commit in CORE_PIN. The goldens (scripts/gen-golden-wire.mjs,
# scripts/gen-golden-socket.mjs) run this copy's own code. Change CORE_PIN, run this, then
# `npm run gen:wire`.
#   scripts/update-core-reference.sh            copy at CORE_PIN
#   scripts/update-core-reference.sh <commit>   write <commit> to CORE_PIN first
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
repo="https://github.com/vkhq/offlane-core"
[ $# -ge 1 ] && echo "$1" >"$root/CORE_PIN"
pin="$(tr -d '[:space:]' <"$root/CORE_PIN")"

# What is copied, as paths inside offlane-core.
paths=(
  shared/core/wire.ts
  src/transport/frames.ts
  src/transport/folder.ts
  tests/wire.test.ts
  tests/frames.test.ts
  tests/folder.test.ts
  LICENSE
)

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q
git -C "$tmp" remote add origin "$repo"
git -C "$tmp" fetch -q --depth 1 origin "$pin"
git -C "$tmp" -c advice.detachedHead=false checkout -q FETCH_HEAD -- "${paths[@]}"

dest="$root/reference/offlane-core"
[ -d "$dest" ] && chmod -R u+w "$dest"
rm -rf "$dest"
mkdir -p "$dest"
for p in "${paths[@]}"; do
  mkdir -p "$dest/$(dirname "$p")"
  cp -R "$tmp/$p" "$dest/$p"
done
cat >"$dest/PIN.md" <<NOTE
Read-only copy of files from $repo at \`$pin\`,
made by \`scripts/update-core-reference.sh\`. Do not edit: change \`CORE_PIN\`
and run the script again. The files keep offlane-core's licence (LICENSE here).
NOTE
chmod -R a-w "$dest"
echo "reference/offlane-core now at $pin ($(find "$dest" -type f | wc -l) files)"
