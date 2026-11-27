#!/usr/bin/env bash
# Context injector for the SessionStart and UserPromptSubmit hooks.
#   inject.sh policy   -> standing policy (session start)
#   inject.sh prompt   -> per-prompt reminder; also detects "expert mode" style switches
# Mode lives in .agents/mode (balanced|expert|budget|off); EXPERT_WORKFLOW=<mode> overrides it.
# Prints nothing when the mode is "off". Never fails the session.
set -u
kind="${1:-policy}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="${CLAUDE_PROJECT_DIR:-$PWD}"
modefile="$root/.agents/mode"
input=""; [ "$kind" = "prompt" ] && input="$(cat 2>/dev/null || true)"

valid() { case "$1" in balanced|expert|budget|off) return 0 ;; *) return 1 ;; esac; }
norm()  { case "$1" in default|normal) echo balanced ;; solo|none|disabled) echo off ;; *) echo "$1" ;; esac; }

mode="balanced"
[ -f "$modefile" ] && m="$(norm "$(tr -d '[:space:]' < "$modefile" 2>/dev/null | tr '[:upper:]' '[:lower:]')")" && valid "$m" && mode="$m"
env_mode="$(norm "$(printf '%s' "${EXPERT_WORKFLOW:-}" | tr '[:upper:]' '[:lower:]')")"
valid "$env_mode" && mode="$env_mode"

switched=""
if [ "$kind" = "prompt" ]; then
  if command -v jq >/dev/null 2>&1; then prompt="$(printf '%s' "$input" | jq -r '.prompt // empty' 2>/dev/null)"; else prompt="$input"; fi
  lc="$(printf '%s' "$prompt" | tr '[:upper:]' '[:lower:]')"
  new=""
  if m="$(printf '%s' "$lc" | grep -oE '(expert|budget|balanced|default|solo) mode' | head -1)" && [ -n "$m" ]; then
    new="$(norm "${m%% mode}")"
  elif printf '%s' "$lc" | grep -qE '(turn off|disable|stop using|pause) (the )?(expert[ -]workflow|orchestrat)'; then
    new="off"
  elif printf '%s' "$lc" | grep -qE '(turn on|enable|resume) (the )?(expert[ -]workflow|orchestrat)'; then
    new="balanced"
  fi
  if [ -n "$new" ] && valid "$new" && [ "$new" != "$mode" ] && [ -z "${EXPERT_WORKFLOW:-}" ]; then
    mkdir -p "$root/.agents" 2>/dev/null && printf '%s\n' "$new" > "$modefile" 2>/dev/null
    mode="$new"; switched="yes"
  fi
fi

[ "$mode" = "off" ] && { [ -n "$switched" ] && echo "expert-workflow: mode is now OFF. Do not delegate or print routing lines until the user turns it back on (e.g. 'balanced mode')."; exit 0; }

case "$kind" in
  policy)
    cat "$here/policy.md"
    echo; echo "Current mode: $mode (change with 'expert mode', 'budget mode', 'balanced mode', 'turn off expert workflow', or /expert-workflow:mode)."
    ;;
  prompt)
    [ -n "$switched" ] && echo "expert-workflow: the user switched to $mode mode; acknowledge in one short line, then follow that mode's rules."
    if [ "${#prompt}" -lt 60 ] && [ "$mode" = "balanced" ] && [ -z "$switched" ]; then
      echo "expert-workflow ($mode mode): short prompt. Handle a single small action inline; otherwise route as usual (explore -> delegate -> implement) and print the [orchestrator] line."
    else
      sed "s/{{MODE}}/$mode/g" "$here/reminder.txt"
    fi
    ;;
esac
exit 0
