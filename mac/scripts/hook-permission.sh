#!/bin/bash
# Island · « Jaweb Claude mn l-Island ». Claude Code runs this before showing a permission dialog.
# 1. It logs the request (Library/Logs/Island-hooks.log).
# 2. Only when the island runs and its switch is on, it hands the request to the island and waits up
#    to 25 s for « allow » or « deny ». No answer: it says nothing and the usual dialog decides.
# Fail open: whatever goes wrong here, the session carries on as before.
LOG="$HOME/Library/Logs/Island-hooks.log"
SUP="$HOME/Library/Application Support/Island"
DIR="$SUP/permissions"
input=$(cat)
line=$(printf '%s' "$input" | /usr/bin/jq -c '{s: (.session_id // "" | .[0:8]), cwd: (.cwd // "" | split("/") | last), mode: .permission_mode, tool: .tool_name, input: (.tool_input | tostring | .[0:160])}' 2>/dev/null || echo '"unreadable input"')
log() { printf '%s %s\n' "$(date '+%F %T')" "$1" >> "$LOG" 2>/dev/null; }
log "PermissionRequest $line"

[ -f "$SUP/answer-from-island" ] || exit 0
/usr/bin/pgrep -xq Island || exit 0
tool=$(printf '%s' "$input" | /usr/bin/jq -r '.tool_name // ""' 2>/dev/null)
# these two need their answer typed into the dialog itself
case "$tool" in AskUserQuestion|ExitPlanMode|"") exit 0 ;; esac
mkdir -p "$DIR" 2>/dev/null || exit 0
id="$(date +%s)-$$"
printf '%s' "$input" > "$DIR/$id.json" 2>/dev/null || exit 0
for _ in $(seq 1 50); do
  if [ -f "$DIR/$id.answer" ]; then
    a=$(cat "$DIR/$id.answer" 2>/dev/null); rm -f "$DIR/$id.json" "$DIR/$id.answer"
    log "answer $id $a"
    case "$a" in
      allow) printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ;;
      deny)  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Refusé depuis l'"'"'Island."}}}' ;;
    esac
    exit 0
  fi
  sleep 0.5
done
rm -f "$DIR/$id.json"
log "no answer $id (dialog decides)"
exit 0
