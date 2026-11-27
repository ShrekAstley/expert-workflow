# Expert Workflow

A skill plus a small team of subagents that routes each part of a request to the right model tier.

| Agent | Model | Job |
|-------|-------|-----|
| `expert` | Opus | Design decisions, root-cause debugging, security/concurrency-sensitive code, reviewing risky diffs |
| `worker` | Sonnet | Well-specified implementation, tests, docs, migrations, executing the expert's plan |
| `scout` | Haiku | Read-only search, summarization, condensing logs and test output |
| `quick` | Haiku | Easy edits and chores: renames, formatting, boilerplate, doc/config tweaks, run-and-report |

The `expert-workflow` skill turns your main session into an orchestrator: triage, decompose, delegate with a complete brief, run independent units in parallel, verify, and escalate to the expert when a worker struggles. Trivial requests are handled directly, with no delegation overhead.

## Automatic by default

Nothing needs to be invoked. On Claude Code, a `SessionStart` hook loads the standing policy (`hooks/policy.md`) and a `UserPromptSubmit` hook reinforces it on every prompt, so routing and skill selection do not depend on the model deciding to load the skill. Each response starts with a visible line such as `[orchestrator] Routing: none matched | quick x1 | one-line rename`, so you can see what it chose. Delegation is required beyond a single small action, and routing is Haiku-first: `quick`/`scout` for easy work, `worker` (Sonnet) for well-specified implementation, `expert` (Opus) only for hard decisions. OpenCode (`orchestrator` agent plus an `AGENTS.md` policy block) and Cursor (`alwaysApply` rule) get the same behavior. In `--copy` mode on Claude Code (no plugin hooks), the policy is added to `CLAUDE.md` between `expert-workflow` markers instead; `--uninstall` removes only that block.

## Callsigns, reporting and the agent log

- **Callsigns.** Each spawned agent gets the next NATO phonetic name (Alfa, Bravo, Charlie, ... Zulu, then Alfa-2). Output is tagged `[Bravo · worker · Sonnet]`; the orchestrator is `[orchestrator]` and ends with an `Agents:` line, e.g. `Agents: Alfa scout (recon), Bravo expert (design), Charlie+Delta worker (impl)`. Tags name the tier, not a model version, so they stay correct if you change `model:`.
- **Report up, boss decides.** When an agent finishes it ends with a `Report to <Boss>:` block (status, result, *affects others*, needs from you). Agents never message peers. The boss (the orchestrator) relays a report to other agents only if it changes their work: shared files or interfaces, an invalidated plan, a blocker. Otherwise nothing is relayed, which keeps contexts small.
- **Spawn requests (max 3 layers).** Subagents can't spawn, so they ask: a layer-2 agent ends its reply with a `Spawn request to orchestrator:` block, and the orchestrator vets it (cheapest tier, scope, cost; at most 4 children per requester and 12 live agents), spawns the children as layer 3 with the requester as their boss, forwards their reports, and resumes the requester with the results. Layer 3 cannot request more; there is no layer 4. Example: Beta (Sonnet) asks for two helpers, the orchestrator spawns Gamma and Epsilon (Haiku) with `Boss: Beta`, they report, the orchestrator forwards both reports to Beta, and Beta finishes.
- **Alerts between agents.** An agent can add `Alert to <Callsign>:` to its report. The orchestrator forwards it promptly (SendMessage to a running agent, or into the brief of a pending one). Agents never contact each other directly, because Claude Code subagents cannot; the orchestrator is the switchboard.
- **Log.** `.agents/log/YYYY-MM-DD.md` holds a table per request: callsign, role, boss, task, status, result, and whether/why it was relayed. On Claude Code, hooks also append every spawn/start/stop to `.agents/log/events.jsonl` automatically. Logs are not committed for you (consider gitignoring `.agents/log/`) and hold no secrets or full prompts.

## Phases and modes

**Phases.** Non-trivial work moves through up to three phases, named in the routing line and in each brief:

1. **Explore:** `scout`s (Haiku, parallel, read-only) gather facts with paths and line numbers.
2. **Delegate:** `expert`s (Opus) turn the findings into a plan split into units, each with tier, scope and done-when.
3. **Implement:** `quick`s (Haiku, mechanical) and `worker`s (Sonnet, specified changes) execute in parallel with disjoint scope; the orchestrator verifies.

Phases a task does not need are skipped. A familiar 2-3 file change with a precise spec takes the fast path: one `worker`, no phases.

**Modes.** Steer cost and quality in plain words, or with `/expert-workflow:mode <name>`. The mode is stored in `.agents/mode` and survives sessions.

| Say | Mode | Effect |
|-----|------|--------|
| (default) / "balanced mode" | `balanced` | Haiku first, Opus only for real decisions |
| "expert mode" | `expert` | Every non-trivial task gets an expert-planned Delegate phase, hard decisions go to experts first, an expert reviews the final diff, `worker` implements anything not purely mechanical. Costs more. |
| "budget mode" | `budget` | Haiku/Sonnet only; Opus after two failures or on request |
| "turn off expert workflow" | `off` | No delegation, routing lines, injected context or logging. `EXPERT_WORKFLOW=off` in the environment is the kill switch; `EXPERT_WORKFLOW=<mode>` overrides the file. |

**Failures.** A failed unit (failed or blocked report, failing check, no report) is retried once at the next tier up with the failure output; if the top tier fails, the orchestrator stops and tells you. Mechanical units in an expert's plan are handed down to `quick`/`worker`. Which tier worked for which task type is recorded under "Routing notes" in `.agents/TOOLS.md`.

## Status and tuning

- `/expert-workflow:status` renders `.agents/log/events.jsonl`: spawns, live agents, recent events, and scopes that overlap between agents (needs `jq`).
- `config/tiers.json` maps each tier to a model per tool. Edit it and run `python3 scripts/sync.py` to rewrite every agent file; `python3 scripts/sync.py --check` verifies models, frontmatter, versions, hooks and policy drift (CI runs it).
- `install.sh --tiers FILE` applies a custom map to a copy-based install (OpenCode, Cursor, `claude --copy`), e.g. no Opus. `--dry-run` shows every change, including a diff of edits to `AGENTS.md`/`CLAUDE.md`, and writes nothing; existing instruction files are only edited after you confirm (or pass `--yes`).

## Install

### Claude Code (built-in plugin installer)

Inside Claude Code:

```
/plugin marketplace add shrekastley/expert-workflow
/plugin install expert-workflow@expert-workflow
```

Or from a shell (uses `claude plugin ...` under the hood):

```bash
curl -fsSL https://raw.githubusercontent.com/shrekastley/expert-workflow/main/install.sh | bash
# project scope (shared via .claude/settings.json):
curl -fsSL https://raw.githubusercontent.com/shrekastley/expert-workflow/main/install.sh | bash -s -- claude --project
```

If the `claude` CLI is not on your PATH, the script falls back to copying files into `~/.claude`. Use `--copy` to force that.

Verify with `/agents` (you should see `expert`, `worker`, `quick`, `scout`). Agents are namespaced as `expert-workflow:expert`, etc.

### OpenCode

```bash
./install.sh opencode              # ~/.config/opencode
./install.sh opencode --project    # ./.opencode
```

Installs the three subagents, a primary `orchestrator` agent, and the skill. Models default to `anthropic/claude-opus-5-5`, `anthropic/claude-sonnet-5-5`, `anthropic/claude-haiku-4-5`; edit the `model:` line in each agent file for another provider.

### Cursor

```bash
./install.sh cursor --project      # ./.cursor  (agents, skill, rule)
./install.sh cursor                # ~/.cursor  (agents, skill)
```

Cursor identifies models by its own names, so by default `expert` inherits the model you have selected and `worker`/`scout` use `fast`. To pin models, edit `model:` in `.cursor/agents/*.md`.

### All at once / uninstall

```bash
./install.sh all
./install.sh --uninstall all
```

Run `./install.sh --help` for all options. `EXPERT_WORKFLOW_REPO` and `EXPERT_WORKFLOW_REF` override the source repo and ref.

## Usage

Just ask for work: "add rate limiting to the API and make sure it can't be bypassed". The skill triggers on non-trivial tasks, or invoke it explicitly ("use the expert-workflow skill"). In OpenCode, switch to the `orchestrator` agent. In Cursor, ask it to use the `expert-workflow` skill/rule.

## Automatic skill selection

On every prompt the orchestrator scans the skills available in the session and uses the best-matching ones (and hands the relevant rules to subagents). It does this without asking. It only stops to ask you when it is dire: the choice would materially change token/cost usage, has irreversible or external side effects, or conflicts with another skill or your instructions.

- Claude Code: a `UserPromptSubmit` hook (`hooks/hooks.json`) injects a short reminder each prompt (a one-liner for short prompts); the full rules are in the skill.
- OpenCode: built into the `orchestrator` agent.
- Cursor: the rule is now `alwaysApply: true`.

## Capturing repeatable work

If the same action comes up twice or more in a session, or a task is clearly generic, the orchestrator offers (once, after delivering, in one short question) to save it as a skill, subagent, slash command, `AGENTS.md`/`CLAUDE.md` rule, or script, and recommends the best fit. `AGENTS.md` and skills are the portable options that help other LLMs and tools too. It creates nothing unless you say yes, and does not re-ask about a pattern you declined.

## Tool ledger

Agents keep `.agents/TOOLS.md` in your project: every skill, subagent, MCP server, command or script that mattered, with what it is, why it is used, how to invoke it, when to avoid it, cost/risk, status and last-used date. Future agents (any LLM, any session) read it first and update it when they finish, editing entries rather than piling up new ones. It is created automatically, with a pointer line added to `AGENTS.md` (and `CLAUDE.md` if present) so every tool finds it. It is never committed for you, and never contains secrets.

## Layout

```
.claude-plugin/        plugin.json + marketplace.json (Claude Code plugin)
skills/expert-workflow/SKILL.md   shared orchestration skill (all three tools)
agents/                Claude Code subagents (expert, worker, quick, scout)
hooks/                 Claude Code hooks (inject.sh, policy, reminder, event log, mode, status renderer)
commands/              /expert-workflow:status and /expert-workflow:mode
config/tiers.json      tier -> model map per tool
scripts/sync.py        sync models from config; --check for CI
adapters/opencode/     OpenCode agents (model: anthropic/...)
adapters/cursor/       Cursor agents + rule
install.sh             installer / uninstaller
```

## Notes and limits

- Claude Code subagents cannot spawn subagents, so the orchestration lives in the main session and the tree stays flat.
- Delegation costs tokens and latency. The skill keeps trivial work in the main session; tune the tier table in `SKILL.md` to your taste.
- Agent frontmatter formats evolve; if a tool rejects a field, check its docs and adjust the files in `adapters/`.

## License

MIT
