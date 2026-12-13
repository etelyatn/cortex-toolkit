# Niagara Development

`niagara_cmd` inspects and authors Niagara systems. All examples use real command and
parameter names. Read `skills/cortex-niagara/SKILL.md` for routing and boundaries.

## Read model

`get_system {asset_path}` returns:

- `asset_path`, `effect_type`, `warmup_time`, `warmup_tick_delta`, `fixed_bounds`
  (`exists`, `min`, `max`) and the system `fingerprint`
- `emitters[]`: `name`, `enabled`, `version`, `sim_target` (`cpu`/`gpu`), `mode`
  (`standard`/`stateless`), per-script `compile_status[]`, `renderer_count`
- `user_params[]`: `{name, type, default}` (`User.` prefix preserved by the engine)
- `compile`: `{status, requested, has_errors, error_count}` summary
- `stacks[]` inside each emitter: `usage` (`emitter_spawn`, `emitter_update`,
  `particle_spawn`, `particle_update`), `modules[]` with `name`, `source` and `inputs[]`

Each module input reports `name`, `type`, `mode` (`rapid_iteration`, `override`,
`default`, `linked`, `data`, `dynamic`, `expression`) and `value` when readable. Bounds
are the system's fixed bounds: `exists:false` means the emitter uses dynamic bounds.

`get_emitter {asset_path, emitter, usage?}` returns the same stack shape for one emitter.
Emitter selection accepts the handle name, the emitter name, or a zero-based index.

`get_compile_state {asset_path}` returns the last applied per-script result; it never
requests or flushes a compile. `requested:true` means a newer compile is queued.
`events[]` carry `severity`, `message`, `script`, `emitter`, `usage`, `module`,
`stack_path`, `pin_name` and `input`. `module` is the innermost calling module when the
event's node is a called script; `pin_name`/`input` are only resolved when the pin belongs
to the module node itself.

`list_component_vars {actor, component?, world?: "pie"|"editor"}` picks the first
`NiagaraComponent` unless `component` names one. Each entry has `name`, `type`, `default`,
`override_set`, `override_value` (when set) and `current_value` (the runtime value in use).
Use `world:"pie"` while PIE is running; editor world otherwise.

## Fingerprint

Every mutation requires `expected_fingerprint` from a read and must include
`compiled_signature_crc`. The CRC covers emitter handle identity and version, system and
emitter graph change IDs, every script's rapid-iteration parameters (names, types, bytes)
and exposed user parameters (names, types, values), combined with the shared package
fingerprint. A missing or stale fingerprint fails with `STALE_PRECONDITION` and returns
`current_fingerprint`. Re-read and replan; never retry a mutation with a stale fingerprint.

## Authoring

`create_system {asset_path, template?, save?}`: without `template` the system is empty;
with one it is a copy of that system asset (emitters, stacks and user parameters included).
`save` defaults to **true** and returns `saved_packages`.

`add_emitter {asset_path, template, expected_fingerprint, dry_run?, save?}`: `template`
accepts a full emitter asset path, a short name (`Fountain`, `SimpleSpriteBurst`, …), or an
engine template name resolved under `/Niagara/DefaultAssets/Templates/Emitters/`. Empty is
`Minimal`.

`add_module {asset_path, emitter, usage, source, after?, inputs?, expected_fingerprint,
dry_run?, save?}`: `source` accepts a module script path, the module name
(`SpawnRate`, `AddVelocity`) or a short name. `after` must name a module already in that
stack; a missing anchor fails before anything is written. `inputs` is a `{name: value}`
map applied through the same writer as `set_module_input`.

`set_module_input {asset_path, emitter, usage, module, input, value, expected_fingerprint,
dry_run?, save?}`: only local inputs can be written. A linked/expression/data/dynamic input
is `INPUT_NOT_LOCAL`; the readback is verified and a mismatch is `VERIFICATION_FAILED`.

`set_user_parameter {asset_path, parameter, value, expected_fingerprint, dry_run?, save?}`:
`parameter` may be `User.Color` or `Color`; the description is preserved and no compile is
requested (`compile.requested` stays unchanged).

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
| enum | authored entry name (`EaseMode::InOut` style names accepted) |

Unsupported structs, data interfaces and object values fail with
`UNSUPPORTED_VALUE_TYPE`; wrong shapes fail with the input name in the message. Static
switch inputs are bool values.

## Compile

`compile {asset_path, wait?, timeout_seconds?}` requests a compile. `wait` defaults to
true: the command is deferred and returns when the compile completes, with `completed`,
`status`, `has_errors`, `error_count`, `events[]`, `stack_state` and `requested`. The wait
budget is `timeout_seconds` (default 60, max 600) and expires with `timed_out:true`.
`wait:false` answers immediately with `requested` and the last applied result. Neither form
blocks the game-thread handler.

Structural writes (create/emitter/module/input) ask the engine context for a compile, but the
engine can skip the request while another compile is outstanding. Run `compile {wait:true}` after
a structural batch instead of compiling per input. `save:true` refuses `EDITOR_BUSY` if a compile is
already outstanding, then writes the package.

## Runtime parameters

`set_component_var {actor, name, value, component?, world?, restart?}` writes the
component's parameter store directly through the type-directed Niagara setter, so it does
not recompile. The response reports `changed`, the previous/`current_value`,
`override_set:true` and `restarted`. `restart:true` requests a reinitialize; otherwise the
running simulation consumes the new value on its next tick (existing particles keep their
spawned values).

## Verification recipe

1. `create_system` from `/Niagara/DefaultAssets/Templates/Systems/FountainLightweight` or a
   project system, `save:false` while experimenting.
2. `get_system` → copy `fingerprint`; `add_module` with `dry_run:true`, then apply.
3. `compile {wait:true}` → require `has_errors:false` before spawning.
4. `level_cmd spawn_actor` (`class_name:"NiagaraActor"`), assign the system, start PIE.
5. `list_component_vars {actor, world:"pie"}` → `set_component_var` → re-list to prove the
   running instance changed without a compile request.
6. `editor_cmd capture_screenshot` for the visual result; stop PIE and delete test assets.

## Troubleshooting

| Symptom | Cause / action |
|---|---|
| `STALE_PRECONDITION` | Someone else edited the asset, or a previous write succeeded. Re-read. |
| `EMITTER_NOT_FOUND` / `EMITTER_AMBIGUOUS` | Use the handle name from `get_system`; duplicate emitter names require the index. |
| `MODULE_NOT_FOUND` | `source` did not resolve; use the module name from a read stack or its script path. |
| `INPUT_NOT_LOCAL` | The input is linked/expression/data/dynamic; only table/local values are writable. |
| `EDITOR_BUSY` on save | A compile is already outstanding; wait for `get_compile_state.requested:false`. |
| `compile.requested` stays true | The engine compile queue is busy or the system has a newer change; `compile {wait:true}` to drain. |
| Empty stacks | The emitter is stateless; only standard emitters have script stacks. |
