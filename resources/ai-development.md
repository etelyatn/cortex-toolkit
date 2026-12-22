# AI Development

Guide for the `ai` domain (`ai_cmd`): Behavior Trees, Blackboards and EQS. Source of truth for
parameters is `core_cmd(command="capabilities", params={"domain": "ai"})`; this guide adds contracts,
refusal codes and recipes.

## Command Contracts

| Command | Required | Optional | Reply |
|---|---|---|---|
| `list_trees` | - | `path_filter`, `limit` | `trees[]` (`asset_path`, `name`), `count`, `total`, `path_filter` |
| `get_tree` | `asset_path` | `node`, `include_properties` | `asset_path`, `blackboard`, `has_graph`, `node_count`, `root`, `unconnected[]`, `fingerprint` |
| `validate` | `asset_path` | - | `asset_path`, `valid`, `compiled`, `errors[]`, `warnings[]` |
| `get_blackboard` | `asset_path` | - | `asset_path`, `parent`, `keys[]`, `fingerprint` |
| `add_key` | `asset_path`, `name`, `key_type` | `base_class`, `enum_type`, `description`, `category`, `instance_synced` | `key` |
| `update_key` | `asset_path`, `name` | `key_type`, `base_class`, `enum_type`, `description`, `category`, `instance_synced`, `force` | `key`, `references[]`, `warning` |
| `remove_key` | `asset_path`, `name` | `force` | `references[]`, `warning` |
| `add_node` | `asset_path`, `parent`, `kind`, `class` | `index`, `properties` | `class`, `node_id`, `node` |
| `remove_node` | `asset_path`, `node` | - | `removed_node_ids[]`, `referenced_keys[]` |
| `move_node` | `asset_path`, `node`, `new_parent` | `index` | `node_id`, `node`, `reset_flow_abort_modes[]` |
| `set_node_properties` | `asset_path`, `node`, `properties` | - | `node_id`, `node`; on `root`: `broken_references[]` |
| `list_queries` | - | `path_filter`, `limit` | `queries[]` (`asset_path`, `name`), `count`, `total`, `path_filter` |
| `get_query` | `asset_path` | - | `asset_path`, `has_graph`, `options[]`, `contexts[]`, `fingerprint` |
| `add_option` | `asset_path`, `class` | `index`, `properties` | `class`, `node_id`, `node` |
| `remove_option` | `asset_path`, `option` | - | `removed_node_ids[]` |
| `add_test` | `asset_path`, `option`, `class` | `index`, `properties` | `class`, `node_id`, `node` |
| `remove_test` | `asset_path`, `test` | - | `removed_node_ids[]` |
| `set_query_node_properties` | `asset_path`, `node`, `properties` | - | `node_id`, `node` |

Every write also takes `expected_fingerprint`, `dry_run` and `save` (default `false`), and replies with
`asset_path`, `dry_run`, `saved` and `fingerprint`. Tree writes add `compiled`; key writes add `name`.

`path_filter` defaults to `/Game`; `limit` defaults to 200 and `0` returns all.

## Fingerprint and Preview Flow

The `fingerprint` object from `get_tree`, `get_blackboard`, `get_query`, a preview or the previous write is passed
back whole as `expected_fingerprint`. It covers the asset content, so node property and key type edits
made in the editor also make it stale.

1. `dry_run: true` with no `expected_fingerprint` validates and returns the current token. When a
   token is supplied to a preview it is checked too.
2. Apply with `expected_fingerprint`. Missing or stale -> `STALE_PRECONDITION` with
   `details.current_fingerprint`; re-read the asset before retrying, the nodes or keys may have moved.
3. Chain each reply's `fingerprint` into the next write on the same asset. A tree and its blackboard
   have separate tokens.

A preview changes nothing: `add_node`, `add_option` and `add_test` return only `class` (no new id), and
`node` in a `move_node`, `set_node_properties` or `set_query_node_properties` preview shows the current
state. All refusals happen before the first change.

## Behavior Tree Readback

A node carries `node_id`, `node_type` (`composite`, `task`, `decorator`, `service`,
`composite_decorator`), `class`, `class_path`, `name`, `properties`, `blackboard_keys[]`
(`property`, `key`), `decorators[]`, `services[]` and, for composites, `children[]` in execution order.

- `properties` lists only editable values that differ from the class default, in a form
  `set_node_properties` accepts; key selectors read as the key name.
- `injected: true` marks decorators injected from a `RunBehavior` subtree: read-only.
- `missing_class: true` marks a node whose class no longer loads.
- `unconnected[]` (whole-tree reads only) holds graph nodes outside the tree.
- A tree with no editor graph reads from the runtime tree (`has_graph: false`) without `node_id`s and
  refuses node writes until it is opened and saved in the editor. A new, empty tree has no graph and no
  `root`; the first write creates the graph and keeps the tree's blackboard.
- A reply over the MCP size limit is refused with `RESPONSE_TOO_LARGE`, not truncated. Pass
  `include_properties: false` or `node` with a `node_id`.

## Adding and Moving Nodes

- `kind` is `composite`, `task`, `decorator` or `service` and must match the class family.
- `class` is a class name (`BTTask_Wait`), a `/Script/` path or a Blueprint asset path. Abstract and
  deprecated classes are refused.
- Placement: `root` takes exactly one composite, no decorator or service. A composite takes
  composites, tasks, decorators and services. A task takes decorators and services. Decorators and
  services hold nothing.
- `index` is the position among siblings of the same list; default appends. Under `SimpleParallel`,
  0 is the main task (tasks only) and 1 the background branch, one node each.
- A node cannot move under its own subtree. `remove_node` removes the whole subtree.
- `FlowAbortMode` requested in `properties` must be supported by the parent composite. When
  `move_node` puts a decorator somewhere its mode is not supported, the mode is reset and reported in
  `reset_flow_abort_modes[]` (`node_id`, `from`, `to`).

## Node Properties

```text
ai_cmd(command="add_node", params={
  "asset_path": "/Game/AI/BT_Enemy", "parent": "<sequence node_id>", "kind": "task",
  "class": "BTTask_MoveTo",
  "properties": {"BlackboardKey": "TargetActor", "AcceptableRadius": 120},
  "dry_run": true})

ai_cmd(command="set_node_properties", params={
  "asset_path": "/Game/AI/BT_Enemy", "node": "root",
  "properties": {"BlackboardAsset": "/Game/AI/BB_Enemy"},
  "expected_fingerprint": <fingerprint>})
```

Object and class properties are applied before key selectors. A request whose key the node would reset
(for example `BTTask_SetKeyValueObject` with an incompatible `BaseClass`) is refused.

A key selector takes the key name, which must exist and pass the selector's type filter. A value-or-key
property takes a literal, or `{"Key": "<name>"}` to bind a blackboard key. `BlackboardAsset: null`
clears the blackboard.

## Blackboard Keys

`keys[]` entries: `name`, `key_type`, `key_class`, `base_class` (Object/Class), `enum_type` (Enum),
`description`, `category`, `instance_synced`, `is_inherited`.

- `key_type` is `Object`, `Class`, `Enum`, `Bool`, `Int`, `Float`, `String`, `Name`, `Vector`,
  `Rotator`, `Struct` or a `UBlackboardKeyType` class path. `base_class` applies to Object/Class keys
  only, `enum_type` to Enum keys only.
- `add_key` refuses a name already used by this blackboard, its parents or any child blackboard.
- Inherited keys and `SelfActor` cannot be updated or removed; edit the declaring parent blackboard.

### Key References

References are found in every Behavior Tree using the blackboard or a child of it, including unsaved
loaded trees. Each entry has `tree`, `node_id`, `node_name`, `node_class`, `property` and `key`.

- `remove_key` refuses with `HAS_REFERENCES` (`details.references`) while nodes use the key.
- `update_key` refuses the same way when a new type, `base_class` or `enum_type` would not pass a
  node's key filter, or would change what a blackboard decorator's operator or a
  `BTDecorator_CompareBBEntries` comparison means.
- `force: true` applies anyway and returns `references[]` with a `warning`. The trees keep the old
  key; saving one in the editor resets its broken references.
- The check also runs on previews: `dry_run` with `force` lists the references without changing
  anything.
- Key names held by Blueprint graphs or C++ literals are not detected.

`save: true` on a tree write is refused while the tree has broken or incompatible key references
(`details.broken_references`), because saving would silently rewrite them. Fix the nodes first. The same
applies to `add_node` when the new class's default keys do not resolve: set them in `properties`.

## `validate`

`errors[]` and `warnings[]` entries have `message` and, when tied to a node, `node_id`. Errors: no root
composite, missing node class, a node's own error message, a missing or incompatible key, a key
reference with no blackboard, an unsupported observer abort mode, an incomplete `SimpleParallel`, and a
runtime tree out of sync with the graph (`compiled: false`). Warnings: composite without children,
unconnected node.

## EQS Readback

Each `options[]` entry has `node_id`, `index`, `generator`, `tests[]` and `disabled_tests[]` (switched
off in the editor, so they do not run). Generators and tests carry `class`, `class_path`, non-default
`properties` and `contexts[]`; generators also `name`; tests also `node_id`, `index`, `test_purpose`,
`filter_type`, `scoring_equation` and `scoring_factor`. A test's `index` counts disabled tests too.

A query with options but `has_graph: false` has no `node_id`s and refuses writes until it is opened and
saved in the EQS editor. A new, empty query gets its graph on the first write.

## EQS Authoring

```text
ai_cmd(command="add_option", params={
  "asset_path": "/Game/AI/EQS_FindCover", "class": "EnvQueryGenerator_SimpleGrid",
  "properties": {"GridSize": 1200, "SpaceBetween": 150, "GenerateAround": "EnvQueryContext_Querier"},
  "expected_fingerprint": <fingerprint>})

ai_cmd(command="add_test", params={
  "asset_path": "/Game/AI/EQS_FindCover", "option": "<option node_id>", "class": "EnvQueryTest_Distance",
  "properties": {"TestPurpose": "FilterAndScore", "FilterType": "Range", "FloatValueMin": 200,
                 "FloatValueMax": 1000, "ScoringEquation": "InverseLinear", "ScoringFactor": 2,
                 "DistanceTo": "/Game/AI/EQC_Player"},
  "expected_fingerprint": <fingerprint>})
```

- `class` and class properties such as contexts take a class name, a `/Script/` path or a Blueprint path
  and must belong to the property's family. Abstract classes are refused unless the property allows them
  (`SearchedActorClass`). A class name finds only loaded Blueprints; use the path.
- A provider value (`GridSize`, `ScoringFactor`, `BoolValue`, ...) takes a literal, which also clears a
  binding, or an object. To expose it as a named query parameter:
  `{"DefaultValue": 900, "DataBinding": {"_class": "AIDataProvider_QueryParams", "properties":
  {"ParamName": "MaxRange"}}}`. `DataField` is filled in when omitted.
- `EnvQueryGenerator_Composite` takes `Generators: [{"_class": ..., "properties": {...}}]`. They must
  yield the same item type and not run async. Setting the list replaces it. Fields the editor does not
  expose, such as `ItemType`, are ignored there.
- A bool test (`EnvQueryTest_Trace`, `EnvQueryTest_Pathfinding` with `PathExist`) needs `FilterType`
  `Match` and `ScoringEquation` `Constant`; a float test needs `Minimum`, `Maximum` or `Range`. Set
  `BoolValue` to choose the wanted result.
- `index` positions a new option or test among its siblings; default appends. The engine uses the first
  option that yields items.
- Test properties keep their engine defaults: `FilterAndScore` with `FilterType` `Range` and limits of 0
  filters almost everything out. Set `TestPurpose` to `Score`, or set the limits.

## Refusal Codes

| Code | Meaning |
|---|---|
| `ASSET_NOT_FOUND` | Missing asset or wrong asset class |
| `INVALID_FIELD` | Missing required param, unknown key name, `base_class`/`enum_type` on the wrong key type, empty `properties` |
| `INVALID_VALUE` | Bad `kind`, node, generator or test `class`, `index`, `key_type`, `enum_type` or key name; duplicate key |
| `CLASS_NOT_FOUND` | `base_class` not found |
| `NODE_NOT_FOUND` | No node with that id, or a test id where an option is expected and the reverse |
| `INVALID_PROPERTY_PATH` | No such editable property (`root` has only `BlackboardAsset`) |
| `INVALID_PROPERTY_VALUE` | Value rejected, missing or incompatible key, unsupported `FlowAbortMode`, class of the wrong family, filter or scoring mode the test does not support |
| `INVALID_OPERATION` | PIE active, non-writable or blocked asset, illegal placement, tree or query without a usable graph, protected key or node, save with broken references, EnvironmentQueryEditor plugin disabled |
| `STALE_PRECONDITION` | `expected_fingerprint` missing or outdated |
| `HAS_REFERENCES` | Key still used; retarget the nodes or pass `force` |
| `EDITOR_NOT_READY` | Asset registry still scanning, so references cannot be checked; retry |
| `SAVE_FAILED` | The change is applied in memory but the package was not saved |

## Recipes

### Why does the AI never take this branch?

1. `validate`: fix missing or incompatible keys first.
2. `get_tree`: check the branch's `decorators[]`, their `blackboard_keys` and `FlowAbortMode`, and
   whether an earlier sibling always succeeds.
3. `get_blackboard`: confirm the key's type matches what the decorator tests.

### Replace a blackboard key

There is no rename. `add_key` the new name, `set_node_properties` each referencing node to it (the
`HAS_REFERENCES` details of a `remove_key` preview list them), then `remove_key` the old one. Search
Blueprints and C++ for the old name.

## Limits

No Behavior Tree, Blackboard or Environment Query asset creation, key rename, composite-decorator logic
authoring, reordering or enabling/disabling of existing EQS options and tests, or runtime (PIE)
debugging. Writes are refused while PIE is active.
