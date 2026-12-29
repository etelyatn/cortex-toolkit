# Cortex Toolkit (legacy)

> **Legacy: no longer developed.** Its replacement is the wiki inside the
> [UnrealCortex](https://github.com/etelyatn/UnrealCortex) plugin: agents read it with
> `core_cmd(command="capabilities")`, and the pages are in
> [`docs/wiki/`](https://github.com/etelyatn/UnrealCortex/tree/main/docs/wiki).
> Do not add the Toolkit to new projects. The text below is kept for existing installs and may
> not match the current plugin.

AI-powered Unreal Engine development toolkit. Skills and domain knowledge for Claude Code, Codex, Cursor, and OpenCode — powered by UnrealCortex MCP.

## Platform Support

| Feature | Claude Code | Codex | Cursor | OpenCode |
|---------|-------------|-------|--------|----------|
| Skills (`skills/`) | ✅ | ✅ via Codex plugin | ✅ | ✅ via plugin |
| Hooks (`hooks/`) | ✅ opt-in, off by default | ✅ opt-in, off by default (requires trust) | ⚠️ opt-in, off by default | ✅ opt-in, off by default (via plugin) |
| MCP tools | ✅ | ✅ | ✅ | ✅ |

## Prerequisites

- **Unreal Engine 5.6+** with [UnrealCortex](https://github.com/etelyatn/UnrealCortex) plugin installed
- **Python 3.10+** with [uv](https://docs.astral.sh/uv/) (for the MCP server)
- **Claude Code**, **Codex**, **Cursor**, or **OpenCode**

## Installation

### Claude Code

```bash
claude plugin marketplace add etelyatn/cortex-toolkit
claude plugin install cortex-toolkit
```

Then open your project and run `/cortex-setup`. It initializes the project when needed, refreshes project memory/schema when requested, and guides you to the next useful action. If editor or MCP lifecycle work is needed, it routes you to `/cortex-editor`.

### Codex

See [`.codex/INSTALL.md`](.codex/INSTALL.md) for full instructions.

```bash
codex plugin marketplace add etelyatn/cortex-toolkit
codex plugin add cortex-toolkit@cortex-toolkit
```

Then restart Codex if it was already running.
Your Unreal project still needs a project-local `.mcp.json` pointing to the UnrealCortex MCP server.
Codex discovers the toolkit hooks automatically and asks you to trust them before they run. Hooks are opt-in and disabled by default, so trusted hooks do nothing until you enable `hooks.editor_guard` or `hooks.session_context` in `.cortex/config.yaml`.
Start with `cortex-setup` for onboarding, initialization, schema refresh, and next-step guidance.

### Cursor

See [`docs/cursor-setup.md`](docs/cursor-setup.md) for full instructions.

### OpenCode

Tell OpenCode:

```
Fetch and follow instructions from https://raw.githubusercontent.com/etelyatn/cortex-toolkit/main/.opencode/INSTALL.md
```

Requires OpenCode 2.x. This adds the toolkit to the OpenCode `plugins` array and registers the
`cortex-*` skills. The INSTALL.md quick start then walks you through `cortex-setup` (project setup and
onboarding), `cortex-editor` (editor connection), and the domain skills, and shows how to verify the
registration (`opencode api get /api/skill`). Full details: [`.opencode/INSTALL.md`](.opencode/INSTALL.md).

### Manual Setup

If you prefer not to use `/cortex-setup`, add the context block manually:

- **Claude Code:** Append [`templates/context-block.md`](templates/context-block.md) to your project's `CLAUDE.md`
- **Codex:** Append [`templates/context-block.md`](templates/context-block.md) to your project's `AGENTS.md`

Then create `.cortex/` manually following the structure in [Project Memory](#project-memory). Codex users can also install the packaged plugin and keep the same AGENTS.md context block for project-specific rules.

## Getting Started

1. Start with `/cortex-setup` (or `cortex-setup` in Codex) for onboarding, initialization, schema refresh, and next-step guidance.
2. Use `/cortex-editor` for editor lifecycle, MCP diagnostics, and explicit restarts.
3. Use `/cortex-build` only for compile/build requests.

## Agent Hooks (opt-in)

Cortex ships agent hooks, but they are **disabled by default**. A fresh
installation, or a project that has not opted in, performs no automatic
pre-tool checks, editor management, or session-context injection.

Enable them per project in `.cortex/config.yaml`:

```yaml
hooks:
  editor_guard: true      # PreToolUse: verify Cortex MCP readiness before cortex_mcp calls
  session_context: true   # SessionStart: inject .cortex context into the session
```

Both switches are independent and default to `false`. Per-machine overrides go
in `.cortex/config.local.yaml` (git-ignored) and win for the keys they define.

| Switch | Hook | Enabled behavior | Side effects |
|--------|------|------------------|--------------|
| `hooks.editor_guard` | `PreToolUse` (`mcp__cortex_mcp__.*`) | Probes the Cortex MCP endpoint before `cortex_mcp` calls | If the Unreal Editor is not running, launches it and waits up to ~180s; can remove stale port files and create startup locks; can block the call with exit code 2 |
| `hooks.session_context` | `SessionStart` (and the OpenCode plugin) | Prints `.cortex/context.md`, available domain contexts, and the config summary | Adds context to the session |

Scope: opt-in is **per project** (`<project>/.cortex/`). There is no global or
per-agent opt-in; hosts that cannot read the project config treat hooks as
disabled. When disabled, the hook wrappers exit immediately: they do not probe
ports, launch the Editor, create or remove lock/port files, inject context, or
require Python. Hook wrappers need Git Bash; when no bash is available they
no-op instead of blocking calls.

`cortex-editor` remains the explicit way to start or reconnect the Editor, and
connection failures from real MCP calls are still reported normally.

### Migration from auto-enabled hooks

Earlier toolkit versions ran these hooks automatically after install. After
upgrading, hooks stay off until you add the `hooks:` block above. If you relied
on automatic Editor startup or session-context injection, opt in explicitly;
otherwise start the Editor on demand with the `cortex-editor` skill.

## Skills

Skills are invoked with `/skill-name` in Claude Code. Each skill runs a focused workflow and keeps your conversation clean by running MCP tool sequences.

### Blueprint

| Skill | Description |
|-------|-------------|
| `/cortex-blueprint` | Create, modify, review, debug, or reparent Blueprints — structure, graphs, variables, functions, inheritance, and best practices |
| `/cortex-bp-migrate` | Migrate Blueprints to C++ in place (reparent, no rename swap); supports `--audit`, `--fast`, `--resume` |

Existing-asset **graph** changes — typed adapters and the bounded `replace_entry` /
`copy_subgraph` / `move_subgraph` / `prune_island` operations — follow one guarded workflow
(context → describe → preview → apply → readback, persistence only on explicit authority):
[`resources/typed-blueprint-authoring.md`](resources/typed-blueprint-authoring.md), with executable
intent fixtures in [`examples/typed-blueprint-authoring/`](examples/typed-blueprint-authoring/).
The removed legacy `nodes`/`connections` update batch is never a fallback.

### Data

| Skill | Description |
|-------|-------------|
| `/cortex-data` | Create, populate, or review DataTables, DataAssets, user-defined structs/enums, CurveTables, or StringTables — including balance and integrity checks |

### Level

| Skill | Description |
|-------|-------------|
| `/cortex-level` | Place, organize, or review actors in a level |

### Material

| Skill | Description |
|-------|-------------|
| `/cortex-material` | Create or review materials, instances, parameter collections, or material graphs |

### StateTree

| Skill | Description |
|-------|-------------|
| `/cortex-statetree` | Create, update, review, validate, or compile StateTree assets — structure, hierarchy, tags, and transitions |

### Animation

| Skill | Description |
|-------|-------------|
| `/cortex-animation` | Inspect skeletal animation assets and author guarded named notifies, curves, sections, sockets, object notifies, and notify states through capability-gated `anim_cmd` commands |

### Niagara

| Skill | Description |
|-------|-------------|
| `/cortex-niagara` | Inspect Niagara systems (emitters, stacks, module values, user parameters, compile diagnostics) and author them: create from a template, add emitters/modules, set module inputs and user parameter defaults, compile with wait, and drive live component parameters through `niagara_cmd` |

### QA

| Skill | Description |
|-------|-------------|
| `/cortex-qa` | Generate QA baselines, run scenario-driven gameplay QA, or start an interactive exploratory QA session |

### Replay

| Skill | Description |
|-------|-------------|
| `/cortex-replay` | List human-enabled CortexReplay recordings (length, recording date, coverage), replay one frame-exactly in editor PIE (after a hands-off countdown the human can turn off per recording), validate that it still replays faithfully, read why a run was interrupted, check its run status, or recover an uncertain replay start |

### Sequencer

| Skill | Description |
|-------|-------------|
| `/cortex-sequencer` | Create, read, edit, or preview Level Sequences: bindings, transform/float/bool/event/audio/camera-cut/sub-sequence/material/particle/animation tracks, sections, keys, event payloads, marked frames, playback and validation through `sequencer_cmd` |

### MetaSound

| Skill | Description |
|-------|-------------|
| `/cortex-metasound` | Create, read, or edit MetaSound Sources and Patches: graph inputs/outputs, oscillators and node classes, connections, input literals, structural compile diagnostics, and source audition through `metasound_cmd` |

### CustomizableObject

| Skill | Description |
|-------|-------------|
| `/cortex-customizable-object` | Create, inspect and edit Mutable CustomizableObjects and instances (create, parameters, state, update, bake) and guarded graphs (node discovery, add/link/move/remove nodes, properties, compile) through `customizable_object_cmd` |

### Automation

| Skill | Description |
|-------|-------------|
| `/cortex-automation` | List, run, poll and cancel Unreal automation tests through `automation_cmd`, with per-test errors, dirty-package provenance, retained run summaries and cached listing behavior |

### Navigation

| Skill | Description |
|-------|-------------|
| `/cortex-nav` | Read-only navigation queries through `nav_cmd`: nav data, agents and bounds volumes, point projection, paths, reachability and random navigable points in the editor or PIE world |

### AI

| Skill | Description |
|-------|-------------|
| `/cortex-ai` | Inspect, validate and author Behavior Trees, read and edit Blackboard keys, and read and author EQS queries through `ai_cmd`; writes are fingerprint-guarded with dry-run preview |

### Reflect

| Skill | Description |
|-------|-------------|
| `/cortex-reflect` | Assess blast radius before breaking changes, or analyze class architecture and cross-references |

### UMG

| Skill | Description |
|-------|-------------|
| `/cortex-umg` | Create or review UMG widgets, screens, or UI components |

### Core

| Skill | Description |
|-------|-------------|
| `/cortex-setup` | Set up Cortex for a project, get started, refresh schema, or ask what to do next |
| `/cortex-test` | Run Unreal C++ and Python MCP tests (dual-track test runner) |

### Operations

| Skill | Description |
|-------|-------------|
| `/cortex-build` | Build the Unreal project after modifying C++ source files |
| `/cortex-editor` | Start, check, reconnect, or restart the Unreal Editor and MCP connection; editor/PIE utilities, including trusted Python and CVar diagnostics, go through `editor_cmd` |

## Project Memory

Cortex Toolkit reads project-specific knowledge from `.cortex/`:

```
.cortex/
├── config.yaml          # Engine path, active domains, doc references
├── config.local.yaml    # Optional per-machine overrides (git-ignored)
├── context.md           # Project-specific conventions (read every session)
├── domains/             # Domain-specific knowledge files
│   ├── blueprints.md
│   ├── data.md
│   ├── level.md
│   ├── material.md
│   ├── statetree.md
│   ├── qa.md
│   ├── umg.md
│   ├── anim.md
│   ├── niagara.md
│   ├── replay.md
│   ├── sequencer.md
│   ├── metasound.md
│   ├── customizable-object.md
│   ├── automation.md
│   ├── nav.md
│   └── ai.md
└── schema/              # LLM-readable project snapshots
    ├── _catalog.md      # Index of all schema files
    └── ...
```

Check `.cortex/config.yaml` into version control for shared defaults. Put machine-specific values such as a local Unreal Engine source-build path in `.cortex/config.local.yaml`; toolkit loaders merge it over the shared config when present.

`config.local.yaml` uses the same shape as `config.yaml`. Dictionaries merge recursively, while lists and scalar values replace the shared value. Keep `config.local.yaml` out of version control; use it for fields that differ per workstation, especially `engine.path`. If no effective `engine.path` is configured, editor helpers fall back to `UE_PATH`.

Fill the domain files with your project's specifics. The AI uses this context to work without repeated questions. Run `/cortex-setup` and ask it to refresh the schema to regenerate snapshots from live editor data.

## Migration from v0.1.x

If you were using the old multi-plugin structure (8 separate plugins like `cortex-core`, `cortex-data`, etc.):

1. Uninstall all individual domain plugins: `claude plugin uninstall cortex-core` (repeat for each)
2. Add the marketplace and install the unified plugin: `claude plugin marketplace add etelyatn/cortex-toolkit && claude plugin install cortex-toolkit`

## Development

This toolkit was restructured from 8 separate plugins into a single unified plugin. For architecture decisions and rationale, see the [design doc](https://github.com/etelyatn/CortexSandbox/blob/main/docs/plans/2026-03-01-cortex-toolkit-unified-design.md).

## License

MIT
