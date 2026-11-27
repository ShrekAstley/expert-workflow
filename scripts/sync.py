#!/usr/bin/env python3
"""Keep the repo consistent.

  python3 scripts/sync.py                    write model: lines from config/tiers.json into every agent file
  python3 scripts/sync.py --check            verify only (used by CI); exit 1 on any problem
  python3 scripts/sync.py --root DIR --tiers FILE   operate on another tree / tier map (used by install.sh --tiers)
"""
import argparse, json, os, re, stat, subprocess, sys

AGENT_DIRS = {"claude": "agents", "opencode": "adapters/opencode/agents", "cursor": "adapters/cursor/agents"}
TIERS = ("expert", "worker", "quick", "scout")
# Terms every policy copy must still mention, to catch drift between copies.
POLICY_FILES = ["skills/expert-workflow/SKILL.md", "hooks/policy.md", "adapters/cursor/rules/expert-workflow.mdc",
                "adapters/opencode/agents/orchestrator.md"]
POLICY_TERMS = ["Routing", "callsign", "Report to", "Spawn request", "Haiku", "explore", "implement", "expert mode", "budget"]
FRONT = re.compile(r"\A---\n(.*?)\n---\n", re.S)


def read(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--root", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument("--tiers")
    a = ap.parse_args()
    root = a.root
    errors = []
    tiers = json.loads(read(a.tiers or os.path.join(root, "config/tiers.json")))["tiers"]

    for tool, d in AGENT_DIRS.items():
        for tier in TIERS:
            p = os.path.join(root, d, tier + ".md")
            if not os.path.isfile(p):
                errors.append(f"missing {d}/{tier}.md"); continue
            text = read(p)
            m = FRONT.match(text)
            if not m:
                errors.append(f"{d}/{tier}.md: no frontmatter"); continue
            fm = m.group(1)
            for key in (("description", "model") if tool == "opencode" else ("name", "description", "model")):
                if not re.search(rf"^{key}:", fm, re.M):
                    errors.append(f"{d}/{tier}.md: frontmatter lacks {key}")
            want = tiers[tier][tool]
            have = re.search(r"^model:\s*(.+)$", fm, re.M)
            if have and have.group(1).strip() != want:
                if a.check:
                    errors.append(f"{d}/{tier}.md: model is {have.group(1).strip()!r}, config says {want!r} (run scripts/sync.py)")
                else:
                    new = re.sub(r"^model:.*$", f"model: {want}", fm, count=1, flags=re.M)
                    with open(p, "w", encoding="utf-8") as f:
                        f.write("---\n" + new + "\n---\n" + text[m.end():])
                    print(f"updated {d}/{tier}.md -> {want}")

    if not a.check:
        sys.exit(0)

    # version parity
    pv = json.loads(read(os.path.join(root, ".claude-plugin/plugin.json")))["version"]
    mp = json.loads(read(os.path.join(root, ".claude-plugin/marketplace.json")))
    mv = [pl.get("version") for pl in mp.get("plugins", []) if pl.get("version")]
    if any(v != pv for v in mv):
        errors.append(f"version mismatch: plugin.json {pv} vs marketplace.json {mv}")
    if f"## {pv}" not in read(os.path.join(root, "CHANGELOG.md")):
        errors.append(f"CHANGELOG.md has no '## {pv}' section")

    # hooks.json parses and every referenced script exists and is valid bash
    hooks = json.loads(read(os.path.join(root, "hooks/hooks.json")))
    cmds = [h["command"] for ev in hooks["hooks"].values() for g in ev for h in g["hooks"]]
    for c in cmds:
        for rel in re.findall(r"\$\{CLAUDE_PLUGIN_ROOT\}/([^\s\"']+)", c):
            p = os.path.join(root, rel)
            if not os.path.isfile(p):
                errors.append(f"hooks.json references missing {rel}")
            elif rel.endswith(".sh") and not os.stat(p).st_mode & stat.S_IXUSR:
                errors.append(f"{rel} is not executable")
    for dirpath in ("hooks", "scripts"):
        for fn in sorted(os.listdir(os.path.join(root, dirpath))):
            if fn.endswith(".sh"):
                r = subprocess.run(["bash", "-n", os.path.join(root, dirpath, fn)], capture_output=True, text=True)
                if r.returncode:
                    errors.append(f"{dirpath}/{fn}: {r.stderr.strip()}")
    r = subprocess.run(["bash", "-n", os.path.join(root, "install.sh")], capture_output=True, text=True)
    if r.returncode:
        errors.append(f"install.sh: {r.stderr.strip()}")

    # skill + commands frontmatter
    for p in ["skills/expert-workflow/SKILL.md"] + [os.path.join("commands", f) for f in sorted(os.listdir(os.path.join(root, "commands")))]:
        m = FRONT.match(read(os.path.join(root, p)))
        if not m or not re.search(r"^description:", m.group(1), re.M):
            errors.append(f"{p}: missing frontmatter description")

    # policy drift
    for p in POLICY_FILES:
        t = read(os.path.join(root, p)).lower()
        for term in POLICY_TERMS:
            if term.lower() not in t:
                errors.append(f"{p} no longer mentions {term!r} (policy copies drifted)")

    if errors:
        print("\n".join("FAIL " + e for e in errors)); sys.exit(1)
    print("ok")


main()
