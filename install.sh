#!/bin/bash
# Installs Brim from its GitHub releases. Read it before you run it: it's short on purpose.
#
#   curl -fsSLO https://raw.githubusercontent.com/trikeshswamy/Brim/main/install.sh
#   less install.sh        # read it
#   bash install.sh
#
# What it does, in order:
#   1. Checks for Apple silicon and macOS 26 or later.
#   2. Downloads Brim.dmg and its SHA-256 from github.com over HTTPS, and checks they match.
#   3. Checks the app inside is signed by Brim's own certificate (pinned below), so a swapped download is refused
#      even if its checksum was swapped too.
#   4. Copies Brim.app into /Applications (or ~/Applications if you can't write there) and opens it.
#
# What it never does: ask for your password, use sudo, delete anything, change a system setting, or install
# anything but Brim. Files downloaded with curl aren't marked "from the internet", so macOS doesn't show the
# "can't be checked for malicious software" warning: you trust this script and Brim's certificate instead of Apple.
set -euo pipefail

readonly repo="trikeshswamy/Brim"
readonly base="https://github.com/$repo/releases/latest/download"
# Brim's signing certificate (SHA-1 of the leaf; checked on 0.39.8). A new certificate means a new script.
readonly requirement='identifier "com.theojones.Brim" and certificate leaf = H"9157ca3ce4be0882bf946ad557c4dbf626ce3647"'

say() { printf '%s\n' "$*"; }
fail() { printf 'Brim install stopped: %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || fail "Brim runs on macOS only."
[[ "$(uname -m)" == "arm64" ]] || fail "Brim needs a Mac with Apple silicon."
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 26 )) || fail "Brim needs macOS 26 or later (this Mac has $(sw_vers -productVersion))."

# Where it goes. BRIM_INSTALL_DIR is only for testing the script.
dest="${BRIM_INSTALL_DIR:-/Applications}"
if [[ -z "${BRIM_INSTALL_DIR:-}" && ! -w "$dest" ]]; then
    dest="$HOME/Applications"
    mkdir -p "$dest"
fi
if [[ -e "$dest/Brim.app" ]]; then
    fail "Brim is already in $dest. It updates itself: Brim → Settings → About → Check for Updates…"
fi

# A fresh folder of our own; macOS clears it from the temporary folder by itself.
work="$(mktemp -d "${TMPDIR:-/tmp}/brim-install.XXXXXX")"
mount=""
cleanup() { [[ -n "$mount" ]] && hdiutil detach -quiet "$mount" || true; }
trap cleanup EXIT

say "Downloading Brim…"
curl -fsSL --proto '=https' --tlsv1.2 -o "$work/Brim.dmg" "$base/Brim.dmg"
curl -fsSL --proto '=https' --tlsv1.2 -o "$work/Brim.dmg.sha256" "$base/Brim.dmg.sha256"

expected="$(awk '{print $1}' "$work/Brim.dmg.sha256")"
actual="$(shasum -a 256 "$work/Brim.dmg" | awk '{print $1}')"
[[ "$expected" =~ ^[0-9a-f]{64}$ ]] || fail "the published checksum is unreadable."
[[ "$actual" == "$expected" ]] || fail "the download doesn't match its checksum. Nothing was installed."

say "Checking Brim's signature…"
mount="$(hdiutil attach -nobrowse -readonly -noverify "$work/Brim.dmg" 2>/dev/null | awk -F'\t' '/\/Volumes\//{print $NF}')"
[[ -d "$mount/Brim.app" ]] || fail "Brim.app isn't in the download."
codesign --verify --deep --strict -R="$requirement" "$mount/Brim.app" 2>/dev/null \
    || fail "Brim.app isn't signed with Brim's certificate. Nothing was installed. Please report this: github.com/$repo/issues"

say "Installing to $dest…"
ditto "$mount/Brim.app" "$dest/Brim.app"
codesign --verify --deep --strict -R="$requirement" "$dest/Brim.app" 2>/dev/null \
    || fail "the copy in $dest didn't verify. Move $dest/Brim.app to the Trash and try again."

if [[ -z "${BRIM_NO_OPEN:-}" ]]; then
    open "$dest/Brim.app"
    say "Brim is open: look at the top of your screen."
else
    say "Installed (not opened)."
fi
