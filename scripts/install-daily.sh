#!/bin/zsh
# Makes the Brim you use every day from what's checked out here (2026-11-18): builds the normal Brim
# (com.theojones.Brim, Release with DAILY: no debug libraries, the updater off; 2026-12-11, -26% memory), quits yours, puts it at build/Brim.app in the main checkout, opens it.
# Your settings, files and Spotify sign-in stay as they are. Run it only when a change has passed scripts/check.sh
# and your test in Brim Dev. It asks before it replaces anything; --yes skips the question.
set -euo pipefail
cd "${0:A:h}/.."

# Always the main checkout's build/Brim.app, even from a worktree, so macOS permissions and launch-at-login stay
# attached to one app.
main=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
target="$main/build/Brim.app"
branch=$(git rev-parse --abbrev-ref HEAD)
commit=$(git log -1 --format='%h %s')

if [[ "${1:-}" != "--yes" ]]; then
  echo "Replace your daily Brim with branch '$branch' ($commit)?"
  [[ -n "$(git status --porcelain)" ]] && echo "  Note: this folder has uncommitted changes; they go in too."
  read -r "answer?Type y to go on: "
  [[ "$answer" == "y" ]] || { echo "Nothing changed."; exit 0; }
fi

xcodebuild -project Brim.xcodeproj -scheme Brim -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -quiet \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DAILY' build

# Quit only the daily Brim (matched by its path), then swap the app.
pkill -f "/build/Brim.app/Contents/MacOS/Brim" 2>/dev/null && sleep 0.5 || true
rm -rf "$target"
mkdir -p "$main/build"
ditto build/DerivedData/Build/Products/Release/Brim.app "$target"
open "$target"
echo "Your daily Brim is now '$branch' ($commit)."
