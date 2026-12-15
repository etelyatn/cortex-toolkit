# Niagara Development

`niagara_cmd` inspects and authors Niagara systems. All examples use real command and
parameter names. Read `skills/cortex-niagara/SKILL.md` for routing and boundaries.

## Read model

`get_system {asset_path, include?, emitter_limit?, module_limit?, input_limit?, param_limit?}`
returns:

- `asset_path`, `package`, `fingerprint`, `num_emitters`
- `emitters[]`: `id` (GUID), `name`, `enabled`, `mode` (`standard`/`stateless`),
  `version{guid, major, minor}`, `sim_target` (`cpu`/`gpu`), `renderers[]` (renderer class names),
  and `stacks[]` only when `include` has `stacks` (the default summary omits stacks; pass
  `include: ["stacks"]` or use `get_emitter` for module/input details)
- `stacks[]`: `script` (engine stack name: `EmitterSpawnScript`, `EmitterUpdateScript`,
  `ParticleSpawnScript`, `ParticleUpdateScript`), `status` (that script's last compile status),
  `modules[]`
- `modules[]`: `name`, `enabled`, `set_parameters`, `script_path`, `inputs[]`
- `inputs[]`: `name`, `type`, `visible`, `editable`, `static_switch`, `mode`
  (`default`, `local`, `linked`, `expression`, `data`, `dynamic`, `unsupported`), `value` when
  local, `linked`/`linked_node_class` when linked
- `user_params[]`: `{name, type, default}`
- `bounds`: `{enabled, center[x,y,z], extent[x,y,z]}` (system fixed bounds); `warmup_time`;
  `effect_type` when set
- `compile`: `{status, is_compiling, is_stale, has_errors, has_warnings, error_count, warning_count, requested, scripts[]}`;
  each `scripts[]` entry has optional `emitter`, `script`, `status`
- `truncated` when any limit cut the result

`include` accepts `emitters`, `stacks`, `user_params`, `bounds`, `compile`. The default summary
selects `emitters`, `user_params`, `bounds`, `compile` and omits stacks; `stacks` is opt-in. Limits:
`emitter_limit` (50, max 200), `module_limit` (100, max 300), `input_limit` (64, max 200),
`param_limit` (200, max 500). If a response exceeds the MCP size budget, lower the relevant limits
or narrow `include` as named in the refusal.

`get_emitter {asset_path, emitter, usage?, module_limit?, input_limit?}` selects the emitter by
its `id` GUID, `id` name or handle `name` from `get_system` (there is no index selector) and
returns the same stack shape. `usage` filters one stack: `emitter_spawn`, `emitter_update`,
`particle_spawn` or `particle_update`.

`get_compile_state {asset_path, severity?, event_limit?}` returns the last applied compile:
`status`, `is_compiling`, `is_stale`, `has_errors`, `error_count`, `warning_count`,
`requested`, and `scripts[]`. Each script entry has `emitter` (absent for system scripts),
`script`, `status`, `error_summary` and `events[]`. Each event has `severity`, `message`,
`short_description`, `from_script_dependency`, `node_guid`, `pin_guid`, and — when resolved —
`module`, `stack_path`, `pin_name`, `input`. `module` is the innermost calling module when the
event's node is a called script; `input` is only set when the pin belongs to the module node
itself. `severity` is `error`, `warning` or `all`; `event_limit` defaults to 100 (max 500).

`list_component_vars {actor, component?, world?}` returns `actor`, `component`, `asset_path`,
`world`, `user_params[]` (`name`, `type`, `default`, `override_set`, `override_value` when set,
`current_value`) and `count`. With no `component`, the actor must have exactly one Niagara
component: zero reports `COMPONENT_NOT_FOUND`, several report `AMBIGUOUS_COMPONENT`. `world` is
`auto` (default), `pie` or `editor`.

## Fingerprint

`add_emitter`, `add_module`, `set_module_input` and `set_user_parameter` require
`expected_fingerprint` from a read; it must include `compiled_signature_crc`. The CRC covers
emitter handle identity and version, system and emitter graph change IDs, every script's
rapid-iteration parameters (names, types, bytes) and exposed user parameters (names, types,
values), combined with the shared package fingerprint. A missing or stale fingerprint fails with
`STALE_PRECONDITION` and returns `current_fingerprint`. Re-read and replan; never retry with a
stale fingerprint. Those four commands also support `dry_run` (no mutation, compile, dirty state
or save) and `save` (default false). `create_system` has no fingerprint or dry run and saves by
default; `set_component_var` targets an actor and has neither.

## Authoring

`create_system {asset_path, template?, save?}`: without `template` the system is empty; with one
it is a copy of that system asset (emitters, stacks and user parameters included). `save`
defaults to **true** and returns `saved_packages`.

`add_emitter {asset_path, template?, name?, expected_fingerprint, dry_run?, save?}`: `template`
accepts a full emitter asset path, a short name (`Fountain`, `SimpleSpriteBurst`, …), or an
engine template name resolved under `/Niagara/DefaultAssets/Templates/Emitters/`; the default is
`Minimal`. `name` overrides the handle name.

`add_module {asset_path, emitter, source, usage?, after?, enabled?, inputs?, expected_fingerprint,
dry_run?, save?}`: `usage` defaults to `emitter_update`; `source` accepts a module script path or
a module name/short name (`SpawnRate`, `AddVelocity`). `after` must name a module already in that
stack; a missing anchor fails before anything is written. `enabled` defaults to true. `inputs`
is a `{name: value}` map applied through the same writer as `set_module_input`. The module is
added before its inputs are written: if an `inputs` entry fails (missing input, non-local input,
verification), the error carries `details.changed:true`, `current_fingerprint` and
`applied_inputs`, and the module stays in the stack. Re-read and finish with `set_module_input`;
do not re-run `add_module`. `enabled:false` and `save` are not applied in that case; an
engine-context error can leave the module without these details, so always re-read after an
`add_module` error. A dry run checks input names and value shapes against the module schema but
cannot predict inputs the new module links by default.

`set_module_input {asset_path, emitter, module, input, value, expected_fingerprint, dry_run?,
save?}`: the module is found by name in the emitter's stacks; there is no `usage` parameter. Only
local inputs can be written. A linked/expression/data/dynamic input is `INPUT_NOT_LOCAL`; the
readback is verified and a mismatch is `VERIFICATION_FAILED`.

`set_user_parameter {asset_path, name, value, expected_fingerprint, dry_run?, save?}`: `name` may
be `User.Color` or `Color`; the description is preserved and no compile is requested.

## Input values

Names are script parameter names (`SpawnRate`), not rapid-iteration names
(`Constants.SpawnRate`). The value is validated against the input's declared
`FNiagaraTypeDefinition`:

| Type | JSON |
|---|---|
| float / int32 / bool | `1.5` / `3` / `true` |
| Vector2D / Vector2f | `[x, y]` |
| Vector / Vector3f / Position | `[x, y, z]` |
| Vector4 / Vector4f / LinearColor | `[x, y, z, w]` (LinearColor also accepts 3 numbers) |
| Quat4f | `[x, y, z, w]` |
| enum | authored entry name (`World`, `ENiagaraCoordinateSpace::World`) |

Unsupported structs, data interfaces and object values fail with
`UNSUPPORTED_VALUE_TYPE`; wrong shapes fail with the input name in the message. Arrays and
names are not supported either.

## Compile

`compile {asset_path, wait?, force?, timeout_seconds?, severity?, event_limit?}` requests a
compile. `wait` defaults to true: the command is deferred and returns when the compile completes,
with `requested`, `completed`, `timed_out`, `waited_seconds`, `status`, `is_compiling`,
`is_stale`, `has_errors`, `error_count`, `warning_count` and `scripts[]` (the
`get_compile_state` shape). The wait budget is `timeout_seconds` (default 60, max 600; a numeric
string is `INVALID_FIELD`). `force` requests a full recompile. `wait:false` answers immediately
with the last applied result. Neither form blocks the game-thread handler.

Structural writes (`add_emitter`, `add_module`, `set_module_input`) ask the engine context for a
compile, but the engine can coalesce the request while another compile is outstanding. Run
`compile {wait:true}` after a structural batch and treat `requested` as the source of truth.
`save:true` refuses `EDITOR_BUSY` if a compile is already outstanding, then writes the package;
the engine's `PreSave` only waits for a compile that is already requested.

## Runtime parameters

`set_component_var {actor, name, value, component?, world?, restart?}` writes the component's
parameter store directly through the type-directed setter, so it does not recompile. The response
reports `changed`, `previous_value`/`current_value`, `override_set:true` and `restarted`. In PIE
the running simulation consumes the new value on its next tick (existing particles keep their
spawned values); in the editor world the write is one undoable level instance override.
`restart:true` requests a reinitialize.

## Verification recipe

1. Copy a project system that has user parameters (for example
   `/Game/LevelPrototyping/Interactable/JumpPad/Assets/NS_JumpPad`); engine templates ship none.
   Use `save:false` while experimenting.
2. `get_system` → copy `fingerprint`; add `include: ["stacks"]` when you need module/input structure; `add_module` with `dry_run:true`, then apply.
3. `compile {wait:true}` → require `has_errors:false` before spawning.
4. `level_cmd spawn_actor` (`class_name:"NiagaraActor"`), assign the system (for example with
   `editor_cmd run_python`), start PIE.
5. `list_component_vars {actor, world:"pie"}` → `set_component_var` → re-list to prove the
   running instance changed without a compile request.
6. `editor_cmd capture_screenshot` for the visual result; stop PIE and delete test assets.

## Troubleshooting

| Symptom | Cause / action |
|---|---|
| `STALE_PRECONDITION` | Someone else edited the asset, or a previous write succeeded. Re-read. |
| `EMITTER_NOT_FOUND` | Use the emitter `id` GUID, `id` name or handle `name` from `get_system`. |
| `MODULE_NOT_FOUND` | `source` did not resolve; use the module name from a read stack or its script path. |
| `INPUT_NOT_FOUND` | The module has no input with that name; re-read the module's `inputs[]`. |
| `INPUT_NOT_LOCAL` | The input is linked/expression/data/dynamic; only local values are writable. |
| `UNSUPPORTED_VALUE_TYPE` | Wrong value shape or an unsupported type; check the input's `type`. |
| `EDITOR_BUSY` on save | A compile is already outstanding; wait for `get_compile_state.requested:false`. |
| `compile.requested` stays true | The engine compile queue is busy or the system has a newer change; `compile {wait:true}` to drain. |
| Empty stacks | The emitter is stateless; only standard emitters have script stacks. |
| Ambiguous component | The actor has several Niagara components; pass `component`. |
