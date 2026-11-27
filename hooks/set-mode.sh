#!/usr/bin/env bash
# Usage: set-mode.sh [balanced|expert|budget|off]   (no argument prints the current mode)
set -u
root="${CLAUDE_PROJECT_DIR:-$PWD}"; f="$root/.agents/mode"
arg="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
case "$arg" in default|normal) arg=balanced ;; solo|none) arg=off ;; esac
case "$arg" in
  "") printf 'mode: %s\n' "$( [ -f "$f" ] && tr -d '[:space:]' < "$f" || echo balanced )" ;;
  balanced|expert|budget|off) mkdir -p "$root/.agents" && printf '%s\n' "$arg" > "$f" && printf 'mode set to %s (stored in .agents/mode)\n' "$arg" ;;
  *) echo "unknown mode '$arg'; use balanced, expert, budget or off" >&2; exit 1 ;;
esac
