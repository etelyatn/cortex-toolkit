#!/usr/bin/env bash
# Regression tests for the OpenCode V2 plugin (issue #121): skill registration,
# the opt-in session-context gate, and compaction context.
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PLUGIN="$ROOT_DIR/.opencode/plugins/cortex.js"

fail() { echo "FAIL: $*" >&2; exit 1; }
assert_contains() {
  case "$2" in
    *"$1"*) ;;
    *) fail "$3: expected to contain '$1', got '$2'" ;;
  esac
}
assert_not_contains() {
  case "$2" in
    *"$1"*) fail "$3: expected NOT to contain '$1', got '$2'" ;;
  esac
}

command -v node >/dev/null 2>&1 || fail "node is required for OpenCode plugin tests"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# The OpenCode server provides @opencode/plugin to loaded plugins. Local plugin
# directories have no node_modules, so the probe supplies a minimal stub.
mkdir -p "$WORK/node_modules/@opencode/plugin"
cat > "$WORK/node_modules/@opencode/plugin/package.json" <<'JSON'
{"name":"@opencode/plugin","version":"0.0.0","type":"module","exports":{".":"./index.js"}}
JSON
cat > "$WORK/node_modules/@opencode/plugin/index.js" <<'JS'
export const Plugin = { define: (plugin) => plugin };
JS

PLUGIN_ROOT="$WORK/plugin-root"
mkdir -p "$PLUGIN_ROOT/.opencode/plugins" "$PLUGIN_ROOT/skills/cortex-demo"
cp "$PLUGIN" "$PLUGIN_ROOT/.opencode/plugins/cortex.js"
cat > "$PLUGIN_ROOT/skills/cortex-demo/SKILL.md" <<'MD'
---
name: Cortex Demo
description: Demo skill for the OpenCode plugin probe
---

# Cortex Demo body

Probe only.
MD
# The shipped skills are checked out CRLF on Windows; keep that branch covered.
mkdir -p "$PLUGIN_ROOT/skills/cortex-crlf"
printf -- '---\r\nname: Cortex CRLF\r\ndescription: CRLF skill for the OpenCode plugin probe\r\n---\r\n\r\n# Cortex CRLF body\r\n' > "$PLUGIN_ROOT/skills/cortex-crlf/SKILL.md"

PROJECT="$WORK/project"
mkdir -p "$PROJECT/.cortex/domains"
cat > "$PROJECT/.cortex/context.md" <<'MD'
# Team conventions
Always use rtk.
MD
cat > "$PROJECT/.cortex/domains/blueprints.md" <<'MD'
# Blueprints
Domain context.
MD

cat > "$WORK/probe.mjs" <<'JS'
import { pathToFileURL } from 'node:url';

const [pluginPath, projectDir] = process.argv.slice(2);
const mod = await import(pathToFileURL(pluginPath).href);
const plugin = mod.default;
if (!plugin || typeof plugin.setup !== 'function') {
  throw new Error('plugin must export a V2 Plugin.define default with setup()');
}
if (plugin.id !== 'cortex-toolkit') {
  throw new Error('expected plugin id cortex-toolkit, got ' + plugin.id);
}

const skills = new Map();
if (process.env.PRESEED === '1') {
  skills.set('cortex-demo', { id: 'cortex-demo', name: 'User Demo', path: '/user/SKILL.md', content: 'user' });
}
const hooks = new Map();
const ctx = {
  // Deliberately wrong: context must come from the session, not the plugin location.
  location: { directory: '/nonexistent/plugin-location' },
  skill: {
    transform: async (cb) => cb({
      list: () => [...skills.values()],
      get: (id) => skills.get(id),
      add: (skill) => skills.set(skill.id, skill),
      update: () => {},
      remove: (id) => skills.delete(id),
    }),
    reload: async () => {},
  },
  session: {
    get: async ({ sessionID }) => {
      if (sessionID === 'missing') throw new Error('session not found');
      return { location: { directory: projectDir } };
    },
    hook: async (name, cb) => {
      hooks.set(name, cb);
      return { dispose: async () => {} };
    },
  },
};

await plugin.setup(ctx);
console.log('SKILLS:' + JSON.stringify([...skills.values()]));
console.log('HOOKS:' + JSON.stringify([...hooks.keys()]));

for (const name of ['context', 'compaction']) {
  if (!hooks.has(name)) throw new Error('plugin must register the ' + name + ' session hook');
}

const contextEvent = { sessionID: 's1', system: [], messages: [] };
await hooks.get('context')(contextEvent);
console.log('CONTEXT:' + JSON.stringify(contextEvent.system));

const compactEvent = { sessionID: 's1', system: [], messages: [] };
await hooks.get('compaction')(compactEvent);
console.log('COMPACT:' + JSON.stringify(compactEvent.system));

const missingEvent = { sessionID: 'missing', system: [], messages: [] };
await hooks.get('context')(missingEvent);
console.log('MISSING:' + JSON.stringify(missingEvent.system));

const againEvent = {
  sessionID: 's1',
  system: [{ type: 'text', text: '# Cortex Project Context\nexisting' }],
  messages: [],
};
await hooks.get('context')(againEvent);
console.log('AGAIN:' + JSON.stringify(againEvent.system));
JS

run_probe() {
  ( cd "$PROJECT" && node "$WORK/probe.mjs" "$PLUGIN_ROOT/.opencode/plugins/cortex.js" "$PROJECT" )
}

# --- default off -----------------------------------------------------------
OUT=$(run_probe)
assert_contains "HOOKS:" "$OUT" "probe ran"
SKILLS_LINE=$(printf '%s\n' "$OUT" | grep '^SKILLS:')
assert_contains '"id":"cortex-demo"' "$SKILLS_LINE" "plugin registers toolkit skills"
assert_contains '"name":"Cortex Demo"' "$SKILLS_LINE" "skill keeps its frontmatter name"
assert_contains '"description":"Demo skill for the OpenCode plugin probe"' "$SKILLS_LINE" "skill keeps its description"
assert_contains 'SKILL.md' "$SKILLS_LINE" "skill path points at SKILL.md"
assert_contains '# Cortex Demo body' "$SKILLS_LINE" "skill content is the body"
assert_not_contains '"content":"---' "$SKILLS_LINE" "skill content excludes frontmatter"
assert_contains '"id":"cortex-crlf"' "$SKILLS_LINE" "plugin registers a CRLF skill"
assert_contains '"name":"Cortex CRLF"' "$SKILLS_LINE" "CRLF frontmatter name is parsed"
assert_contains '"description":"CRLF skill for the OpenCode plugin probe"' "$SKILLS_LINE" "CRLF description is parsed"
assert_contains '# Cortex CRLF body' "$SKILLS_LINE" "CRLF skill content is the body"
assert_contains 'CONTEXT:[]' "$OUT" "default-off plugin must not inject session context"
assert_contains 'COMPACT:[]' "$OUT" "default-off plugin must not inject compaction context"
assert_contains 'MISSING:[]' "$OUT" "unresolvable session must not inject context"

# --- opt-in ----------------------------------------------------------------
cat > "$PROJECT/.cortex/config.yaml" <<'YAML'
hooks:
  session_context: true
YAML
OUT=$(run_probe)
assert_contains "CONTEXT:[{\"type\":\"text\"" "$OUT" "opt-in plugin injects session context"
assert_contains '# Cortex Project Context' "$OUT" "session context carries the marker"
assert_contains 'Always use rtk.' "$OUT" "session context includes context.md"
assert_contains '.cortex/domains/blueprints.md' "$OUT" "session context lists domain files"
assert_contains '## OpenCode Tool Mapping' "$OUT" "session context includes the tool mapping"
assert_contains 'Run a shell command -> `shell`' "$OUT" "tool mapping names the V2 shell tool"
assert_not_contains 'Run a shell command -> `bash`' "$OUT" "tool mapping must not name the V1 bash tool"
assert_contains 'COMPACT:[{"type":"text"' "$OUT" "opt-in plugin injects compaction context"
assert_not_contains '## OpenCode Tool Mapping' "$(printf '%s\n' "$OUT" | grep '^COMPACT:')" "compaction context excludes the tool mapping"
AGAIN_LINE=$(printf '%s\n' "$OUT" | grep '^AGAIN:')
assert_contains 'AGAIN:[{"type":"text"' "$OUT" "marker dedup probe ran"
assert_not_contains '## OpenCode Tool Mapping' "$AGAIN_LINE" "existing marker must not be re-injected"
assert_not_contains 'always use rtk' "$(printf '%s' "$AGAIN_LINE" | tr 'A-Z' 'a-z')" "existing marker must not duplicate context.md"

# --- local override wins ---------------------------------------------------
cat > "$PROJECT/.cortex/config.local.yaml" <<'YAML'
hooks:
  session_context: false
YAML
OUT=$(run_probe)
assert_contains 'CONTEXT:[]' "$OUT" "config.local.yaml false must disable injection"

# An empty local value still shadows config.yaml and means disabled.
cat > "$PROJECT/.cortex/config.local.yaml" <<'YAML'
hooks:
  session_context:
YAML
OUT=$(run_probe)
assert_contains 'CONTEXT:[]' "$OUT" "empty config.local.yaml value must shadow config.yaml"

# A whitespace-only local value (no comment) still counts as present/disabled.
printf 'hooks:\n  session_context:%s\n' '   ' > "$PROJECT/.cortex/config.local.yaml"
OUT=$(run_probe)
assert_contains 'CONTEXT:[]' "$OUT" "whitespace-only config.local.yaml value must shadow config.yaml"

rm -f "$PROJECT/.cortex/config.local.yaml"
cat > "$PROJECT/.cortex/config.yaml" <<'YAML'
hooks:
  editor_guard: true
YAML
OUT=$(run_probe)
assert_contains 'CONTEXT:[]' "$OUT" "editor_guard must not enable session context"

# --- unreadable config degrades to disabled, never throws ------------------
rm -f "$PROJECT/.cortex/config.yaml"
mkdir "$PROJECT/.cortex/config.yaml"
OUT=$(run_probe) || fail "probe must not throw when config.yaml cannot be read"
assert_contains 'CONTEXT:[]' "$OUT" "unreadable config must degrade to disabled"
assert_contains 'COMPACT:[]' "$OUT" "unreadable config must not push compaction context"
rmdir "$PROJECT/.cortex/config.yaml"

# --- duplicate skills are left to the user's source ------------------------
cat > "$PROJECT/.cortex/config.yaml" <<'YAML'
hooks:
  session_context: true
YAML
OUT=$(PRESEED=1 run_probe)
assert_contains '"name":"User Demo"' "$OUT" "existing skill ID must not be overwritten"

echo "opencode hook opt-in tests passed"
