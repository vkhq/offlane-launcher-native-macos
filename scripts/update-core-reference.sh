#!/usr/bin/env bash
# Refreshes reference/offlane-core: a read-only copy of the core's wire (the
# framing and JSON-RPC shape every client speaks) and of where its socket is
# (the rule every client works the path out by) and of the handshake (the
# bytes a packaged launcher's proof covers) from offlane-core at the
# release tag in CORE_PIN, and the release's API schema
# (dist/core-api.schema.json, from the tarball the release attaches, checked
# against its SHA-256) and the launcher fixtures packed with it, which scripts/gen-contract.mjs makes the launcher's
# wire types from. The goldens (scripts/gen-golden-wire.mjs,
# scripts/gen-golden-socket.mjs) run this copy's own code. Change CORE_PIN,
# run this, then `npm run gen`.
#   scripts/update-core-reference.sh            copy at CORE_PIN
#   scripts/update-core-reference.sh <tag>      write <tag> (v1.5.0) to CORE_PIN first
#   scripts/update-core-reference.sh --check    only check that the copy is
#                                               what CORE_PIN's release has
set -euo pipefail

check=0
if [ "${1:-}" = "--check" ]; then check=1; shift; fi

root="$(cd "$(dirname "$0")/.." && pwd)"
repo="https://github.com/vkhq/offlane-core"
if [ $# -ge 1 ]; then echo "$1" >"$root/CORE_PIN"; fi
pin="$(tr -d '[:space:]' <"$root/CORE_PIN")"

# What is copied, as paths inside offlane-core.
paths=(
  shared/core/wire.ts
  src/transport/frames.ts
  src/transport/folder.ts
  src/transport/handshake.ts
  src/transport/failure.ts
  shared/core/principal.ts
  shared/core/scopes.ts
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
commit="$(git -C "$tmp" rev-parse FETCH_HEAD)"

# The release's tarball, as npm packs it, and the schema in it.
version="${pin#v}"
tarball="offlane-core-$version.tgz"
curl -fsSL -o "$tmp/$tarball" "$repo/releases/download/$pin/$tarball"
curl -fsSL -o "$tmp/$tarball.sha256" "$repo/releases/download/$pin/$tarball.sha256"
(cd "$tmp" && sha256sum -c --quiet "$tarball.sha256" 2>/dev/null || shasum -a 256 -c "$tarball.sha256")
mkdir -p "$tmp/pkg"
# The schema, and the launcher's fixtures: a recorded session with the
# launcher test server (messages.json), each of its messages as the core's
# encoder frames it (frames.json), and what the server's world holds
# (world.json), which the wire and end-to-end tests are checked against.
packed=(
  dist/core-api.schema.json
  tests/fixtures/launcher/messages.json
  tests/fixtures/launcher/frames.json
  tests/fixtures/launcher/world.json
)
tar -xzf "$tmp/$tarball" -C "$tmp/pkg" "${packed[@]/#/package/}"
for p in "${packed[@]}"; do
  mkdir -p "$tmp/$(dirname "$p")"
  cp "$tmp/pkg/package/$p" "$tmp/$p"
done
paths+=("${packed[@]}")
schema_version="$(node -p "require('$tmp/dist/core-api.schema.json').version")"
if [ "v$schema_version" != "$pin" ]; then
  echo "The schema in $tarball is version $schema_version, not $pin." >&2
  exit 1
fi

dest="$root/reference/offlane-core"
if [ "$check" = 1 ]; then
  for p in "${paths[@]}"; do
    if ! cmp -s "$tmp/$p" "$dest/$p"; then
      echo "reference/offlane-core/$p isn't what $pin has: run scripts/update-core-reference.sh" >&2
      exit 1
    fi
  done
  echo "reference/offlane-core matches $pin"
  exit 0
fi

[ -d "$dest" ] && chmod -R u+w "$dest"
rm -rf "$dest"
mkdir -p "$dest"
for p in "${paths[@]}"; do
  mkdir -p "$dest/$(dirname "$p")"
  cp -R "$tmp/$p" "$dest/$p"
done
cat >"$dest/PIN.md" <<NOTE
Read-only copy of files from $repo at \`$pin\` (commit \`$commit\`),
and \`dist/core-api.schema.json\` and \`tests/fixtures/launcher/\` from that release's tarball (\`$tarball\`,
SHA-256 \`$(cut -d' ' -f1 "$tmp/$tarball.sha256")\`), made by \`scripts/update-core-reference.sh\`. Do not edit: change \`CORE_PIN\`
and run the script again. The files keep offlane-core's licence (LICENSE here).
NOTE
chmod -R a-w "$dest"
echo "reference/offlane-core now at $pin ($(find "$dest" -type f | wc -l) files)"
