#!/bin/zsh
# Builds Brim Dev (Debug): a separate app for trying changes (2026-11-18), with its own
# name, bundle id (com.theojones.Brim.dev), settings, files and Spotify sign-in. The Brim you use every day
# (build/Brim.app) is never quit or replaced here: scripts/install-daily.sh does that, only when you say so.
# Try Brim Dev with scripts/try-dev.sh (it pauses your Brim and brings it back after).
#
# One Brim Dev (your ask, 2026-11-26): every build, from any worktree, replaces ~/Developer/Brim/build/Brim Dev.app,
# the copy Spotlight and Finder open (worktrees sit in a hidden folder Spotlight skips; it kept opening a 10 Oct
# build). So opening Brim Dev always gives the newest testing build. build/brim-dev-source.txt says which branch.
#
#   scripts/build.sh                 signed with your Apple Development identity (use this for real testing)
#   BRIM_SIGN=adhoc scripts/build.sh ad-hoc signed: no keychain prompt, but permissions won't stick between builds
set -euo pipefail
cd "${0:A:h}/.."

signing=()
if [[ "${BRIM_SIGN:-}" == "adhoc" ]]; then
  signing=(CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual)
fi

# A running Brim Dev would be replaced underneath itself, so quit it first (only Brim Dev: matched by its path).
pkill -f "/build/Brim Dev.app/Contents/MacOS/Brim" 2>/dev/null && sleep 0.5 || true

xcodebuild -project Brim.xcodeproj -scheme Brim -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -quiet build \
  BRIM_BUNDLE_ID=com.theojones.Brim.dev "BRIM_DISPLAY_NAME=Brim Dev" "${signing[@]}"

main=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
shared="$main/build/Brim Dev.app"
# Only ever this one folder: refuse anything else rather than sync over it.
[[ "$shared" == */build/"Brim Dev.app" && -d "$main/.git" ]] || { echo "Unexpected Brim Dev path: $shared"; exit 1; }
mkdir -p "$main/build"
# rsync --delete makes it an exact copy of the new build (old files inside it go) without deleting the folder itself.
rsync -a --delete build/DerivedData/Build/Products/Debug/Brim.app/ "$shared/"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# macOS opens Brim Dev by its ID from whichever copy it knows: it knew 13 and picked a 23 Nov one (your try, 2026-11-26).
# So it knows only the shared copy: this build's own copy is taken off its list (the file stays).
"$lsregister" -u "$PWD/build/DerivedData/Build/Products/Debug/Brim.app" 2>/dev/null || true
"$lsregister" -f "$shared"
source="$(git rev-parse --abbrev-ref HEAD) $(git rev-parse --short HEAD) · built $(date '+%d %b %H:%M')"
echo "$source" > "$main/build/brim-dev-source.txt"
echo "Built Brim Dev from $source${BRIM_SIGN:+ ($BRIM_SIGN)} → $shared (your daily Brim untouched)"
