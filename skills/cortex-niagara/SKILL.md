---
name: cortex-niagara
description: Use when inspecting Niagara systems (emitters, stacks, module input values, user parameters, compile diagnostics) or creating and editing them — create a system from a template, add emitters/modules, set module inputs and user parameter defaults, compile with diagnostics, or drive user parameters on a live component without recompiling — through the capability-gated `niagara_cmd` router.
---

# Cortex Niagara

Work with Unreal Niagara systems through the `niagara` MCP domain.

## Before Using Tools

1. Read `.cortex/domains/niagara.md` if present.
2. Prefer `niagara_cmd(command="...", params={...})` and use exact command names from live capabilities.
3. Inspect first: `get_system` or `get_emitter` return the shared Cortex `fingerprint`. Pass it as `expected_fingerprint` to every mutation.

## Supported Surface

Inspection (never requests a compile or restarts a live instance):

- `list_systems` — `path_filter`, `query`, `limit`
- `get_system` — emitters with version/mode/sim target and per-script compile status, the four stacks with modules and input values, user parameters with defaults, fixed bounds, warmup, effect type, last compile summary; limits `emitter_limit`, `module_limit`, `input_limit`, `param_limit`
- `get_emitter` — one emitter's stacks/modules/inputs; `usage` filters one stack (`emitter_spawn`, `emitter_update`, `particle_spawn`, `particle_update`)
- `get_compile_state` — per-script last compile status and compile events attributed to the calling module chain and pin; `requested` is a pending recompile
- `list_component_vars` — component user parameters: declared default, authored override and runtime value; `world` is `auto` (default), `pie` or `editor`

Guarded authoring:

- `create_system` — empty or a copy of `template`; `save` defaults to **true**
- `add_emitter` — emitter `template` (default `Minimal`)
- `add_module` — `usage`, module `source` (script path, module name, or short name), optional `after` anchor and `inputs`
- `set_module_input` — one **local** input value; linked/expression/data/dynamic inputs are refused
- `set_user_parameter` — user parameter default; never requests a compile
- `compile` — `wait:true` answers through a deferred poll with per-script diagnostics; `wait:false` returns `requested`
- `set_component_var` — set a user parameter on a live component; optional `restart` reinitializes it; never recompiles

Every mutation except `compile` requires `asset_path`, `expected_fingerprint`, and supports `dry_run` (`save` defaults to false on asset mutations).

## Workflow

1. `get_system {asset_path}` → emitters, stacks, `user_params`, `fingerprint`.
2. Preview: repeat the mutation with `dry_run:true`; the response lists the planned change and does not dirty or compile.
3. Apply with the same `expected_fingerprint`. Read the new `current_fingerprint`.
4. Re-read after every write. A `STALE_PRECONDITION` means another edit happened: re-inspect and replan; never reuse the old fingerprint.
5. After a structural batch, call `compile {asset_path, wait:true}` when diagnostics matter. Structural writes ask the engine for a compile, but it can skip the request while another compile is outstanding.

Input names are script parameter names (e.g. `SpawnRate`), not rapid-iteration names. Values are JSON, type-directed by the input's declared type: `false`/`0`/`0.0`/`[x,y]`/`[x,y,z]`/`[x,y,z,w]`/`[r,g,b,a]`. Unsupported or mismatched shapes are `UNSUPPORTED_VALUE_TYPE`/`INVALID_VALUE` with the input name.

## Compile Diagnostics

`get_compile_state` and `compile` return `status` (last applied result), `requested` (a newer compile is queued) and `events[]` with `severity`, `message`, `script`, `emitter`, `module`, `stack_path`, `pin_name` and `input`. `module` is the innermost calling module when the event's node is a called script; `stack_path` is the call chain. Read `has_errors`/`error_count` before claiming success, and use `compile {wait:true}` right after a structural edit so the reported state is not a previous compile.

## Runtime User Parameters

1. Spawn or find a `NiagaraActor` with the system assigned (`level_cmd`, `editor_cmd`).
2. `list_component_vars {actor, world:"pie"}` → `{name, type, default, override_set, override_value, current_value}`.
3. `set_component_var {actor, name:"User.Color", value:[0,1,0,1], world:"pie"}`. The response confirms `override_set:true`, the new `current_value` and `restarted:false`; no compile is requested. An editor-world write (no PIE) is one undoable level instance override.
4. Re-read to prove the running instance sees the value. Supported value types are float, int32, bool, Vector2D/3/4, Position, LinearColor, Quat and enums; array, name, data-interface and object parameters are refused with `UNSUPPORTED_VALUE_TYPE`.

## Guardrails

- Use `dry_run` before destructive or uncertain changes.
- Treat every write as an undoable editor edit: the engine context may request a compile and reinitialize live instances, exactly like editing in the editor.
- Do not invent renderer, emitter-version-merge, stateless-emitter, simulation-stage, event-stack or data-interface authoring. `get_system` reports stateless emitters with `mode:"stateless"` and no stacks; they are read-visible only.
- Spawning, actor placement and screenshots belong to `level_cmd`/`editor_cmd`.
- If a command is absent from live capabilities, report that Niagara support is unavailable in this editor session and recommend `/cortex-editor` to verify the connection.

## Verification

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& { Set-Location 'cli/Testing'; .\RunTests.ps1 'Cortex.Niagara+' }"
```

```bash
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_niagara_domain.py tests/test_capabilities.py -v
```
