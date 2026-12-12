# Cortex Toolkit — OpenCode Setup

See `.opencode/INSTALL.md` for installation instructions. Requires OpenCode 2.x.

## Install
Tell OpenCode: "Fetch and follow instructions from https://raw.githubusercontent.com/etelyatn/cortex-toolkit/main/.opencode/INSTALL.md"

This adds the toolkit to the OpenCode `plugins` array (project or global config). Then run `cortex-setup`
and select OpenCode to configure the project.

## How Skills Are Discovered
OpenCode loads the plugin through the package `exports` entry (`.opencode/plugins/cortex.js`). The plugin
registers every `skills/*/SKILL.md` file through OpenCode's skill registry at setup, so all `cortex-*` skills
appear in the native `skill` tool.

The plugin registers skills unconditionally, but injects session context only when
`hooks.session_context: true` is set in `.cortex/config.yaml`. It uses the OpenCode V2 session `context` and
`compaction` hooks; the injected block is not persisted to history. The PreToolUse editor guard is not
implemented for OpenCode (V2 has `tool.execute.before`, but the toolkit does not register it); OpenCode
ignores `hooks.editor_guard`.

## Verify
- `opencode api get /api/skill` lists `cortex-setup` and the domain skills.
- `opencode plugin list` shows `cortex-toolkit` as active, not failed.

## Limitations
- No inline editor guard: if a `cortex_mcp_*` call fails with a connection error, load the
  `cortex-setup` skill to diagnose and `cortex-editor` to start the editor.
- A package install may finish in the background; if the first verification is empty, reload OpenCode and
  check again.

## Troubleshooting
- Skills not found: confirm the config uses `plugins` (plural), re-run `opencode api get /api/skill`, and
  check `opencode plugin list` for a failed entry. Keep one entry per plugin across config files; the old
  `plugin` key may be normalized, so keeping both forms loads the plugin twice (duplicate ID).
- MCP not connecting: ensure `cortex_mcp` is configured and the editor is running.
