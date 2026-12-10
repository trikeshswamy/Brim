#!/bin/bash
# Turns on Claude Code's side of "Claude needs you" (2026-11-23), once per Mac:
#   1. copies scripts/claude-hook.sh to ~/.claude/hooks/brim-claude.sh
#   2. backs up ~/.claude/settings.json, then adds two hooks to it (Stop → done, permission prompt → needs),
#      replacing any earlier Brim hooks and the 2026-11-23 test hook. Nothing else in the file changes.
# Then turn it on in Brim: Settings → Notices → Claude Code.
#
#   scripts/install-claude-hook.sh            install (asks first)
#   scripts/install-claude-hook.sh --remove   take Brim's hooks out again (asks first)
#   add --yes to skip the question
set -euo pipefail
cd "$(dirname "$0")/.."

remove=0; yes=0
for arg in "$@"; do
  case "$arg" in --remove) remove=1 ;; --yes) yes=1 ;; *) echo "Unknown option: $arg"; exit 2 ;; esac
done

settings="$HOME/.claude/settings.json"
hook="$HOME/.claude/hooks/brim-claude.sh"
[ -f "$settings" ] || { echo "No $settings: is Claude Code installed?"; exit 1; }

if [ $remove = 1 ]; then what="take Brim's hooks out of $settings"; else what="add Brim's 2 hooks to $settings"; fi
if [ $yes = 0 ]; then
  printf 'This will %s (backed up first). Type y: ' "$what"
  read -r answer; [ "$answer" = y ] || { echo "Nothing changed."; exit 0; }
fi

backup="$settings.brim-backup-$(date +%Y%m%d-%H%M%S)"
cp -p "$settings" "$backup"

if [ $remove = 0 ]; then
  mkdir -p "$HOME/.claude/hooks"
  cp scripts/claude-hook.sh "$hook"
  chmod 755 "$hook"
fi

python3 -I - "$settings" "$remove" <<'PY'
import json, os, sys
path, remove = sys.argv[1], sys.argv[2] == "1"
with open(path) as f:
    data = json.load(f)
hooks = data.get("hooks", {})

def ours(entry):
    return any("brim-claude.sh" in h.get("command", "") or "brim-test-log.sh" in h.get("command", "")
               for h in entry.get("hooks", []))

for event in list(hooks):
    hooks[event] = [e for e in hooks[event] if not ours(e)]
    if not hooks[event]:
        del hooks[event]

if not remove:
    def entry(kind, matcher=None):
        e = {"hooks": [{"type": "command", "command": f"bash ~/.claude/hooks/brim-claude.sh {kind}", "async": True}]}
        if matcher:
            e = {"matcher": matcher, **e}
        return e
    hooks.setdefault("Stop", []).append(entry("done"))
    hooks.setdefault("Notification", []).append(entry("needs", "permission_prompt"))

if hooks:
    data["hooks"] = hooks
else:
    data.pop("hooks", None)
tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
os.replace(tmp, path)
PY

# A broken settings.json silently turns off all of Claude Code's settings: check it, put the backup back if not.
if ! /usr/bin/jq -e . "$settings" >/dev/null 2>&1; then
  cp -p "$backup" "$settings"
  echo "Something went wrong; $settings is back as it was."
  exit 1
fi

if [ $remove = 1 ]; then
  rm -f "$hook"
  echo "Brim's hooks are out. Backup: $backup"
else
  echo "Installed. Backup: $backup"
  echo "Now: Brim → Settings → Notices → Claude Code. New Claude sessions pick the hooks up."
fi
