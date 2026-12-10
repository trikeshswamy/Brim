#!/bin/zsh
# Try Brim Dev without two islands on screen (2026-11-18): pauses your daily Brim, opens the one Brim Dev,
# and when you quit Brim Dev (or press Ctrl-C here) opens your daily Brim again. Your Brim is never changed,
# only paused. Build Brim Dev first with scripts/build.sh. Extra arguments go to Brim Dev (e.g. --ax-dump file).
set -euo pipefail
cd "${0:A:h}/.."

main=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
# The one Brim Dev every build replaces (scripts/build.sh), the same one Spotlight opens.
dev="$main/build/Brim Dev.app"
[[ -d "$dev" ]] || { echo "No $dev yet: run scripts/build.sh first."; exit 1; }
[[ -f "$main/build/brim-dev-source.txt" ]] && echo "Brim Dev: $(cat "$main/build/brim-dev-source.txt")"
daily="$main/build/Brim.app"

was_running=0
if pkill -f "/build/Brim.app/Contents/MacOS/Brim" 2>/dev/null; then was_running=1; sleep 0.5; fi
bring_back() { [[ $was_running == 1 && -d "$daily" ]] && open "$daily" && echo "Your daily Brim is back."; }
trap bring_back EXIT

echo "Brim Dev is running; quit it (right-click the island → Quit) to get your Brim back."
open -W "$dev" --args "$@"
# Brim Dev can restart itself (the welcome's Finish & Restart): `open -W` returns when the first one exits, so wait
# until no Brim Dev is left, or both islands would run at once (found in your try, 2026-11-18 19:45).
sleep 3
while pgrep -f "/build/Brim Dev.app/Contents/MacOS/Brim" >/dev/null; do sleep 1; done
