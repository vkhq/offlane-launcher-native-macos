#!/usr/bin/env bash
# Fetches the newest successful macOS build of Offlane Launcher from GitHub
# Actions and opens it. Needs only `gh` (signed in); nothing is built here.
#   scripts/get-mac-build.sh            newest build of any branch
#   scripts/get-mac-build.sh <branch>   newest build of that branch
set -euo pipefail
repo="vkhq/offlane-launcher-native-macos"
branch="${1:-}"
dest="$HOME/Applications/Offlane Launcher (dev)"

args=(--repo "$repo" --workflow mac.yml --status success --limit 1 --json databaseId,headBranch,headSha,createdAt)
[ -n "$branch" ] && args+=(--branch "$branch")
run="$(gh run list "${args[@]}" --jq '.[0] | "\(.databaseId) \(.headBranch) \(.headSha[0:7]) \(.createdAt)"')"
[ -n "$run" ] || { echo "No successful mac build${branch:+ on $branch} yet."; exit 1; }
read -r id from sha when <<<"$run"

# A build of an older commit would look like a broken app, so when the
# branch has moved on, build its head first.
head="$(gh api "repos/$repo/commits/${branch:-main}" --jq '.sha[0:7]' 2>/dev/null || true)"
if [ -n "$head" ] && [ "$head" != "$sha" ]; then
  echo "Newest build is of $sha, but ${branch:-main} is at $head: building $head (about 10 minutes)."
  gh workflow run mac.yml --repo "$repo" --ref "${branch:-main}" -f tests=false
  sleep 10
  new="$(gh run list --repo "$repo" --workflow mac.yml --branch "${branch:-main}" --limit 1 --json databaseId --jq '.[0].databaseId')"
  gh run watch "$new" --repo "$repo" --exit-status >/dev/null || { echo "Build $new failed."; exit 1; }
  id="$new"; sha="$head"; when="now"
fi
echo "Build $id: branch ${branch:-$from}, commit $sha, $when"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
gh run download "$id" --repo "$repo" --name offlane-launcher-native-macos --dir "$tmp"

osascript -e 'tell application id "app.offlane.launcher" to quit' 2>/dev/null || true
rm -rf "$dest"
mkdir -p "$dest"
ditto -x -k "$tmp/offlane-launcher-native-macos.zip" "$dest"
app="$(find "$dest" -maxdepth 1 -name '*.app' | head -1)"
xattr -dr com.apple.quarantine "$app" 2>/dev/null || true
echo "Opening $app"
open "$app"
