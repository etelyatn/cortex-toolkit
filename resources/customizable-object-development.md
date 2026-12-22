# CustomizableObject Development

Workflows for the `customizable_object` domain (`customizable_object_cmd`). Read
`cortex-customizable-object` first; this guide carries the contracts, response fields and failure
recovery rules.

## Create from nothing

```
customizable_object_cmd(command="create_object", params={"asset_path": "/Game/Characters/CO_Hero", "root_object_name": "Hero", "save": true})
customizable_object_cmd(command="create_instance", params={"asset_path": "/Game/Characters/COI_Hero", "customizable_object": "/Game/Characters/CO_Hero", "save": true})
```

- `create_object` runs the engine's `UCustomizableObjectFactory` (graph plus base Object node) and
  returns `asset_path`, `object_path`, `base_node`, `root_object_name`, `compiled` and, with
  `save:true`, `saved_packages`. `root_object_name` sets the base Object node's name.
- `create_instance` creates a `UCustomizableObjectInstance` owned by an existing object and returns
  `customizable_object` and `compiled`. Its parameters appear in `get_instance` once the owning object
  is compiled. `save:true` is refused (`INVALID_OPERATION`) while the owning object has never been saved.
- Both refuse an existing asset (`ASSET_ALREADY_EXISTS`), an invalid or read-only path (`INVALID_VALUE`)
  and a missing owner (`ASSET_NOT_FOUND`); a refused call leaves no package behind. Creation is not
  undoable, and `save` defaults to false.
- `list_parameters {asset_path}` reads a compiled object's parameters (`name`, `type`, `default`, enum
  `options`, `allowed_class`, `struct` for external types, `multidimensional`) with the same paging
  fields as `get_instance`; `OBJECT_NOT_COMPILED` before the first compile.

## Instances

### Read an instance

```
customizable_object_cmd(command="get_instance", params={"asset_path": "/Game/Character/COI_Hero"})
```

The response contains `asset_path`, `customizable_object`, `compiled`, `compiling`, `state`
(`current`, `available`), `parameter_count`, `components` and a parameter page:

```json
{
  "parameter_count": 3,
  "parameters": [
    {
      "name": "Outfit",
      "type": "enum",
      "value": "Casual",
      "default": "Casual",
      "options": ["Casual", "Formal"],
      "options_total": 2,
      "options_truncated": false
    }
  ],
  "offset": 0,
  "limit": 100,
  "returned_count": 1,
  "has_more": true,
  "next_offset": 1
}
```

- `value` is stored in the descriptor; `effective_value` is present after a committed update and
  includes state-forced values. `value` and `effective_value` can differ in a forced state.
- `type` is `bool`, `enum`, `float`, `color`, `transform`, `projector`, `texture`,
  `skeletal_mesh`, `material`, `instanced_struct` or `unknown`.
- Asset types report `allowed_class` (for example `/Script/Engine.SkeletalMesh`).
- Use `limit`/`offset` for parameters, `parameter` to select one, and
  `option_offset`/`option_limit` for enum options. Paging fields are authoritative and never
  carry the Python cursor.
- `list_instances` pages `UCustomizableObjectInstance` assets under a mounted `path_filter` and
  reports `instances`, `total`, `count`, `offset`, `limit`, `returned_count`, `has_more`,
  `next_offset`.

### Set one parameter

```
customizable_object_cmd(command="set_parameter", params={"instance": "/Game/Character/COI_Hero", "name": "Outfit", "value": "Formal"})
```

Success reports `previous`, readback `value`, `applied: true`, `needs_update: true` and optional
`saved_packages` when `save:true`. The write is wrapped in a transaction and can be undone in the
editor.

Refusals:

- `INVALID_OPTION` with `allowed`: the option is not in the compiled enum table; nothing is
  written. The rejected attempt is recorded transiently and reported by the next `update_instance`
  in `ignored`.
- `INVALID_VALUE`: wrong JSON type or asset reference. For `transform` all of `location`, `rotation`
  and `scale` are required three-number arrays; a `projector` needs `position`, `direction`, `up`,
  `scale` and `angle` (optional `type`, which must equal the compiled type: reason `type_immutable`).
  An `instanced_struct` value is a JSON object of the external struct's fields over the stored value
  (unknown fields and wrongly-typed values are refused).
- `UNSUPPORTED_OPERATION`: multidimensional parameters cannot be written.
- `ASSET_NOT_FOUND`: an object reference cannot be resolved; wrong asset class reports
  `INVALID_VALUE` with `expected`.
- `PARAMETER_NOT_FOUND`: parameter not compiled on this object.
- `OBJECT_NOT_COMPILED`: compile the object first.
- `READBACK_MISMATCH` / `SAVE_FAILED`: the transaction is rolled back and `details.rollback_status`
  reports `restored` or `failed`.

### Update and regenerate

```
customizable_object_cmd(command="update_instance", params={"instance": "/Game/Character/COI_Hero", "parameters": {"Outfit": "Formal", "Hat": true}})
```

Returns a `job_id`, `kind: "update"`, `status`, `applied`, `ignored` and optional `saved_packages`.
The call has two phases:

1. **Validation:** recorded `set_parameter` rejections and supplied values are validated; invalid
   ones are listed in `ignored` with `name`, `value`, `reason`, `allowed`/`expected` and are not
   applied. The stored descriptor is then scanned; any invalid stored entry refuses the call with
   `INVALID_OPTION` (or the stored failure code) and `details.ignored`, with no live mutation,
   save or job. Supplying a valid replacement for that parameter allows the update.
2. **Job:** valid values are applied in one transaction, then a forced update is enqueued. Poll
   `get_job` until `status` is `succeeded` or `failed`. Terminal result fields include
   `update_result` (snake-case `EUpdateResult`: `success`, `warning`, `error`, `error_optimized`,
   `error_replaced`, `error_discarded`, `error_16_bit_bone_index`, `error_uncompiled`),
   `committed_changed`, totals and diagnostics. `error_optimized` is `succeeded` with
   `already_current:true` only when it matches the requested committed hash; otherwise it is
   `failed` with `superseded:true`. Fetch details with
   `get_job(..., field: "applied" | "ignored" | "components")`; applied rows carry `name`, `value`,
   `effective_value` (when committed) and `relevant` (when relevancy is built).

Admission errors: `JOB_IN_PROGRESS` (active compile/bake on the root or active update/bake on the
instance; details name `job_id`), `COMPILE_IN_PROGRESS`, `PARENT_GRAPH_INVALID`.

### Force a state

```
customizable_object_cmd(command="set_instance_state", params={"instance": "/Game/Character/COI_Hero", "state": "FormalState"})
```

The state must exist in the compiled object (`INVALID_VALUE` with `details.allowed`; `OBJECT_NOT_COMPILED`
before compile). Success reports `previous`, `state`, `available` and `needs_update:true`; run
`update_instance` afterwards. It is one undoable transaction; `save` defaults to false.

### Bake to assets

```
customizable_object_cmd(command="bake", params={
  "instance": "/Game/Character/COI_Hero",
  "output_path": "/Game/Baked/Characters",
  "base_name": "HeroBaked",
  "save": true
})
```

- `save` must be literally `true`; absent or false returns `SAVE_REQUIRED`. `dry_run:true`
  validates the instance, path and name without starting a job and without requiring `save`.
- `output_path` must be a writable mounted folder and `base_name` a valid asset name that does not
  overwrite the owning CustomizableObject.
- Returns `job_id`, `kind: "bake"`, `status` and terminal `result` when already finished. Poll
  `get_job`; on success `result.bake_succeeded` is true and the complete `field="saved_packages"`
  page lists `{asset_path, save_type, resource, prefix, unique_suffix}` entries with `save_type`
  `new_file` or `reused_file`. `result.error_count`/`warning_count` reflect the bake's compile
  diagnostics.
- A compile or save failure ends the job `failed`; partial written packages are retained and
  `field="diagnostics"` carries compile diagnostics when present. A failed bake does not block a
  later bake on another instance.
- `options` selects output naming and material handling:
  `{"generate_constant_material_instances": true, "replace_restricted_characters": true,
  "prefixes": {"skeletal_mesh": "SKX_", "texture": "TX_"}}`. Prefix keys are `skeletal_mesh`, `skeleton`,
  `physics_asset`, `texture`, `material`, `material_instance`, `material_dynamic_instance`,
  `material_constant_instance`; each is 1-32 characters of `[A-Za-z0-9_]` (`INVALID_VALUE` otherwise,
  `INVALID_FIELD` for an unknown key). The effective values are echoed as `bake_options` on `dry_run`,
  the start response and the terminal job `result` (also when the bake fails).
- Bake output is skeletal-mesh assets only: UE 5.8's baking configuration has no static-mesh option.

## Graphs

### Read a graph

```
customizable_object_cmd(command="get_graph", params={"asset_path": "/Game/Character/CO_Hero", "include_properties": false})
```

The response has `nodes`, `links`, `links_total`/`links_offset`/`links_limit`/`links_truncated`,
`groups`, `parameters`, `total`/`offset`/`limit`/`returned_count`/`has_more`/`next_offset`, and
`fingerprint` (package hash + `compiled_signature_crc`). Each node has `name`, `class`, `title`,
`guid`, `position`, `is_base` (when present) and a pin page; each pin has `name`, `address`,
`pin_name`, `direction`, `category`, optional `sub_category`, `is_array`, `hidden`, `orphaned`,
`connectable`, optional `editable_name` and `links` (partner addresses).

- Pin addresses are `NodeName.ExposedName`; duplicates get `#1`, `#2` suffixes case-insensitively.
- Use `node` to select one node; `pin_offset`/`pin_limit` page its pins and
  `link_offset`/`link_limit` page output links within the selected node page. `pin_offset` without
  `node` is `INVALID_FIELD`.
- Every read is side-effect free and does not modify the package.

### Discover node types

```
customizable_object_cmd(command="list_node_types", params={"asset_path": "/Game/Character/CO_Hero", "search": "switch", "limit": 20})
```

The editor's node menu for that graph, not a hard-coded list. Entries: `node_type`, `class`,
`class_path`, `title`, `category`, `tooltip`, `source` (`menu` or `class`), `self_initializing` (a plain
`add_node class` works), `instantiable` (this entry's template has valid pins) and `inputs`/`outputs`
(`Name (category)`). Pages use `limit` (default 50, max 200) and `offset`; `search` is a case-insensitive
substring of class, title, category or node type. A class with several menu entries (one Switch per pin
type, Float Addition/Subtraction, Import/Export per pin type) has ids of the form
`Class|Category|Title`; a class with one entry is identified by its short name. Ids are opaque and only
stable for one editor build and settings, so list again rather than caching them.

- `recommended_only` defaults to true (menu entries only). With false, concrete compatible classes
  without a menu entry are appended as `source:"class"` (use them with `add_node class`).
- Table and Macro Instance entries are listed with `instantiable:false` (no pins until a table or
  macro is assigned) and cannot be added; macro-only tunnel nodes are never listed.
- The base Object node is only offered while the graph has none.

### Author a graph

```
customizable_object_cmd(command="add_node", params={
  "asset_path": "/Game/Character/CO_Hero",
  "class": "CustomizableObjectNodeObjectGroup",
  "expected_fingerprint": {"package_saved_hash": "", "is_dirty": true, ...}
})
customizable_object_cmd(command="link", params={
  "asset_path": "/Game/Character/CO_Hero",
  "from": "CustomizableObjectNodeObjectChild_0.Object",
  "to": "CustomizableObjectNodeObject_0.Children",
  "expected_fingerprint": {...}
})
customizable_object_cmd(command="set_node_props", params={
  "asset_path": "/Game/Character/CO_Hero",
  "node": "CustomizableObjectNodeObjectGroup_0",
  "expected_fingerprint": {...},
  "props": {"GroupType": "COGT_ONE"},
  "pin_names": {"Name": "Outfit"}
})
```

- Every mutation requires `expected_fingerprint`; missing is `INVALID_FIELD`, stale is
  `STALE_PRECONDITION` with `current_fingerprint`.
- `add_node`: exactly one of `class` (path, short name or unique candidate) or `node_type` (an id from
  `list_node_types`); neither or both is `INVALID_FIELD`. Abstract/deprecated/invalid classes and unknown
  ids are `CLASS_NOT_FOUND`/`AMBIGUOUS_CLASS`; a class whose plain template has no valid pins is
  `CLASS_REQUIRES_CONFIGURATION` and `details.node_types` lists its configured menu variants (use one
  as `node_type`); adding a second base Object node is `INVALID_OPERATION`. `group`
  names an Object Group node (its UObject `name`, not its editable name) and wires the new node's
  Object output into its `Objects` input. `position` is optional `[x, y]`.
- `remove_node {asset_path, node, expected_fingerprint}`: the editor's delete sequence. It breaks every
  link, destroys the node and verifies no link to it survives; `removed` reports `node`, `class`, the
  broken `links`, any `cleared_imports` and any `cleared_tags`. A removed Export (`ExposePin`) clears the
  reference of Import nodes in the same asset; a removed mesh section (`CONodeSkeletalMeshSection`,
  `CONodeModifierExtendSkeletalMeshSection`) is dropped from the `RequiredTags` of same-asset modifiers. The base Object node is `INVALID_OPERATION`; an Object Group or Export that
  another CustomizableObject references (child parent-group or importing node), and a mesh section a
  child modifier selects by tag, is `CROSS_ASSET_EDIT`
  with `details.referenced_by`. One undo restores the node, its links and the cleared references.
- `move_node {asset_path, node, position?, parent?, expected_fingerprint}`: at least one of `position`
  (`[x, y]`) and `parent` (an Object Group node name; not an Object group -> `INVALID_FIELD`). `parent`
  re-links the node's single visible Object output into the group's `Objects` pin and breaks every other
  link on that output; they are reported in `unlinked` (also on `dry_run`). Moving the base Object
  node under a group, a node under itself, or a group below its own descendant is `INVALID_OPERATION`.
  Re-linking into the current parent with no other links is a `changed:0` no-op. Parenting under an Object
  node's `Children` pin is not covered; use `link`.
- `link`: fails `PIN_DIRECTION`, `PIN_NOT_CONNECTABLE`, `INVALID_CONNECTION` or `LINK_WOULD_REPLACE`
  (listing existing links); pass `replace_existing:true` to allow breaking them and inspect
  `broken_links`. A repeat link returns `changed:0`.
- `set_node_props`: supports `props` (reflected editable properties; wrong/structural fields report
  `PROPERTY_NOT_FOUND`/`PROPERTY_NOT_EDITABLE`/`INVALID_PROPERTY_VALUE`) and `pin_names` (editable
  pin names; unrenameable pins report `PIN_NOT_RENAMEABLE`, linked Name pin `NAME_DRIVEN_BY_PIN`,
  overlong names `INVALID_VALUE`). Group renames update same-asset root states and refuse
  cross-asset reach with `CROSS_ASSET_EDIT`.
- All five accept `dry_run` (validate only; no dirtying or saving) and `save` (default false).
  Late failures roll back through transaction undo, restoring graph topology/pin casing and
  package dirty state.

## Compile and job polling

```
customizable_object_cmd(command="compile", params={"asset_path": "/Game/Character/CO_Hero"})
customizable_object_cmd(command="get_job", params={"job_id": "<uuid>"})
customizable_object_cmd(command="get_job", params={"job_id": "<uuid>", "field": "diagnostics", "offset": 0, "limit": 50})
```

- `compile` returns immediately with `job_id` and `status` (`queued`/`running`). A second compile
  while the first is active returns the same `job_id` and `reused:true`.
- `compile.options` overrides the object's own compilation settings for that request:
  `optimization_level` (0-2), `texture_compression` (`none`, `fast`, `high_quality`),
  `embedded_data_bytes_limit`, `min_disk_mips` (0-16) and `gather_references`
  (which also writes `ReferencedObjects` and dirties the asset). Bad values are `INVALID_VALUE`, unknown
  keys `INVALID_FIELD`. The values the request actually carries are returned as `compile_options` on the
  start response and in the terminal `result`, including failed jobs. A duplicate compile with options
  that differ from the running one is `JOB_IN_PROGRESS`; without `options` it reuses the running job.
- `get_job` summary stays compact: terminal jobs include `result` scalars, scalar counts and (for
  compile) a bounded diagnostics preview. Use `field` (`diagnostics`, `saved_packages`, `applied`,
  `ignored`, `components`) with `offset`/`limit` to page the full list.
- Compile diagnostics are `{severity, message}` entries; `compile_result` is `success`, `warnings`,
  `errors` or `request_failed`. A failed compile job reports `status: "failed"` and `compiled:false`.
- Unknown job ids report `JOB_NOT_FOUND`.

## Boundaries and gotchas

- Mutable cannot validate some parameter values until update/compile; Cortex validates type,
  enum options and asset references before writing and reports every ignored value instead of
  silently dropping it.
- Never call engine setters or getters with guessed names; read `get_instance` first.
- Not exposed: node duplication, graph variables, macro libraries and macros, asset
  duplicate/rename/delete (use `core_cmd delete_asset`), multidimensional parameter writes and
  static-mesh bake output.
- `update_instance` refuses stale stored descriptor options rather than overwriting them.
- Bake requires explicit `save:true`; packages are real assets and should be intentional.
- Requires UE 5.8 with the `Mutable` plugin enabled and the `CortexCustomizableObject` module
  loaded.
