#!/bin/bash
# Brim · "Claude needs you" (2026-11-23). Claude Code runs this from its hooks (installed by
# scripts/install-claude-hook.sh): `done` when a reply finishes (Stop), `needs` when it waits for your OK
# (Notification, permission_prompt).
#
# It drops one tiny note for Brim: what happened, the project folder's name, the time, and which Claude app.
# Never what Claude wrote. It prints nothing and always exits 0, so it can't change what Claude does.
kind="$1"
case "$kind" in done|needs) ;; *) exit 0 ;; esac

dir="$HOME/Library/Application Support/Brim Events/claude"
mkdir -p "$dir" 2>/dev/null || exit 0

note=$(/usr/bin/jq -c --arg kind "$kind" --arg app "${CLAUDE_CODE_ENTRYPOINT:-}" \
  '{v: 1, kind: $kind, project: ((.cwd // "") | split("/") | last | .[0:80]), app: ($app | .[0:40]), t: now}' \
  2>/dev/null) || exit 0
[ -n "$note" ] || exit 0

# Written whole under a hidden name, then renamed: Brim never reads half a note.
tmp="$dir/.note-$$-$RANDOM"
if printf '%s\n' "$note" > "$tmp" 2>/dev/null; then
  mv -f "$tmp" "$dir/$(date +%s)-$$-$RANDOM.json" 2>/dev/null
fi
rm -f "$tmp" 2>/dev/null
exit 0
