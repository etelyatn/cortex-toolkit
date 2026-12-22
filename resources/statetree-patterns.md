# StateTree Patterns

Operational guidance for the UnrealCortex `CortexStateTree` domain.

## Tool Surface

Use `statetree_cmd(command="...", params={...})` for direct commands and `statetree_compose(...)` for multi-step create/update flows.

## Router Commands

Asset lifecycle:

- `list_assets(path_filter?, limit?)`
- `create_asset(asset_path, schema_class, root_name?, save?, dry_run?)`
- `duplicate_asset(asset_path, new_asset_path, save?)`
- `delete_asset(asset_path, dry_run?, force?, expected_fingerprint?)`

Inspection:

- `dump_tree(asset_path, include_transitions?, include_nodes?, inspect_instances?, inspect_section?, inspect_offset?, inspect_count?)`
- `get_state(asset_path, state_id? | state_path?)`
- `check_structure(asset_path)`

Validation and compile:

- `validate_asset(asset_path, save?, expected_fingerprint)`
- `compile(asset_path, save?, expected_fingerprint)`

State mutation:

- `add_state(asset_path, parent_state_id?, parent_state_path?, name, type?, tag?, enabled?, selection_behavior?, index?, compile?, save?, expected_fingerprint)`
- `remove_state(asset_path, state_id? | state_path?, remove_children?, compile?, save?, expected_fingerprint)`
- `rename_state(asset_path, state_id? | state_path?, name, compile?, save?, expected_fingerprint)`
- `move_state(asset_path, state_id? | state_path?, new_parent_state_id?, new_parent_state_path?, index?, compile?, save?, expected_fingerprint)`
- `set_state_properties(asset_path, state_id? | state_path?, properties, compile?, save?, expected_fingerprint)`

Transition mutation:

- `add_transition(asset_path, source_state_id? | source_state_path?, target? | target_state_id? | target_state_path?, trigger?, event_tag?, required_event?, delegate?, delay?, reactivate_target_state?, payloads?, priority?, enabled?, compile?, save?, expected_fingerprint)`
- `remove_transition(asset_path, state_id? | state_path?, transition_id, compile?, save?, expected_fingerprint)`
- `set_transition_properties(asset_path, state_id? | state_path?, transition_id, properties, compile?, save?, expected_fingerprint)`; `properties` takes the same transition params

### Transition params

| Param | Shape | Notes |
|---|---|---|
| `target` | `{kind, state_id? \| state_path?}` | `goto` (needs a state), `succeeded`, `failed`, `next_state`, `next_selectable_state`, `none`; `parent`, `next_parent`, `next_selectable_parent` UE 5.8+. `target_state_id/path` still means `goto`; never both |
| `required_event` | `{payload_struct?, consume_on_select?}` | trigger `OnEvent` only; the tag stays `event_tag`; `payload_struct: ""` clears; `OnEvent` needs a tag or a payload |
| `delegate` | `{kind: "node", node_id, property_path \| completion}` | trigger `OnDelegate` only and required with it unless a listener is already bound; replaces the listener (UE 5.8+) |
| `delay` | `{enabled?, duration?, random_variance?}` | seconds 0..25; `enabled` defaults to true; refused on completion triggers (the default trigger is one) |
| `reactivate_target_state` | `Default`, `ForceChanged`, `ForceSustained` | UE 5.8+ |
| `payloads` | `[{struct, data?}]` | replaces the array, `[]` clears; `FStateTreeTransitionPayloadBase` structs (UE 5.9+) |

- Refused input writes nothing. A change that would break a stored binding (for example replacing the payload struct a condition reads) is refused with `broken_bindings`; remove them first.
- Switching to a completion trigger clears the delay. Switching away from `OnDelegate`/`OnEvent` keeps the stored listener and required event.
- Add conditions with `add_node(slot="transition_condition", transition_id=...)`.
- Readback (`dump_tree`, `get_state`, and the mutation reply's `transition`): `target`, `delay`, `required_event`, `delegate` (`null` or the binding with its `binding_id`), `reactivate_target_state`, `payloads`; `conditions` with `include_nodes`.
- `compile:true` on a transition command does not roll back: on `COMPILE_FAILED` the edit is still in the asset.

Node mutation:

- `add_node(asset_path, slot, class, state_id? | state_path?, transition_id?, index?, name?, dry_run?, compile?, save?, expected_fingerprint)`
- `move_node(asset_path, node_id, index?, new_slot?, new_state_id? | new_state_path?, new_transition_id?, compile?, save?, expected_fingerprint)`
- `remove_node(asset_path, node_id, dry_run?, compile?, save?, expected_fingerprint)`
- `describe_node_class(slot, class?, schema_class | asset_path)` (read-only, UE 5.8+): checks a class against a slot and schema with `add_node`'s rules and returns `node_type`, `instance_properties`, `node_properties`
- `set_node_properties(asset_path, node_id, properties, dry_run?, compile?, save?, expected_fingerprint)`

## Stored Editor Inspection

Use the existing `dump_tree` routed command with `inspect_instances=True` to inspect stored editor definitions, instance values, parameters, and bindings. This is opt-in; omission defaults to `False` and retains the ordinary structural dump. Inspection is read-only: it does not compile, save, or edit the asset, and it does not report live execution state or runtime instance values.

Available stored fields depend on the engine version; stored execution-runtime data is not live runtime state. `definition_id_available=False` means `definition_id` is omitted on UE5.6; UE5.7+ can expose the native definition ID. For `execution_runtime_struct` and `execution_runtime_object`, `engine_member_available=False` with `available=False` identifies absent UE5.6 engine members, not fabricated empty values. With engine members present on UE5.7+, `engine_member_available=True` and `available` describes the actual stored slot. Preserve these availability distinctions; do not invent unavailable values or treat version-dependent absence as a failed read of an existing field.

For MCP, prefer section pages with `inspect_count=1`:

```python
statetree_cmd(command="dump_tree", params={
    "asset_path": "/Game/AI/StateTrees/ST_Guard",
    "inspect_instances": True,
    "inspect_section": "nodes",
    "inspect_offset": 0,
    "inspect_count": 1
})
```

| `inspect_section` | Stored entries |
|-------------------|----------------|
| `root` | One entry containing root metadata, root parameters and their identity, and subtree root identities |
| `states` | State metadata, parameters, and transitions across every non-null subtree; separately paged node bodies are omitted |
| `nodes` | Evaluators, global tasks, state tasks/single-task/enter conditions/considerations, and transition conditions, with owner identity |
| `bindings` | Stored property binding records |

Read every section and every page for a complete capture of the exposed reflected fields. Each native page reports `total`, `offset`, `returned_count`, `has_more`, and `entries`. Before advancing, require no transport `_truncated` marker and `len(entries) == returned_count`; only then advance by `returned_count` and trust `has_more`. The shared MCP formatter can shorten `entries` without reconciling these native top-level counts. If `_truncated` is present or the counts disagree, reduce `inspect_count` and recapture the same section/offset through MCP, down to count 1; do not advance past omitted entries or declare a complete capture. `inspect_offset` defaults to `0`, must be an integer in `0..2147483647`, and must not exceed the selected section's `total`; `inspect_count` defaults to `1` and must be an integer in `1..100`. An untruncated offset equal to `total` is a valid empty terminal page: `returned_count=0`, `has_more=False`, `entries=[]`.

Present values are strict: `inspect_instances` must be a JSON boolean; `inspect_section` must be exactly `root`, `states`, `nodes`, or `bindings`; offsets/counts must be finite integral JSON numbers, not strings, booleans, null, or fractional values. Malformed present fields and out-of-range offsets/counts return `INVALID_FIELD`, not default requests. A section requires `inspect_instances=True`; offset/count require both enabled inspection and a section. Omitting section and paging controls with inspection enabled requests the explicit native unpaged capture; it does not bypass MCP response limits.

Paging limits the number of entries serialized, not response bytes or characters. The existing shared MCP formatter has a **40,000-character** response limit; `inspect_count=1` is recommended, not a size guarantee. A single entry can exceed that limit, and a large unpaged capture can return `_error="RESPONSE_TOO_LARGE"` instead of inspection data. Use the existing section controls rather than the formatter's generic `limit` suggestion, which is not a `dump_tree` inspection parameter. If even a one-entry page is rejected, report that section/offset as blocked and the capture as incomplete; do not claim missing data is absent, invent values, or bypass MCP with direct TCP or Unreal Python. Native unpaged capability remains available, but arbitrary unpaged MCP payload sizes are not supported.

Preserve the `completeness` description and each field's `partial`/`issues` in findings. Unsupported values, depth-limited values, and identity-only references are not proof of absence. Ordinary UObject references and external linked assets expose identity only, not recursive object contents; the explicitly stored node instance-object and execution-runtime-object slots expose one level of reflected fields, whose own references remain identity-only. Inspection has a depth limit of 32, no native array-count truncation, and does not capture non-reflected engine caches. Engine availability markers distinguish unavailable members from present but empty slots; version-dependent absence alone is not a serialization failure. Even all pages cannot prove complete runtime state. This read capability does not add node, parameter, or binding authoring support.

Stored numeric inspection preserves actual uint32 fields exactly, including values above `INT32_MAX`. GUID consumers must preserve/recombine reflected 32-bit bit patterns: signed components, including negative values, are valid identity representations and must not be forced into unsigned display. Signed 64-bit integers within `-9007199254740991..9007199254740991` remain JSON numbers; values outside that safe-integer range are lossless decimal strings. Use reflected `cpp_type` to identify the original field type, and do not coerce those strings into lossy numbers. This representation applies to stored StateTree inspection, not runtime values or a changed shared Core serializer contract.

## State Selectors Across Subtrees

Prefer returned state GUIDs (`state_id`, `parent_state_id`, `source_state_id`, `target_state_id`, or `new_parent_state_id` as applicable) over human-readable paths. Ordinary dumps, reads, state mutations, and transition selectors address every non-null subtree in stored order, including later roots when the first root slot is null. Omitted root selectors retain the first valid root default. Duplicate paths across roots are ambiguous and must be resolved with a GUID, not guessed or treated as first-match. All-root lookup does not relax existing root deletion or reparenting restrictions.

## Compose First

Use `statetree_compose` for new StateTrees or existing assets with multiple structure edits.

```python
statetree_compose(
    mode="create",
    asset_path="/Game/AI/StateTrees/ST_Guard",
    schema_class="/Script/GameplayStateTreeModule.StateTreeComponentSchema",
    root_name="Root",
    states=[
        {"name": "Patrol", "parent_state_path": "Root", "tag": "AI.State.Patrol"},
        {"name": "Chase", "parent_state_path": "Root", "tag": "AI.State.Chase"}
    ],
    transitions=[
        {
            "source_state_path": "Root/Patrol",
            "target_state_path": "Root/Chase",
            "trigger": "OnEvent",
            "event_tag": "AI.Event.SawTarget",
            "priority": "Normal"
        }
    ],
    validate=True,
    compile=True,
    save=True
)
```

### Nodes, Bindings and Aliases

The same call adds nodes and property bindings (UE 5.8+). Name new nodes and transitions with `alias`; later steps use the alias wherever an id goes, and the reply's `aliases` maps them to ids.

```python
statetree_compose(
    mode="create",
    asset_path="/Game/AI/StateTrees/ST_Wait",
    schema_class="/Script/GameplayStateTreeModule.StateTreeComponentSchema",
    states=[{"name": "Idle", "parent_state_path": "Root"}],
    transitions=[{"alias": "Done", "source_state_path": "Root/Idle", "target_state_path": "Root",
                  "trigger": "OnStateCompleted"}],
    nodes=[
        {"alias": "Wait", "slot": "task", "class": "/Script/StateTreeModule.StateTreeDelayTask",
         "owner_ref": "Root/Idle", "properties": {"Duration": 2.0}},
        {"alias": "CanEnter", "slot": "enter_condition",
         "class": "/Script/StateTreeModule.StateTreeRandomCondition", "owner_ref": "Root/Idle"},
        {"alias": "CanLeave", "slot": "transition_condition",
         "class": "/Script/StateTreeModule.StateTreeCompareFloatCondition", "owner_ref": "Done"}
    ],
    bindings=[{"from_ref": "Wait", "from_path": "Duration", "to_ref": "CanLeave", "to_path": "Left"}]
)
```

- `owner_ref`: transition alias or id for `transition_condition`, state path or id for state slots, omitted for `global_task` and `evaluator`.
- `bindings[].kind`: `node` (default, `from_ref` is a node), `state_parameter` (`from_ref` is a state), `tree_parameter` (no `from_ref`), `context` (`from_ref` is the context name, optional). `completion`, `to_struct_part` and `from_struct_part` pass through to `add_binding`.
- `OnDelegate` transition: give `delegate` (existing node) or a `bindings[]` entry `{to_ref: <transition alias>, to_path: "DelegateListener", from_ref, from_path}`; compose switches the trigger once the node exists (until then the transition is disabled `OnTick`; a failed update can leave it so). With neither, preflight refuses.
- `node_removals=[{"node_id": ...}]` removes nodes before anything is added; `move_node` and `remove_binding` go in `operations`.
- Step order: `operations`, `node_removals`, `removals`, `states`, `transitions`, `nodes`, `bindings`, validate, compile. An alias works only after the step that creates it.
- Preflight refuses before any write: unknown aliases, ids and state paths, wrong slots or owners, index bounds, a missing transition target, node classes and schema slot rules (`describe_node_class`), and misspelled first property names on new nodes. Types and accessibility are checked when the step runs. `dry_run=True` stops after preflight.
- A failed step in create mode deletes the new asset (not after a lost response: check it yourself). Update mode does not roll back: read `committed_steps`, `failed_step.outcome` (`not_applied`, `partially_applied`, `unknown`) and `saved` before doing anything else.
- Some inputs must be bound to compile (for example `StateTreeCompareIntCondition.Left`); bind them in the same call.

For updates:

```python
statetree_compose(
    mode="update",
    asset_path="/Game/AI/StateTrees/ST_Guard",
    expected_fingerprint={"asset_path": "/Game/AI/StateTrees/ST_Guard", "hash": "CURRENT_HASH"},
    states=[
        {"name": "Search", "parent_state_path": "Root", "tag": "AI.State.Search"}
    ],
    transitions=[
        {
            "source_state_path": "Root/Chase",
            "target_state_path": "Root/Search",
            "trigger": "OnStateCompleted",
            "priority": "Normal"
        }
    ],
    validate=True,
    compile=True,
    save=True
)
```

## Fingerprints

Use the fingerprint returned by `dump_tree`, `check_structure`, `get_node_bindings`, `validate_asset`, `compile`, or any mutation. Pass it back as `expected_fingerprint` before every later mutation. StateTree fingerprints include `editor_content_hash`; a token without it (hand-built or from another domain) is refused with `STALE_PRECONDITION`, and a nested edit moves the hash.

For runtime mutations, `expected_fingerprint` is required on `validate_asset`, `compile`, all state mutation commands, all transition mutation commands, `add_node`, `move_node`, `remove_node`, `add_binding`, `remove_binding`, `set_node_properties`, and `replace_node`. For `delete_asset`, it is required whenever `dry_run` is false.

If a fingerprint mismatch occurs, re-read with `dump_tree`, compare the changed structure, and retry only after reconciling the user-visible difference.

## Safe Review

Read-only review permits:

- `list_assets`
- `dump_tree`
- `get_state`
- `check_structure`
- `reflect_cmd(command="get_dependencies", params={...})`
- `reflect_cmd(command="get_referencers", params={...})`

Do not call `validate_asset` or `compile` during read-only review. Both can dirty assets. `get_node_bindings` and `get_runtime_state` are read-only and safe to use in review.

## Node Authoring

`add_node`, `move_node` and `remove_node` (UE 5.8+, `NOT_AVAILABLE` below) create, place and delete nodes. `compile`, `save` and `dry_run` default to false; each call is one undo step.

| `slot` | Owner params | Node type |
|---|---|---|
| `task` | `state_id`/`state_path` | task |
| `single_task` | `state_id`/`state_path` | task (only when the schema allows one task per state) |
| `enter_condition` | `state_id`/`state_path` | condition |
| `consideration` | `state_id`/`state_path` | consideration |
| `transition_condition` | `transition_id` | condition |
| `global_task` | none | task |
| `evaluator` | none | evaluator |

`class` is a native node struct path (`/Script/StateTreeModule.StateTreeDelayTask`) or a class deriving the slot's StateTree Blueprint base (`/Game/AI/STT_Patrol.STT_Patrol_C`). `add_node` returns `node_id`, usable at once with `set_node_properties`, `get_node_bindings`, `move_node` and `remove_node`.

```python
added = statetree_cmd(command="add_node", params={
    "asset_path": "/Game/AI/ST_Guard",
    "slot": "task",
    "state_path": "Root/Patrol",
    "class": "/Game/AI/Tasks/STT_Patrol.STT_Patrol_C",
    "expected_fingerprint": fingerprint,
})
statetree_cmd(command="set_node_properties", params={
    "asset_path": "/Game/AI/ST_Guard",
    "node_id": added["node_id"],
    "properties": {"Radius": 500.0},
    "compile": True,
    "expected_fingerprint": added["fingerprint"],
})
```

Behavior:

- `index` is the insert position (add) or the final position (move), default end. `single_task` takes no `index` or `name`.
- `move_node` reorders, or moves to another owner or compatible slot (same node type). The node keeps its ID and bindings; a move that would make a binding source inaccessible is refused (`VERIFICATION_FAILED`, `inaccessible_bindings`).
- `remove_node` deletes every binding that reads from or writes into the node and reports them in `removed_bindings`. Use `dry_run: true` first when the node may be bound.
- Schema restrictions are enforced (`INVALID_OPERATION`), and tasks are accepted only on `State` and `Subtree` states.
- `compile: true` rolls the call back on `COMPILE_FAILED`. It also refuses with `VERIFICATION_FAILED` (`compile_would_discard`) when the tree already holds content the compiler's validation would delete.
- Compose a tree with `compile: false`, bind required inputs with `add_binding` (for example the engine Compare conditions do not compile unbound), then run `compile` once at the end.
- `dump_tree(include_nodes=True)` lists state nodes under `states[].nodes`, transition conditions under `states[].transitions[].conditions`, top-level `evaluators` and `global_tasks`, and every stored binding under `bindings`.

## Binding Authoring

`add_binding` and `remove_binding` (UE 5.8+) author property and delegate bindings. `compile`, `save` and `dry_run` default to false; each call is one undo step and validates both sides before writing.

```python
bound = statetree_cmd(command="add_binding", params={
    "asset_path": "/Game/AI/ST_Guard",
    "target": {"node_id": task_id, "property_path": "Duration"},
    "source": {"kind": "context", "context_name": "Actor", "property_path": "InitialLifeSpan"},
    "compile": True,
    "expected_fingerprint": fingerprint,
})
statetree_cmd(command="remove_binding", params={
    "asset_path": "/Game/AI/ST_Guard",
    "binding_id": bound["binding_id"],
    "expected_fingerprint": bound["fingerprint"],
})
```

| `source.kind` | Selector | `property_path` |
|---|---|---|
| `node` | `node_id` | output or property of a node updated before the target |
| `state_parameter` | `state_id` or `state_path` | parameter name |
| `tree_parameter` | none | parameter name |
| `context` | `context_name` (optional with one context) | optional; empty binds the context object |

Paths are dot-separated property names with `[i]` indices, as `get_node_bindings` reports them; `Actor->RootComponent.RelativeLocation` is `context_name: "Actor"`, `property_path: "RootComponent.RelativeLocation"`.

Delegates: bind a `FStateTreeDelegateListener` property (`target`) to a node's `FStateTreeDelegateDispatcher` (`source.kind: node`), or to task completion with `source: {kind: node, node_id, completion: Succeeds|Fails|Completes}` (no `property_path`). For a delegate transition pass that source as `delegate` with `trigger: "OnDelegate"` (see Transition params); `add_binding` with `target: {transition_id, property_path: "DelegateListener"}` rebinds an existing one. Dispatchers come from tasks, global tasks and evaluators, not from context objects. `struct_part: instance|node_struct` disambiguates a member declared on both.

Behavior:

- Refusals carry `side`, `path`, `reason` (and `available` names): `INVALID_PROPERTY_PATH`, `TYPE_MISMATCH`, `INVALID_OPERATION` (source not accessible, `Output` target, nested target, or a target overlapping an existing binding, which is named in `binding_id`).
- Binding an already bound target replaces it (`replaced_binding`). Parameters must already exist; no command creates them.
- `binding_id` is `<target struct GUID>:<target path>`. A `replace_node` `property_map` rename of the target property changes it; re-read afterwards.
- Removing an absent id succeeds with `removed: false`. The node falls back to its stored literal.

## Node Binding Inspection And Replacement

`get_node_bindings {asset_path, node_id | state_id | state_path, direction, limit, offset}` is the read-only per-node view of stored bindings (UE 5.8+). With no selector it pages every node that has a binding (default 50 nodes, max 200; `has_more`, `whole_tree_binding_count`). A binding side is `{struct_id, owner:{kind, name, state_path}, path, resolved, segments[{name, display_name, array_index, property_guid}]}`; `owner.kind` is `node`, `state_parameters`, `root_parameters`, `context`, `property_function`, `transition` or `unknown`. Each binding also carries `binding_id` (null for implicit context) and `kind` in the `add_binding` `source.kind` vocabulary. An unbound `Context` property the compiler binds implicitly is listed with `implicit_context:true` and no stored binding. A null `property_guid` marks a native segment: after a Blueprint-to-native swap every first segment turns null.

Replacement pattern (one Blueprint class used by several nodes):

```python
statetree_cmd(command="replace_node", params={
    "asset_path": "/Game/AI/ST_Tutorial",
    "blueprint_class": "/Game/AI/Tasks/STT_Wait.STT_Wait_C",
    "new_node_struct": "/Script/MyGame.MyWaitStateTreeTask",
    "property_map": {"Duration": "WaitSeconds"},
    "expected_fingerprint": fingerprint,
    "dry_run": True,
})
# review property_plan / bindings.remapped / bindings.unresolved / required_acknowledgment, then repeat with dry_run False
```

Rules: the native type must implement the logic first (data and bindings move, never logic); `blueprint_class` replaces every node of that class in one transaction with one compile; a native Blueprint-base class (`new_node_class`) keeps the wrapper instead of switching to a struct; a node that is already native is refused (`INVALID_FIELD`). Condition nodes can only bind from tree parameters or evaluators, never from a task's instance data, so a native condition fixture needs one of those as its source. After applying, `compile`, re-read `get_node_bindings` and check PIE with `get_runtime_state`. Below UE 5.8 both inspection and replacement return `NOT_AVAILABLE`; do not emulate them with `dump_tree` and manual edits.

## Node Instance Value Editing

`set_node_properties {asset_path, node_id, properties, dry_run, compile, save, expected_fingerprint}` edits selected stored values of one node's instance data. It keeps the node, its type, its bindings and every unaddressed sibling field, and it never runs validation fixups. `properties` maps dot-delimited instance paths to JSON values.

```python
statetree_cmd(command="set_node_properties", params={
    "asset_path": "/Game/AI/ST_Guard",
    "node_id": node_id,                    # the editor node GUID inspection reports
    "properties": {"Label": "Investigating", "Offset.X": 25.0},
    "dry_run": True,
    "expected_fingerprint": fingerprint,
})
# read properties[].old_value/new_value/old_text/new_text, then repeat with dry_run False
```

Limits: paths traverse nested struct members only. Indexed paths (`Values[0]`), object-reference hops and instanced struct/property-bag hops are refused (`INVALID_FIELD`/`UNSUPPORTED_TYPE`). Sets, object/class/interface/weak/lazy/soft-object/delegate/field-path values, static array members, and structs/containers reaching one of those are `UNSUPPORTED_TYPE`. A leaf must be instance-editable; `PROPERTY_NOT_EDITABLE` names `EditConst`, `Transient`, `Deprecated` or `DisableEditOnInstance` (Blueprint-only members). A struct leaf is replaced whole: omitted members of that struct reset to their defaults.

Every requested property is staged before any write: one refused path returns the first failure's code in alphabetical path order with all failures in `failures[]` and changes nothing. `dry_run` never transacts, dirties or compiles. A requested `compile`/`save` failure restores the old values, cancels the transaction and reports `failed_phase`; a restore that cannot be verified returns `VERIFICATION_FAILED` with `asset_blocked:true` (quarantined).

## Current Boundary

Supported:

- StateTree asset CRUD and opt-in stored editor instance/parameter/binding inspection
- Per-node binding report (`get_node_bindings`) and Blueprint-to-native node replacement (`replace_node`), UE 5.8+
- Node authoring (`add_node`, `move_node`, `remove_node`) in every node slot, UE 5.8+
- Value-only node instance data edits (`set_node_properties`): scalars, text, enums, tags, safe structs, arrays and maps
- Property and delegate binding authoring (`add_binding`, `remove_binding`), UE 5.8+
- Running-component report in PIE (`get_runtime_state`)
- State hierarchy and paths
- State tags and whitelisted state properties
- Transitions: target kinds, delay, required event, delegate listener, reactivation, payloads
- Gameplay Tag validation
- Structure validation and compile diagnostics

Not supported:

- `replace_node` inside `statetree_compose`, and rollback of committed update-mode steps
- Parameter bag editing
- Output bindings and property-function binding creation
- Porting Blueprint node logic into native code
- Object-reference, instanced-subobject/instanced-struct, set, static-array and indexed-element instance values
