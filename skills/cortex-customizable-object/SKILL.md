---
name: cortex-customizable-object
description: Use when inspecting or editing Mutable CustomizableObjectInstance parameters, updating or baking customization instances, reading or authoring CustomizableObject graphs, or compiling a CustomizableObject and polling its job.
---

# CortexCustomizableObject

Mutable CustomizableObject instances and graphs through the `customizable_object` MCP domain
(`customizable_object_cmd`). Instances are safe parameter/update/bake work; graphs are expensive
assets, so every graph mutation is fingerprint-guarded, validates first and rolls back on failure.

Read `resources/customizable-object-development.md` before the first graph edit or bake.

## Intent Routing

- "what parameters does this instance have", "show its current values" -> Instance Read Mode
- "set the outfit to X", "why was my value ignored", "regenerate/update this instance" -> Instance Update Mode
- "bake this instance to assets" -> Bake Mode
- "show this graph", "what nodes/links does it have" -> Graph Read Mode
- "add a node", "link these pins", "rename a group/pin", "edit a node property" -> Graph Authoring Mode
- "compile this object", "why did compile fail", "status of job X" -> Compile and Job Mode

## Instance Read Mode

1. Call `customizable_object_cmd(command="get_instance", params={"asset_path": "/Game/..."})`.
   A page returns `parameter_count`, `parameters`, `offset`, `limit`, `returned_count`, `has_more`
   and `next_offset`. Use `parameter` to select one parameter and `option_offset`/`option_limit`
   to page enum `options`.
2. Read `value` as the stored descriptor value and `effective_value` as the committed value that
   includes state-forced values. They differ after a state-forced update; report both.
3. Each parameter has `type`, `default`, and for asset types `allowed_class`. Components come from
   `components`.
4. Use `customizable_object_cmd(command="list_instances", params={"path_filter": "/Game/..."})`
   for inventory; it pages instances natively with `limit`/`offset`.

## Instance Update Mode

1. Read the instance first. Parameter names and enum option strings are case-sensitive values from
   `get_instance` (for example an enum `Outfit` with options `Casual` and `Formal`).
2. Prefer `customizable_object_cmd(command="set_parameter", params={"instance": "...", "name": "Outfit", "value": "Formal"})`
   for one validated write. It returns `previous`, readback `value`, `applied`, `needs_update` and
   optional `saved_packages` (with `save:true`). An invalid option returns `INVALID_OPTION` with
   `allowed`; nothing is written, and the rejected attempt is reported by the next update.
3. For several values or a regeneration, call
   `customizable_object_cmd(command="update_instance", params={"instance": "...", "parameters": {"Name": value}})`.
   The response returns a `job_id`, `applied`, `ignored` and optional `saved_packages`. Invalid
   supplied values and recorded rejections appear in `ignored` with `reason`, `allowed` and
   `expected`; they are never applied.
4. A stale stored descriptor value refuses `update_instance` with `INVALID_OPTION` and
   `details.ignored` before any live mutation or job. Supply a valid replacement value to correct it.
5. Poll `customizable_object_cmd(command="get_job", params={"job_id": "<uuid>"})` until `status` is
   `succeeded` or `failed`. `result.update_result` is the snake-case `EUpdateResult` (`success`,
   `warning`, `error`, `error_optimized`, `error_replaced`, `error_discarded`,
   `error_16_bit_bone_index`, `error_uncompiled`); `status` is `succeeded` for `success`/`warning`,
   and for `error_optimized` only when the result matches the requested committed hash
   (`already_current:true`); otherwise `error_optimized` fails with `superseded:true`.
   `committed_changed` reports whether the committed descriptor changed. Fetch list details with
   `field` (`applied`, `ignored`, `components`, `diagnostics`, `saved_packages`) and
   `offset`/`limit`.

## Bake Mode

1. Read/update the instance first, then call
   `customizable_object_cmd(command="bake", params={"instance": "...", "output_path": "/Game/Baked/Folder", "base_name": "BakedCharacter", "save": true})`.
   `save` must be literally `true`; absent/false is `SAVE_REQUIRED`. `dry_run:true` validates the
   instance, output path and name without starting a job.
2. Poll `get_job` until terminal. On success `result.bake_succeeded` is true and
   `field="saved_packages"` pages the complete list of `{asset_path, save_type, resource, prefix,
   unique_suffix}` entries. Packages are real assets written under `output_path`.
3. A failed compile or save ends the job `failed` and reports partial `saved_packages` plus
   `diagnostics` when available.

## Graph Read Mode

1. Call `customizable_object_cmd(command="get_graph", params={"asset_path": "/Game/..."})`.
   Nodes are paged with `limit`/`offset`; links are paged independently with `link_offset`/
   `link_limit`; use `node` to select one node and `pin_offset`/`pin_limit` for its pins.
2. Use the exposed `address` (`NodeName.ExposedPinName`) from pins. Duplicate pin names get
   `#1`, `#2` suffixes; literal names win. `is_base` identifies the base Object node.
3. Pass the returned `fingerprint` object as `expected_fingerprint` to every graph mutation.
   Mutations also accept `dry_run` (validate only) and `save` (default false).

## Graph Authoring Mode

1. Read `get_graph`; never guess class names, pin addresses or the fingerprint.
2. Add a node with
   `customizable_object_cmd(command="add_node", params={"asset_path": "...", "class": "CustomizableObjectNodeObjectGroup", "expected_fingerprint": {...}, "group": "<existing group node name>"})`.
   Only self-initializing classes are accepted; classes needing menu configuration return
   `CLASS_REQUIRES_CONFIGURATION`. Omit `group` unless wiring into an Object Group.
3. Link with
   `customizable_object_cmd(command="link", params={"asset_path": "...", "from": "Node.Output", "to": "Node.Input", "expected_fingerprint": {...}})`.
   A link that would break an existing connection returns `LINK_WOULD_REPLACE` unless
   `replace_existing:true`; reversed pins return `PIN_DIRECTION`.
4. Edit properties or pin names with
   `customizable_object_cmd(command="set_node_props", params={"asset_path": "...", "node": "NodeName", "expected_fingerprint": {...}, "props": {"GroupType": "COGT_ONE"}, "pin_names": {"Name": "Outfit"}})`.
   Property paths are reflected editable fields; structural fields (for example `ParentObject`)
   are refused. Group renames update states on same-asset roots; cross-asset reach returns
   `CROSS_ASSET_EDIT`.
5. Dry-run first for structural changes; persist only when requested (`save:true`).

## Compile and Job Mode

1. Call `customizable_object_cmd(command="compile", params={"asset_path": "/Game/..."})`. It
   returns immediately with `job_id` and `status`; a second call while compiling returns the same
   job with `reused:true`.
2. Poll `get_job` until `status` is `succeeded` or `failed`. Compile result fields include
   `compile_result`, `compiled`, `error_count`, `warning_count` and a bounded diagnostics preview;
   page the complete diagnostics with `field="diagnostics"`.
3. If another job is active for the same root, compile/update/bake return `JOB_IN_PROGRESS` with
   `details.job_id`; do not start overlapping jobs.

## Boundaries

- Parameter writes support bool, enum, float, color, texture, skeletal mesh and material.
  Transform, projector, instanced-struct and multidimensional writes are refused or read-only.
- Graph authoring supports self-initializing node creation, links, safe properties and editable pin
  names. Node removal, graph variables, static-mesh bake and compile option overrides are not
  exposed.
- Requires UE 5.8 with the Mutable plugin enabled.
