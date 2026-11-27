---
description: Show recent agent activity (spawns, live agents, scope overlaps) from the expert-workflow event log
allowed-tools: Bash
---
Run `"${CLAUDE_PLUGIN_ROOT}/hooks/render-log.sh"` with the Bash tool and show its output as is. If the path variable is empty, run `.agents`-relative: `bash hooks/render-log.sh`. Then add at most two lines: which agents are still live and any scope overlap worth acting on. Do not spawn agents for this.
