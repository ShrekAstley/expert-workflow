---
description: Show or set the expert-workflow mode (balanced, expert, budget, off)
argument-hint: "[balanced|expert|budget|off]"
allowed-tools: Bash
---
Run `"${CLAUDE_PLUGIN_ROOT}/hooks/set-mode.sh" $ARGUMENTS` with the Bash tool. If the path variable is empty, write the mode name (balanced, expert, budget or off) to `.agents/mode` yourself, or read it when no argument was given. Report the result in one line, and for expert or budget add one line on what changes (expert: experts plan and review, costs more; budget: Haiku/Sonnet only, Opus on escalation). Do not spawn agents for this.
