#!/usr/bin/env bash
# Expert Workflow installer for Claude Code, OpenCode and Cursor.
#
#   ./install.sh                      # Claude Code, via its built-in plugin installer
#   ./install.sh opencode             # OpenCode (global by default)
#   ./install.sh cursor --project     # Cursor, into ./.cursor
#   ./install.sh all                  # everything
#   ./install.sh --uninstall [target]
#
# Remote one-liner:
#   curl -fsSL https://raw.githubusercontent.com/shrekastley/expert-workflow/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- opencode --project
set -euo pipefail

REPO="${EXPERT_WORKFLOW_REPO:-shrekastley/expert-workflow}"
REF="${EXPERT_WORKFLOW_REF:-main}"
PLUGIN="expert-workflow"
MARKETPLACE="expert-workflow"

TARGET=""
SCOPE=""          # claude: user|project ; others: global|project
UNINSTALL=0
FORCE_COPY=0
DRY=0
YES=0
TIERS=""

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m  %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<USAGE
Usage: install.sh [claude|opencode|cursor|all] [options]

Options:
  --project        Install into the current project instead of your user profile
  --global, --user Install for your user (default)
  --copy           (claude) skip the plugin installer; copy skill + agents to ~/.claude
  --uninstall      Remove what this script installed
  --tiers FILE     Use a custom tier->model map (see config/tiers.json); copy-based installs only
  --dry-run        Show what would change (including a diff of AGENTS.md/CLAUDE.md edits) and write nothing
  --yes, -y        Do not ask before editing an existing AGENTS.md/CLAUDE.md
  --repo SLUG      GitHub repo to install from (default: $REPO)
  --ref REF        Git ref to install from (default: $REF)
  -h, --help       Show this help

Default target is 'claude'.
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    claude|opencode|cursor|all) TARGET="$1" ;;
    --project) SCOPE="project" ;;
    --global|--user) SCOPE="user" ;;
    --copy) FORCE_COPY=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --dry-run) DRY=1 ;;
    --yes|-y) YES=1 ;;
    --tiers) shift; TIERS="${1:?--tiers needs a file}" ;;
    --repo) shift; REPO="${1:?--repo needs a value}" ;;
    --ref) shift; REF="${1:?--ref needs a value}" ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Unknown argument: $1" ;;
  esac
  shift
done
TARGET="${TARGET:-claude}"
SCOPE="${SCOPE:-user}"

# ---- locate sources (local checkout, else fetch) ---------------------------
SRC=""
TMP=""
cleanup() { [ -n "$TMP" ] && rm -rf "$TMP"; return 0; }
trap cleanup EXIT

find_local_src() {
  local here
  here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)" || return 1
  [ -f "$here/skills/expert-workflow/SKILL.md" ] && [ -d "$here/adapters" ] && SRC="$here"
}

apply_tiers() { # stage a copy of the sources with the custom tier map applied
  [ -n "$TIERS" ] && [ -z "${TIERS_DONE:-}" ] || return 0
  [ -f "$TIERS" ] || die "--tiers file not found: $TIERS"
  command -v python3 >/dev/null 2>&1 || die "--tiers needs python3"
  [ -n "$TMP" ] || TMP="$(mktemp -d)"
  mkdir -p "$TMP/staged" && cp -R "$SRC/." "$TMP/staged/"
  python3 "$TMP/staged/scripts/sync.py" --root "$TMP/staged" --tiers "$TIERS" >/dev/null || die "could not apply $TIERS"
  SRC="$TMP/staged"; TIERS_DONE=1
  say "Applied custom tiers from $TIERS"
}

ensure_src() {
  [ -n "$SRC" ] && { apply_tiers; return 0; }
  find_local_src && { apply_tiers; return 0; }
  TMP="$(mktemp -d)"
  say "Fetching $REPO@$REF"
  if command -v git >/dev/null 2>&1 && git clone -q --depth 1 --branch "$REF" "https://github.com/$REPO.git" "$TMP/src" 2>/dev/null; then
    SRC="$TMP/src"
  elif command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1; then
    mkdir -p "$TMP/src"
    curl -fsSL "https://github.com/$REPO/archive/refs/heads/$REF.tar.gz" | tar -xz --strip-components=1 -C "$TMP/src" \
      || die "Could not download $REPO@$REF"
    SRC="$TMP/src"
  else
    die "Need git, or curl+tar, to fetch $REPO"
  fi
  apply_tiers
}

copy_files() { # copy_files <src-dir> <dest-dir>
  [ "$DRY" -eq 1 ] || mkdir -p "$2"
  local f
  for f in "$1"/*; do
    [ -f "$f" ] || continue
    if [ "$DRY" -eq 1 ]; then echo "    would copy $2/$(basename "$f")"; else cp "$f" "$2/$(basename "$f")" && echo "    + $2/$(basename "$f")"; fi
  done
  return 0
}

install_skill() { # install_skill <dest-root>
  local d="$1/skills/expert-workflow"
  if [ "$DRY" -eq 1 ]; then echo "    would copy $d/SKILL.md"; return 0; fi
  mkdir -p "$d" && cp "$SRC/skills/expert-workflow/SKILL.md" "$d/SKILL.md" && echo "    + $d/SKILL.md"
}

remove_files() { # remove_files <src-dir> <dest-dir>
  local f dest
  for f in "$1"/*; do
    dest="$2/$(basename "$f")"
    [ -f "$dest" ] || continue
    if [ "$DRY" -eq 1 ]; then echo "    would remove $dest"; else rm -f "$dest" && echo "    - $dest"; fi
  done
  return 0
}


BEGIN_MARK="<!-- expert-workflow:begin -->"
END_MARK="<!-- expert-workflow:end -->"

add_block() { # add_block <file>: idempotently install the standing policy into an instructions file
  ensure_src
  local f="$1" new existing
  new="$(mktemp)"; existing="$(mktemp)"
  if [ -f "$f" ]; then sed "/$BEGIN_MARK/,/$END_MARK/d" "$f" > "$existing"; fi
  { cat "$existing"; [ -s "$existing" ] && echo; echo "$BEGIN_MARK"; cat "$SRC/hooks/policy.md"; echo "$END_MARK"; } > "$new"
  if [ -f "$f" ] && cmp -s "$f" "$new"; then echo "    = policy block in $f already current"; rm -f "$new" "$existing"; return 0; fi
  if [ -s "$f" ]; then
    echo "    changes to $f:"; diff -u "$f" "$new" | sed 's/^/      /' | head -60 || true
    if [ "$DRY" -eq 0 ] && [ "$YES" -eq 0 ] && [ -t 0 ]; then
      printf '    Apply to %s? [y/N] ' "$f"; local ans; read -r ans
      case "$ans" in y|Y|yes) ;; *) echo "    skipped $f"; rm -f "$new" "$existing"; return 0 ;; esac
    fi
  fi
  if [ "$DRY" -eq 1 ]; then echo "    would write policy block to $f"; rm -f "$new" "$existing"; return 0; fi
  mkdir -p "$(dirname "$f")"; cat "$new" > "$f"; rm -f "$new" "$existing"
  echo "    + policy block in $f"
}

remove_block() { # remove_block <file>
  local f="$1"
  [ -f "$f" ] || return 0
  grep -qF "$BEGIN_MARK" "$f" || return 0
  [ "$DRY" -eq 1 ] && { echo "    would remove policy block from $f"; return 0; }
  sed -i "/$BEGIN_MARK/,/$END_MARK/d" "$f"
  [ -s "$f" ] || rm -f "$f"
  echo "    - policy block in $f"
}

# ---- Claude Code -----------------------------------------------------------
claude_scope() { [ "$SCOPE" = "project" ] && echo project || echo user; }

claude_copy_root() { [ "$SCOPE" = "project" ] && echo "$PWD/.claude" || echo "$HOME/.claude"; }

claude_install_copy() {
  ensure_src
  local root; root="$(claude_copy_root)"
  say "Copying skill and agents into $root"
  install_skill "$root"
  copy_files "$SRC/agents" "$root/agents"
  add_block "$root/CLAUDE.md"   # no plugin hooks in copy mode, so make it automatic via CLAUDE.md
}

install_claude() {
  if [ -n "$TIERS" ] && [ "$FORCE_COPY" -eq 0 ]; then
    warn "--tiers cannot change a plugin-installer install; using the copy install so your tier map applies."
    FORCE_COPY=1
  fi
  if [ "$DRY" -eq 1 ] && [ "$FORCE_COPY" -eq 0 ] && command -v claude >/dev/null 2>&1; then
    say "Dry run: would run 'claude plugin marketplace add' and 'claude plugin install $PLUGIN@$MARKETPLACE --scope $(claude_scope)'"
    return 0
  fi
  if [ "$FORCE_COPY" -eq 0 ] && command -v claude >/dev/null 2>&1; then
    local source_arg
    if find_local_src; then source_arg="$SRC"; else source_arg="$REPO"; fi
    say "Installing with Claude Code's plugin installer (scope: $(claude_scope))"
    claude plugin marketplace add "$source_arg" \
      || warn "marketplace add reported an error (it may already be added); continuing"
    claude plugin install "$PLUGIN@$MARKETPLACE" --scope "$(claude_scope)" \
      || die "claude plugin install failed. Try inside Claude Code:  /plugin marketplace add $REPO  then  /plugin install $PLUGIN@$MARKETPLACE"
    say "Done. Restart Claude Code (or run /reload-plugins), then ask for work, or run /agents to see expert, worker, quick, scout."
  else
    [ "$FORCE_COPY" -eq 1 ] || warn "'claude' CLI not found on PATH; falling back to a plain file copy."
    claude_install_copy
    say "Done. Restart Claude Code. For the managed install later, run inside Claude Code:"
    echo "    /plugin marketplace add $REPO"
    echo "    /plugin install $PLUGIN@$MARKETPLACE"
  fi
}

uninstall_claude() {
  if [ "$DRY" -eq 0 ] && command -v claude >/dev/null 2>&1; then
    say "Removing Claude Code plugin"
    claude plugin uninstall "$PLUGIN@$MARKETPLACE" --scope "$(claude_scope)" || warn "plugin was not installed via the plugin installer"
    claude plugin marketplace remove "$MARKETPLACE" || true
  fi
  ensure_src
  local root; root="$(claude_copy_root)"
  say "Removing copied files under $root (if any)"
  [ "$DRY" -eq 1 ] || rm -f "$root/skills/expert-workflow/SKILL.md"; [ "$DRY" -eq 1 ] || rmdir "$root/skills/expert-workflow" 2>/dev/null || true
  remove_files "$SRC/agents" "$root/agents"
  remove_block "$root/CLAUDE.md"
}

# ---- OpenCode --------------------------------------------------------------
opencode_root() { [ "$SCOPE" = "project" ] && echo "$PWD/.opencode" || echo "${XDG_CONFIG_HOME:-$HOME/.config}/opencode"; }

install_opencode() {
  ensure_src
  local root; root="$(opencode_root)"
  say "Installing for OpenCode into $root"
  copy_files "$SRC/adapters/opencode/agents" "$root/agents"
  install_skill "$root"
  add_block "$root/AGENTS.md"
  say "Done. Restart OpenCode. Pick the 'orchestrator' agent (Tab), or @expert / @worker / @quick / @scout directly. The policy is also added to AGENTS.md so it applies to every agent automatically."
  echo "    Models are set in the agent files' 'model:' field; edit them if you use a different provider."
}

uninstall_opencode() {
  ensure_src
  local root; root="$(opencode_root)"
  say "Removing OpenCode files from $root"
  remove_files "$SRC/adapters/opencode/agents" "$root/agents"
  remove_block "$root/AGENTS.md"
  [ "$DRY" -eq 1 ] || rm -f "$root/skills/expert-workflow/SKILL.md"; [ "$DRY" -eq 1 ] || rmdir "$root/skills/expert-workflow" 2>/dev/null || true
}

# ---- Cursor ----------------------------------------------------------------
cursor_root() { [ "$SCOPE" = "project" ] && echo "$PWD/.cursor" || echo "$HOME/.cursor"; }

install_cursor() {
  ensure_src
  local root; root="$(cursor_root)"
  say "Installing for Cursor into $root"
  copy_files "$SRC/adapters/cursor/agents" "$root/agents"
  install_skill "$root"
  if [ "$SCOPE" = "project" ]; then
    copy_files "$SRC/adapters/cursor/rules" "$root/rules"
  else
    warn "Cursor rules are project-scoped; skipped. Re-run with --project inside a repo to add the rule."
  fi
  say "Done. Restart Cursor. Edit 'model:' in $root/agents/*.md to pin specific models (default: expert inherits your chosen model, worker/quick/scout use 'fast')."
}

uninstall_cursor() {
  ensure_src
  local root; root="$(cursor_root)"
  say "Removing Cursor files from $root"
  remove_files "$SRC/adapters/cursor/agents" "$root/agents"
  [ "$DRY" -eq 1 ] || rm -f "$root/skills/expert-workflow/SKILL.md"; [ "$DRY" -eq 1 ] || rmdir "$root/skills/expert-workflow" 2>/dev/null || true
  remove_files "$SRC/adapters/cursor/rules" "$root/rules"
}

# ---- dispatch --------------------------------------------------------------
run() {
  local action="$1" tool="$2"
  if [ "$UNINSTALL" -eq 1 ]; then "uninstall_$tool"; else "install_$tool"; fi
  : "$action"
}

case "$TARGET" in
  all) for t in claude opencode cursor; do run x "$t"; done ;;
  *)   run x "$TARGET" ;;
esac
