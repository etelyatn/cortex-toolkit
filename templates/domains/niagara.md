# Niagara Domain Context

<!-- Niagara system/emitter inspection and guarded authoring conventions for CortexNiagara -->

## What CortexNiagara Does

`CortexNiagara` exposes the `niagara` MCP domain (`niagara_cmd`) for inspecting Niagara
systems — emitters, the four script stacks, module input values, user parameters, compile
diagnostics and live component overrides — and for creating and editing them: create from a
template, add emitters, add modules with inputs, set module input and user parameter values,
compile with diagnostics, and drive live component parameters without recompiling. It does
not author renderers, emitter versions, stateless emitter stacks, simulation stages or
event stacks, and it does not spawn actors (Level/Editor own that).

## Commands

| Command | Purpose |
|---------|---------|
| `niagara.list_systems` | List Niagara system assets (`path_filter`, `query`, `limit`) |
| `niagara.get_system` | Summary: emitters, user parameters, bounds, last compile, fingerprint; `include: ["stacks"]` adds module stacks |
| `niagara.get_emitter` | One emitter's stacks/modules/inputs; `usage` filters one stack |
| `niagara.get_compile_state` | Last per-script compile result with events attributed to calling modules/pins; `requested` pending flag |
| `niagara.list_component_vars` | Component user parameter defaults, overrides and runtime values; `world` auto/pie/editor |
| `niagara.create_system` | Create an empty system or a copy of a template; `save` defaults to true |
| `niagara.add_emitter` | Add an emitter from a template (default `Minimal`) |
| `niagara.add_module` | Add a module to one of the four stacks with optional `after` and `inputs` |
| `niagara.set_module_input` | Set one local module input value through the engine writer |
| `niagara.set_user_parameter` | Set a user parameter default; never requests a compile |
| `niagara.compile` | Request a compile; `wait` defaults to true and returns diagnostics |
| `niagara.set_component_var` | Set a user parameter on a live component without recompiling |

## Conventions

- Read `niagara.get_system` first; pass its `fingerprint` as `expected_fingerprint` to `add_emitter`, `add_module`, `set_module_input` and `set_user_parameter`.
- The default `get_system` reply is a summary and omits stacks; pass `include: ["stacks"]` or call `get_emitter` when you need module/input details.
- Input names are script parameter names (e.g. `SpawnRate`), not rapid-iteration names.
- Supported value types: float, int32, bool, Vector2D/3/4, Position, LinearColor, Quat4f, enums.
  Linked/expression/data/dynamic inputs are refused (`INPUT_NOT_LOCAL`).
- `dry_run` never mutates, compiles, dirties, or saves.
- Structural writes ask the engine for a compile, which it can coalesce while another is
  outstanding; run `compile {wait:true}` after a batch instead of compiling per input.
- Re-read after every write; `STALE_PRECONDITION` means re-inspect before retrying.
- Spawning, screenshots and PIE control stay in `level_cmd` / `editor_cmd`.

## Project Notes

<!-- Record project-specific FX conventions here: system naming and folders under
     /Game/, emitter templates in use, user parameter naming, and which effects are safe
     to edit. Example:
     - /Game/FX/Systems/ — production systems; copy before editing
     - User.Color (LinearColor), User.Intensity (float) — shared effect parameters
-->

## Effects

<!-- List important systems and their purpose, for example:
     - /Game/FX/Systems/NS_Torch — looping flame; User.Intensity drives the light
     - /Game/FX/Systems/NS_Impact — one-shot burst; spawned by BP_Projectile on hit
-->
