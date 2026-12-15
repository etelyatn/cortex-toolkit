#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

python_bin() {
  if command -v python >/dev/null 2>&1; then
    echo "python"
    return 0
  fi
  if command -v python3 >/dev/null 2>&1; then
    echo "python3"
    return 0
  fi
  fail "python or python3 is required"
}

PYTHON_BIN=$(python_bin)

"$PYTHON_BIN" - "$ROOT_DIR" <<'PY'
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])

# Plugin
plugin_path = root / ".opencode" / "plugins" / "cortex.js"
if not plugin_path.exists():
    raise SystemExit(f"missing OpenCode plugin: {plugin_path}")
plugin = plugin_path.read_text(encoding="utf-8")
if not ('from "@opencode/plugin"' in plugin or "from '@opencode/plugin'" in plugin):
    raise SystemExit("plugin must import from @opencode/plugin")
if "export default Plugin.define(" not in plugin:
    raise SystemExit("plugin must export a default Plugin.define() (OpenCode V2)")
if "export const CortexPlugin" in plugin:
    raise SystemExit("plugin must not use the OpenCode V1 export shape")
if "config.skills.paths" in plugin:
    raise SystemExit("plugin must not use the OpenCode V1 config hook")
def needs(token):
    if token not in plugin:
        raise SystemExit(f"plugin must use {token!r}")

needs("ctx.skill.transform")
needs("ctx.session.get({ sessionID")
if 'ctx.session.hook("context"' not in plugin and "ctx.session.hook('context'" not in plugin:
    raise SystemExit("plugin must register the context session hook")
if 'ctx.session.hook("compaction"' not in plugin and "ctx.session.hook('compaction'" not in plugin:
    raise SystemExit("plugin must register the compaction session hook")
if "`bash`" in plugin:
    raise SystemExit("plugin tool mapping must name the V2 shell tool, not bash")

# Root package.json
package_path = root / "package.json"
if not package_path.exists():
    raise SystemExit(f"missing root package.json: {package_path}")
pkg = json.loads(package_path.read_text(encoding="utf-8"))
if pkg.get("type") != "module":
    raise SystemExit("package.json type must be module")
exports = pkg.get("exports") or {}
if exports.get(".") != "./.opencode/plugins/cortex.js":
    raise SystemExit("package.json exports must point at the OpenCode plugin")
if "main" in pkg:
    raise SystemExit("package.json must not declare a V1 main entry")

codex_manifest = json.loads((root / ".codex-plugin" / "plugin.json").read_text(encoding="utf-8"))
codex_version = codex_manifest.get("version", "")
if pkg.get("version") != codex_version:
    raise SystemExit("package.json version must match .codex-plugin/plugin.json")
cursor_manifest = json.loads((root / ".cursor-plugin" / "plugin.json").read_text(encoding="utf-8"))
if cursor_manifest.get("version") != codex_version:
    raise SystemExit("cursor plugin version must match codex plugin version")

# No agents ship with the toolkit — skills are the only mechanism. Guard against
# accidental re-introduction of agent definition files or wrapper generation.
if (root / "agents").exists():
    raise SystemExit("agents/ must not exist — toolkit is skills-only")
if (root / ".opencode" / "agents").exists():
    raise SystemExit(".opencode/agents must not exist — toolkit is skills-only")
if (root / "scripts" / "generate-opencode-agents.sh").exists():
    raise SystemExit("generate-opencode-agents.sh must not exist — toolkit is skills-only")

# Banned-pattern compliance across skills (neutral harness: no agent/tool dispatch).
# Strip known-good toolkit references first — the git URL, the "./cortex-toolkit"
# vendored-plugin path and the in-repo "resources/mcp-tool-reference.md" path
# legitimately contain "/cortex-" or "/mcp".
BANNED = ("subagent_type", "AskUserQuestion", "Skill tool", "Task tool", "max_turns", "/cortex-", "/mcp")
LEGIT_TOOLKIT_REFERENCES = (
    "https://github.com/etelyatn/cortex-toolkit.git",
    '"./cortex-toolkit"',
    "resources/mcp-tool-reference.md",
)
for skill in sorted((root / "skills").glob("*/SKILL.md")):
    raw = skill.read_text(encoding="utf-8")
    text = raw.split("---", 2)[2] if raw.startswith("---") else raw
    for legit in LEGIT_TOOLKIT_REFERENCES:
        text = text.replace(legit, "")
    for banned in BANNED:
        if banned in text:
            raise SystemExit(f"skill {skill.parent.name} contains banned pattern {banned!r}")

# Skills must reference only existing resources/ guides (no dangling agent-era paths)
resources = {p.stem for p in (root / "resources").glob("*.md")}
for skill in sorted((root / "skills").glob("*/SKILL.md")):
    raw = skill.read_text(encoding="utf-8")
    for m in re.finditer(r"resources/([\w-]+)\.md", raw):
        if m.group(1) not in resources:
            raise SystemExit(f"skill {skill.parent.name} references missing resource {m.group(1)}")

# Resources are reference guides, not agent definitions — no agent-identity or
# agent-dispatch language. Skill invocation syntax (e.g. `/cortex-bp-migrate`)
# is legitimate in resources, so only agent-specific patterns are banned.
RESOURCE_BANNED = ("subagent_type", "AskUserQuestion", "Skill tool", "Task tool", "max_turns", "This agent", "phase agents")
for res in sorted((root / "resources").glob("*.md")):
    text = res.read_text(encoding="utf-8")
    for banned in RESOURCE_BANNED:
        if banned in text:
            raise SystemExit(f"resource {res.name} contains agent-language pattern {banned!r}")

# Docs + README
if not (root / ".opencode" / "INSTALL.md").exists():
    raise SystemExit("missing .opencode/INSTALL.md")
if not (root / "docs" / "opencode-setup.md").exists():
    raise SystemExit("missing docs/opencode-setup.md")
readme = (root / "README.md").read_text(encoding="utf-8")
if "OpenCode" not in readme:
    raise SystemExit("README must mention OpenCode")
if "plugins" not in readme:
    raise SystemExit("README must document the OpenCode V2 plugins key")
if "## Agents" in readme:
    raise SystemExit("README must not contain an Agents section")

# Bootstrap handshake: README must lead users with the fetch-instructions prompt, and
# INSTALL.md must present the git-backed plugin spec as the install mechanism BEFORE
# instructing the user to run cortex-setup (which only works after the plugin is installed).
HANDSHAKE = "Fetch and follow instructions from https://raw.githubusercontent.com/etelyatn/cortex-toolkit/main/.opencode/INSTALL.md"
if HANDSHAKE not in readme:
    raise SystemExit("README must contain the OpenCode install handshake prompt")
install_md = (root / ".opencode" / "INSTALL.md").read_text(encoding="utf-8")
GIT_SPEC = "cortex-toolkit@git+https://github.com/etelyatn/cortex-toolkit.git"
RUN_SETUP = "run `cortex-setup`"
if GIT_SPEC not in install_md:
    raise SystemExit("INSTALL.md must contain the git-backed plugin spec")
if RUN_SETUP not in install_md.lower():
    raise SystemExit("INSTALL.md must instruct running cortex-setup")
if install_md.lower().find(RUN_SETUP) < install_md.find(GIT_SPEC):
    raise SystemExit("INSTALL.md must present the git-backed install before instructing cortex-setup")
if '"plugins"' not in install_md:
    raise SystemExit("INSTALL.md must use the OpenCode V2 plugins key")
if re.search(r'"plugin"\s*:', install_md):
    raise SystemExit("INSTALL.md must not use the ignored OpenCode V1 plugin key")
if "opencode api get /api/skill" not in install_md:
    raise SystemExit("INSTALL.md must include a skill-registration verification command")
setup_skill = (root / "skills" / "cortex-setup" / "SKILL.md").read_text(encoding="utf-8")
if "`plugins` array entry" not in setup_skill:
    raise SystemExit("cortex-setup must write the OpenCode V2 plugins array")
if "`plugin` array entry" in setup_skill:
    raise SystemExit("cortex-setup must not write the ignored OpenCode V1 plugin array")
opencode_setup = (root / "docs" / "opencode-setup.md").read_text(encoding="utf-8")
if "plugins" not in opencode_setup:
    raise SystemExit("docs/opencode-setup.md must document the V2 plugins key")

print("opencode plugin tests passed")
PY
