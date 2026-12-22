# MCP Architecture Reference

How UnrealCortex connects AI coding agents to the Unreal Editor.

## Architecture

```
AI Agent → MCP Server (Python) → TCP → CortexCore (C++ UE Plugin) → Unreal Editor
```

## TCP Protocol

- **Transport:** Line-delimited JSON over TCP
- **Address:** `127.0.0.1:{port}`
- **Port discovery:** Read from `Saved/CortexPort-{PID}.txt` (written by CortexCore on startup)
- **Default port:** 8742, auto-increments if busy (supports multiple editors)

Commands are namespaced: `{domain}.{command}`

```json
{"command": "data.list_datatables", "params": {"path_filter": "/Game/Data"}}
```

Built-in commands (no namespace): `get_status`, `get_capabilities`

The Python router adds **Python-only** `detail` (`names` default / `full`) and `domain` parameters to `get_capabilities`. They are validated and stripped before the native call — the native command receives neither. `detail=names` (the default) lists each domain's commands as bare name strings; `domain=<name>` narrows either view to one registered domain. Ask for `detail=full, domain=<name>` (or use `get_operation_schema` / `profile_operation_schema`) when you need descriptions and per-command parameter signatures.

`core_cmd capabilities` is the compact command index over the same document: one entry per command
with its required params. Use it to answer "what can Cortex do here, and which inputs must I have
ready?" in one call; `domain` scopes it and `format:"text"` (json is the default) returns the
minimum-token one-line-per-command map. With `domain`, JSON adds static `notes` and text embeds the
same notes under `# notes`; notes carry workflow guidance and composite specs and work from live,
Saved cache or fallback. Full-index text command lines are unindented and include a domain-notes
pointer header. Optional params and exact contracts stay in `core.get_operation_schema`. When the
editor is not connected it reads the Saved capabilities cache (or the generated fallback) and
reports `source` / `editor_available:false`, so the map is readable but the listed commands cannot
run until the editor reconnects. The text form is also exposed as the `cortex://capabilities` MCP
resource for clients that cache it; a narrowed `CORTEX_TOOLSET` does not register the resource.

Router descriptions are fixed summaries independent of capabilities; each non-core router points
to `core_cmd capabilities` for its domain and leaves command names, required params, workflow
notes and composite specs on demand (`core_cmd` defines the full discovery call and envelope).
`CORTEX_TOOLSET` presets are domain-owned: `blueprint`, `data`, `fx`, `level` and `ui` expose
only tools owned by their selected domains plus `core_cmd`; `all` is the only preset that can
expose optional `gen`/`anim`/`replay` domains.

## MCP Server

- **Location:** `Plugins/UnrealCortex/MCP/src/cortex_mcp/`
- **Tools:** explicit registration from `Plugins/UnrealCortex/MCP/src/cortex_mcp/tools/`
- **Optional domains:** `gen`, `anim` and `replay` are not `CORE_DOMAINS`; `sequencer`, `niagara`, `metasound`, `mvvm`, `customizable_object`, `automation`, `nav` and `ai` are core domains. Optional router tools are
  registered only when the persisted capabilities cache (or live `get_capabilities`) proves the
  editor exposes them; without that proof the tool is absent, and its command signatures never
  imply the domain is registered.
- **Run:** `uv run --directory Plugins/UnrealCortex/MCP cortex-mcp`
- **Config:** `.mcp.json` in project root

## Connection Guard (PreToolUse Hook)

The `cortex-core` plugin includes a PreToolUse hook that gates every `cortex_mcp` tool call, ensuring the editor and CortexCore TCP server are ready before any MCP command executes. The guard is **disabled by default** and runs only when `hooks.editor_guard: true` is set in `.cortex/config.yaml` (or a per-machine override in `.cortex/config.local.yaml`); when disabled it exits immediately without probing or launching the editor.

**Fast path (~50ms):** Port file exists + TCP socket responds → hook exits silently, no delay.

**Auto-start path:** If the editor is not running, the hook:
1. Acquires a lock file to prevent parallel startup races (Claude batches MCP calls)
2. Resolves the engine path from the effective Cortex config (`.cortex/config.yaml` plus optional `.cortex/config.local.yaml`), falling back to `UE_PATH` only if project config has no `engine.path`
3. Launches the editor with `-nosplash -nopause -AutoDeclinePackageRecovery`
4. Two-phase polls for up to 180s (silent wait → process-alive checks)
5. Exits 0 once `CortexPort-{PID}.txt` is written and TCP responds

**Failure path:** If the editor cannot be started or times out, the hook exits with code 2 and directs the agent to present options to the user (start manually, fix config, or abort).

## Port Re-discovery

The MCP TCP client automatically re-reads `Saved/CortexPort-{PID}.txt` on reconnect. If the editor restarts on a different port (e.g., another editor instance was already using the default), the client picks up the new port without requiring a manual restart.

## Caching

MCP tools implement intelligent caching:
- Schema/structure data: 30 min TTL
- List operations: 5 min TTL
- Dynamic data: 2 min TTL
- Write operations: auto-invalidate related caches
- Manual: `refresh_cache` clears everything

## MCP Benchmark Testing

Three-layer integration testing covers both live editor-backed validation and Python-side tool tests. Layers 1 and 3 require a running editor; Layer 2 now includes a live editor-backed StateTree scenario plus separate mocked StateTree composite coverage.

StateTree coverage:
- Router domain: `statetree_cmd`
- Composite: `statetree_compose`
- Coverage:
  - live FastMCP scenario for StateTree create/inspect/validate/compile flow
  - mocked Python composite wrapper/registration and command translation for StateTree update flows

| Layer | File(s) | What It Tests |
|-------|---------|---------------|
| 1: TCP E2E | `test_e2e.py`, `test_level_e2e.py`, `test_editor_e2e.py`, `test_class_defaults.py`, `test_material_composites_e2e.py` | Direct TCP commands per domain (CRUD + error cases) |
| 2: MCP Scenarios | `test_mcp_scenarios.py`, `test_blueprint_composites.py`, `test_material_composites.py`, `test_umg_composites.py`, `test_statetree_composites.py` | Cross-domain workflows via FastMCP client, including live StateTree structure coverage; `test_statetree_composites.py` separately covers mocked wrapper registration and translation |
| 3: Claude Skill | `/mcp-benchmark` | AI-driven real-world validation with timing |

Tests live in `Plugins/UnrealCortex/MCP/tests/`. Run with:

```bash
# Layer 1 — all TCP E2E tests
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_e2e.py tests/test_level_e2e.py tests/test_editor_e2e.py -v

# Layer 2 — cross-domain scenarios
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_mcp_scenarios.py -v

# StateTree composites
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_statetree_composites.py -v

# Layer 3 — Claude Code skill
/mcp-benchmark
```

See `resources/testing-guide.md` for comprehensive test file map and pytest markers.
