---
name: cortex-customizable-object
description: Use when creating Mutable CustomizableObjects or instances, inspecting or editing instance parameters, updating or baking customization instances, discovering node types, reading or authoring (add, link, move, remove) CustomizableObject graphs, or compiling a CustomizableObject and polling its job.
---

# CortexCustomizableObject

Mutable CustomizableObjects, instances and graphs through the `customizable_object` MCP domain
(`customizable_object_cmd`). Creation and instances are safe parameter/update/bake work; graphs are
expensive assets, so every graph mutation is fingerprint-guarded, validates first and rolls back
on failure.

Read `resources/customizable-object-development.md` before the first graph edit or bake.

## Intent Routing

- "make a new customizable object/instance", "start from nothing" -> Create Mode
- "which nodes can I add", "add a switch/expose pin/float op" -> Node Discovery and Authoring Mode
- "what parameters does this object have" -> Instance Read Mode (`list_parameters`)
- "what parameters does this instance have", "show its current values" -> Instance Read Mode
- "set the outfit to X", "why was my value ignored", "regenerate/update this instance" -> Instance Update Mode
- "bake this instance to assets" -> Bake Mode
- "show this graph", "what nodes/links does it have" -> Graph Read Mode
- "add a node", "link these pins", "rename a group/pin", "edit a node property" -> Graph Authoring Mode
- "remove this node", "move this node", "put it under another group" -> Graph Authoring Mode
- "compile this object", "why did compile fail", "status of job X" -> Compile and Job Mode

## Create Mode

From an empty project the order is `create_object` -> `list_node_types` -> `add_node` -> `link` ->
`compile` -> `create_instance` -> `get_instance` -> `set_parameter`/`update_instance`.

1. `customizable_object_cmd(command="create_object", params={"asset_path": "/Game/Characters/CO_Hero", "root_object_name": "Hero"})`
   creates the object with its base Object node. Existing targets return `ASSET_ALREADY_EXISTS`;
   `save:true` persists it. Creation is not undoable.
2. After a successful `compile`, `customizable_object_cmd(command="create_instance", params={"asset_path": "/Game/Characters/COI_Hero", "customizable_object": "/Game/Characters/CO_Hero"})`
   creates an instance whose parameters resolve immediately; it then appears in `list_instances`.
   `save:true` requires the owning object to be saved first.
3. `list_parameters` reads a compiled object's parameters (name, type, default, enum options)
   before any instance exists; it returns `OBJECT_NOT_COMPILED` until compiled.

## Node Discovery and Authoring Mode

1. `customizable_object_cmd(command="list_node_types", params={"asset_path": "...", "search": "switch"})`
   returns the editor's own node menu for that graph, including configured variants (one Switch per
   pin type, Float Addition, Import/Export pins). Entries carry `node_type`, `class`, `category`,
   `instantiable` and `inputs`/`outputs`. `recommended_only:false` also lists concrete classes with no
   menu entry (`source:"class"`, add them by `class`). Pages use `limit`/`offset`.
2. `add_node` takes exactly one of `node_type` (an id from `list_node_types`) or `class`. A class that
   needs configuration returns `CLASS_REQUIRES_CONFIGURATION` with `details.node_types` naming the
   configured variants to use instead. Table and Macro Instance entries are listed with
   `instantiable:false` and cannot be added.
3. `remove_node` uses the editor's delete sequence: the node and every link to it go, same-asset
   Import nodes lose their reference to a removed Export, modifiers lose the tag of a removed mesh
   section (`removed.cleared_tags`), and the base Object node is refused. A group, Export or mesh
   section that another CustomizableObject references returns `CROSS_ASSET_EDIT` with
   `details.referenced_by`. It is undoable and reports `removed.links`.
4. `move_node` sets `position:[x,y]` and/or re-parents with `parent` (an Object Group node name): the
   node's Object output is re-linked into that group and every other link on it is broken and listed in
   `unlinked`. The base Object node, self-parenting and cycles are refused.
5. Both removal and move take `expected_fingerprint`, `dry_run` and `save` like the other graph writes.

## Instance Read Mode

1. Call `customizable_object_cmd(command="get_instance", params={"asset_path": "/Game/..."})`.
   A page returns `parameter_count`, `parameters`, `offset`, `limit`, `returned_count`, `has_more`
   and `next_offset`. Use `parameter` to select one parameter and `option_offset`/`option_limit`
   to page enum `options`.
2. Read `value` as the stored descriptor value and `effective_value` as the committed value that
   includes state-forced values. They differ after a state-forced update; report both. `state`
   reports the `current` and `available` states; `set_instance_state` forces one (undoable, then run
   `update_instance`).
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
   Transforms are `{"location":[x,y,z],"rotation":[pitch,yaw,roll],"scale":[x,y,z]}` (all three
   required) and projectors `{"position","direction","up","scale","angle","type"?}`; a projector `type`
   different from the compiled one is refused (`INVALID_VALUE`, reason `type_immutable`).
   External-type (`instanced_struct`) parameters take a JSON object of the struct's fields (`list_parameters`
   names the struct); omitted fields keep their stored values and unknown fields are refused.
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
   instance, output path and name without starting a job. Optional `options`
   (`generate_constant_material_instances`, `replace_restricted_characters`, `prefixes`) are reported
   as `bake_options` on `dry_run` and in the job result. Skeletal-mesh output only.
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
   job with `reused:true`. Optional `options` (`optimization_level` 0-2, `texture_compression`
   `none|fast|high_quality`, `embedded_data_bytes_limit`, `min_disk_mips`, `gather_references`)
   override the object's settings; the applied values come back as `compile_options` (also on
   failed jobs). A duplicate compile with different options returns `JOB_IN_PROGRESS`.
2. Poll `get_job` until `status` is `succeeded` or `failed`. Compile result fields include
   `compile_result`, `compiled`, `error_count`, `warning_count` and a bounded diagnostics preview;
   page the complete diagnostics with `field="diagnostics"`.
3. If another job is active for the same root, compile/update/bake return `JOB_IN_PROGRESS` with
   `details.job_id`; do not start overlapping jobs.

## Boundaries

- Parameter writes support bool, enum, float, color, texture, skeletal mesh, material, transform,
  projector and external-type (`instanced_struct`) values. Multidimensional writes are refused
  (`UNSUPPORTED_OPERATION`).
- Graph authoring supports node creation (by class or editor-menu `node_type`), links, safe
  properties, editable pin names, node removal and node move/re-parent. Node duplication, graph
  variables, macro libraries and asset duplicate/rename/delete are not exposed (`core.delete_asset`
  deletes assets).
- UE 5.8 has no static-mesh bake option; bake output is skeletal-mesh assets.
- Requires UE 5.8 with the Mutable plugin enabled.
