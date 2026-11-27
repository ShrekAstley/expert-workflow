# Changelog

Claude Code caches plugins by version: bump `version` in both `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json` for every change, or installs keep the old copy.

## 1.1.0
- Phases: explore (scouts) -> delegate (experts plan) -> implement (quicks and workers), with a fast path for small changes.
- Modes: balanced, expert, budget, off; switch by saying "expert mode" etc. or `/expert-workflow:mode`; persisted in `.agents/mode`; `EXPERT_WORKFLOW` env override and kill switch.
- Hooks: new `inject.sh` replaces the inline echo (short reminder for short prompts, mode detection); event log records callsign and scope.
- `/expert-workflow:status` renders the event log, flags overlapping scopes.
- Escalation, de-escalation, no-report handling and scope-overlap rules; "Routing notes" in the tool ledger.
- `config/tiers.json` and `scripts/sync.py` (sync and `--check`); installer gains `--tiers`, `--dry-run`, `--yes` and shows a diff before editing existing instruction files.
- CI workflow (consistency check, shellcheck, hook and installer smoke tests, plugin validation).

## 1.0.2
- Renumber the standing policy in `hooks/policy.md` in reading order; add this changelog.

## 1.0.1
- Fix `UserPromptSubmit` hook quoting error; the reminder now lives in `hooks/reminder.txt`.

## 1.0.0
- Initial release: Haiku-first tier routing, skill selection, callsigns, boss reporting, spawn requests (max 3 layers), agent log, tool ledger, installer.
