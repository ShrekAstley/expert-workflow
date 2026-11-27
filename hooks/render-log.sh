#!/usr/bin/env bash
# Renders .agents/log/events.jsonl as a markdown status report (used by /expert-workflow:status).
# Usage: render-log.sh [max-rows]   Requires jq.
set -u
root="${CLAUDE_PROJECT_DIR:-$PWD}"; f="$root/.agents/log/events.jsonl"; n="${1:-40}"
[ -f "$f" ] || { echo "No agent events yet ($f)."; exit 0; }
command -v jq >/dev/null 2>&1 || { echo "jq is required to render the log; raw file: $f"; exit 0; }
mode="balanced"; [ -f "$root/.agents/mode" ] && mode="$(tr -d '[:space:]' < "$root/.agents/mode")"
echo "## Agent status (mode: $mode)"
jq -rs --argjson n "$n" '
  def esc: gsub("\\|"; "/") | gsub("\n"; " ");
  (map(select(.event == "SubagentStart")) | map(.agent_id) | map(select(. != null))) as $started
  | (map(select(.event == "SubagentStop")) | map(.agent_id) | map(select(. != null))) as $stopped
  | ([$started[] | select(. as $i | $stopped | index($i) | not)] | length) as $live
  | (map(select(.event == "PreToolUse")) | length) as $spawns
  | "Spawns: \($spawns) | started: \($started|length) | finished: \($stopped|length) | live now: \($live)\n",
    "| Time (UTC) | Event | Agent | Callsign | Scope | Task / result |",
    "|---|---|---|---|---|---|",
    ( .[-$n:][] | "| \(.ts[11:19]) | \(.event) | \(.agent_type // "-") | \(.callsign // "-") | \((.scope // "-") | esc | .[0:60]) | \(((.result // .description // .task // "-") | esc) | .[0:90]) |" ),
    ( [ map(select(.event == "PreToolUse" and (.scope // "") != "")) as $s
        | range(0; $s|length) as $i | range($i+1; $s|length) as $j
        | ($s[$i].scope | [scan("[A-Za-z0-9_./-]+\\.[A-Za-z0-9]+|[A-Za-z0-9_-]+/[A-Za-z0-9_./-]*")] ) as $a
        | ($s[$j].scope | [scan("[A-Za-z0-9_./-]+\\.[A-Za-z0-9]+|[A-Za-z0-9_-]+/[A-Za-z0-9_./-]*")] ) as $b
        | select(([$a[] | select(. as $x | $b | index($x))] | length) > 0)
        | "\($s[$i].callsign // "?") and \($s[$j].callsign // "?") share a path in their scopes" ]
      | if length > 0 then "\nPossible scope overlap (confirm these did not run in parallel):", (.[] | "- " + .) else empty end )
' "$f" 2>/dev/null || echo "Could not parse $f."
