# Blueprint Patterns

Best practices and patterns for Blueprint development with UnrealCortex.

## Blueprint Types

| Type | Use When | Parent Class |
|------|----------|--------------|
| Actor Blueprint | Placeable entity in the world | `AActor` or custom C++ base |
| Component Blueprint | Reusable behavior attached to actors | `UActorComponent` or custom C++ base |
| Function Library | Static utility functions | `UBlueprintFunctionLibrary` |
| Interface | Shared contract between unrelated classes | `UInterface` |
| Widget Blueprint | UI screen or component | `UUserWidget` or custom C++ base |

### Creating Blueprints with Custom C++ Parents

Use the `parent_class` parameter to inherit from project-specific C++ base classes:

**Short name (recommended for project classes):**
```python
blueprint_cmd(command="create", params={
    "name": "BP_SpecializedActor",
    "path": "/Game/Blueprints",
    "parent_class": "MyGameActor"  # Resolves to project's C++ class
})
```

**Full class path (for disambiguation):**
```python
blueprint_cmd(command="create", params={
    "name": "BP_SpecializedActor",
    "path": "/Game/Blueprints",
    "parent_class": "/Script/MyGame.MyGameActor"
})
```

**Auto-detection:** Widget subclasses are automatically detected and create WidgetBlueprints. Interface and FunctionLibrary types are also inferred from parent class hierarchy.

**Common use cases:**
- Game-specific base classes: `AMyGameCharacter`, `AMyGameWeapon`, `UMyInventoryComponent`
- Engine framework classes: `AGameModeBase`, `APlayerController`, `APawn`
- Specialized components: `USceneComponent`, `UPrimitiveComponent`, `UWidgetComponent`

**When `parent_class` is provided, the `type` parameter is ignored.** The Blueprint type is inferred automatically from the parent class.

## Naming Conventions

| Type | Pattern | Example |
|------|---------|---------|
| Actor | `BP_{Category}_{Name}` | `BP_Pickup_HealthPotion` |
| Component | `BPC_{Name}` | `BPC_InventoryManager` |
| Function Library | `BPFL_{Name}` | `BPFL_MathUtils` |
| Interface | `BPI_{Name}` | `BPI_Interactable` |
| Widget | `WBP_{ScreenName}` | `WBP_MainMenu` |

## Variable Best Practices

- Assign categories: Gameplay, Config, State, Internal
- Mark designer-tunable variables as `Exposed`
- Use meaningful names, not `NewVar_0`
- Group related variables into structs when >5 related fields

## Graph Complexity Guidelines

| Node Count | Action |
|-----------|--------|
| 1-20 | Fine as-is |
| 20-50 | Consider splitting into functions |
| 50+ | Must split — too complex for single graph |
| 100+ | Consider C++ migration for core logic |

## MCP Tool Workflows

### Create Blueprint with Custom C++ Parent
```python
# Create Blueprint inheriting from custom C++ base class
blueprint_cmd(command="create", params={
    "name": "BP_CustomEnemy",
    "path": "/Game/Blueprints/Enemies",
    "parent_class": "AEnemyBase"  # Your C++ base class
})
# Returns: {"asset_path": "/Game/Blueprints/Enemies/BP_CustomEnemy", "parent_class": "EnemyBase", "type": "Actor"}

# Add Blueprint-specific variables
blueprint_cmd(command="add_variable", params={
    "asset_path": "/Game/Blueprints/Enemies/BP_CustomEnemy",
    "name": "PatrolRadius",
    "type": "float",
    "default_value": "500.0",
    "category": "AI"
})

# Compile and save
blueprint_cmd(command="compile", params={"asset_path": "/Game/Blueprints/Enemies/BP_CustomEnemy"})
blueprint_cmd(command="save", params={"asset_path": "/Game/Blueprints/Enemies/BP_CustomEnemy"})
```

**Why use custom C++ parents:**
- Inherit optimized C++ logic (tick functions, collision handling, networking)
- Blueprint only adds designer-tunable overrides (patrol radius, visual mesh, sounds)
- Best of both worlds: performance + iteration speed

### Create Blueprint with Structure
```
blueprint_cmd(command="create") -> blueprint_cmd(command="add_variable") xN -> blueprint_cmd(command="add_function") xN -> blueprint_cmd(command="compile") -> blueprint_cmd(command="save")
```

### Create Fully Functional Blueprint (Automated)

Prefer `blueprint_compose` for creating from scratch — it runs all steps atomically.
For manual step-by-step construction:
```
blueprint_cmd(command="create")
  -> blueprint_cmd(command="add_variable") xN
  -> graph_cmd(command="add_node") xN                  # Add function call nodes
  -> graph_cmd(command="connect") xN                   # Wire execution and data flow
  -> graph_cmd(command="set_pin_value") xN             # Set input values on nodes
  -> graph_cmd(command="auto_layout")                  # Auto-arrange node positions
  -> blueprint_cmd(command="compile")
  -> blueprint_cmd(command="save")
```

Before editing an existing graph, call `graph_cmd(command="list_graphs")` and check
the returned top-level `kind`. Delegate graphs are readable but not mutable through
generic graph edit commands. Interface implementation graphs are mutable.

### Typed FText Pin Mutation

Text identity is structural: an FText write is a tagged default on the exact input pin, never a
JSON-encoded string. Both forms live inside one previewed and approved `graph.apply_patch` envelope
(`resources/typed-blueprint-authoring.md`); a single isolated pin may also use
`graph_cmd(command="set_pin_value", ...)`.

```json
// A new call node with a StringTable-backed FText input, inside the patch envelope.
{
  "nodes": [{
    "client_id": "print_text",
    "node_class": "CallFunction",
    "params": {"function_name": "KismetSystemLibrary.PrintText"},
    "defaults": {
      "InText": {"kind": "text", "table_id": "/Game/UI/ST_UI.ST_UI", "key": "Mail.Button.Pay"}
    }
  }],
  "connections": [],
  "pin_updates": [],
  "dry_run": true,
  "compile": true,
  "save": false
}
```

```json
// An existing node's input pin, rewritten in the same envelope.
{"node_guid": "<from a read>", "pin": "InText",
 "default": {"kind": "text", "table_id": "/Game/UI/ST_UI.ST_UI", "key": "Mail.Button.Pay"}}
```

A `kind: "text"` default accepts exactly one encoding: `literal`, `table`/`table_id` plus `key`, or
the full FText descriptor under `value`. Mixing `literal` with a table reference, or a table without a
key, fails preflight. The readback compares the canonical table id plus key, never display text.

### graph_cmd add_node — Node Class Short Names

When calling `graph_cmd(command="add_node")` or specifying nodes in `blueprint_compose`, use these short names:

| Short Name | UK2Node Class | Params Required |
|-----------|--------------|-----------------|
| `Event` | `UK2Node_Event` | `{"function_name": "ClassName.FunctionName"}` e.g. `"Actor.ReceiveBeginPlay"` |
| `CustomEvent` | `UK2Node_CustomEvent` | none |
| `Self` | `UK2Node_Self` | none |
| `Knot` | `UK2Node_Knot` | none |
| `MakeArray` | `UK2Node_MakeArray` | none |
| `CallFunction` | `UK2Node_CallFunction` | `{"function_name": "ClassName.FunctionName"}` |
| `Branch` | `UK2Node_IfThenElse` | none — outputs: `True`, `False` |
| `Sequence` | `UK2Node_ExecutionSequence` | none — outputs: `then 0`, `then 1`, etc. |
| `VariableGet` | `UK2Node_VariableGet` | `{"variable_name": "X"}`, `variable_class`/`owner_class` optional, `context` optional: `self` (default for members on the Blueprint's own hierarchy, hidden Target pin) or `external` (visible Target pin for another instance) |
| `VariableSet` | `UK2Node_VariableSet` | `{"variable_name": "X"}`, same optional params as `VariableGet` |
| `Timeline` | `UK2Node_Timeline` | `{"timeline_name": "MyTimeline"}` — required, returns `TimelineNameRequired` if missing |
| `SpawnActor` | `UK2Node_SpawnActorFromClass` | none |
| `CastTo` | `UK2Node_DynamicCast` | `{"class": "Pawn"}` — required for usable automated cast nodes. `{"target_class": "Pawn"}` is accepted as a compatibility alias, but new callers should use `class`. |
| `MacroInstance` | `UK2Node_MacroInstance` | `{"macro_path": "/Game/Path/MacroLibrary.MacroName"}` — required, returns `MacroPathRequired` if missing |
| `SwitchEnum` | `UK2Node_SwitchEnum` | none |
| `SwitchString` | `UK2Node_SwitchString` | none |
| `SwitchInteger` | `UK2Node_SwitchInteger` | none |
| `AddDelegate` / `BindEvent` | `UK2Node_AddDelegate` | `{"delegate_name": "OnTakeAnyDamage", "delegate_class": "Actor"}` — `delegate_class` optional (omit for self-context). Pins: execute, then, self (Target), Delegate (Event) |
| `RemoveDelegate` / `UnbindEvent` | `UK2Node_RemoveDelegate` | same as AddDelegate. Pins: execute, then, self (Target), Delegate (Event) |
| `ClearDelegate` / `UnbindAllEvents` | `UK2Node_ClearDelegate` | same as AddDelegate but no Delegate pin. Pins: execute, then, self (Target) |
| `CreateDelegate` / `CreateEvent` | `UK2Node_CreateDelegate` | `{"function_name": "MyHandler"}` — bare name, NOT `ClassName.Function` format. Pins: self (Object), OutputDelegate (Event). Not a CustomEvent — creates a delegate object referencing a function |
| `Composite` | `UK2Node_Composite` | none — creates a collapsed composite subgraph. Read back `subgraph_name` from the `get_subgraph` or `list_graphs` (`include_subgraphs`) output, then use it as `subgraph_path` to edit nodes inside the composite. |
| `PropertyAccess` | `K2Node_PropertyAccess` | `{"path": ["GetOwningActor", "bHidden"]}` — Animation Blueprints only (not child Anim Blueprints or macro graphs); segments are properties (`Name[N]` for array elements) or getter functions; output `Value` |

**Removed short names** — no longer accepted: `FunctionEntry`, `FunctionResult`, `ForEachLoop`. For ForEach loops use `CallFunction` with `function_name: "KismetArrayLibrary.Array_ForEach"`.

**Unknown short names** return an explicit error listing all valid names — there is no silent fallback to `StaticLoadClass`.

**UK2Node_Event parameter format:** `"function_name"` must be `"ClassName.FunctionName"`. The class must exist in the engine and the function must be defined on it. Invalid class or function name returns `InvalidField` error.

**Sequence node outputs:** `"then 0"`, `"then 1"` etc. (space before number, not underscore).

**Example: Hello World Blueprint**
```python
# 1. Create Actor Blueprint
blueprint_cmd(command="create", params={"name": "BP_HelloWorld", "path": "/Game/Blueprints", "type": "Actor"})

# 2. Add Delay node
graph_cmd(command="add_node", params={
    "asset_path": "/Game/Blueprints/BP_HelloWorld",
    "node_class": "CallFunction",
    "params": {"function_name": "KismetSystemLibrary.Delay"},
    "position": {"x": 300, "y": 0}
})
# Returns: {"node_id": "K2Node_CallFunction_0"}

# 3. Add Print String node
graph_cmd(command="add_node", params={
    "asset_path": "/Game/Blueprints/BP_HelloWorld",
    "node_class": "CallFunction",
    "params": {"function_name": "KismetSystemLibrary.PrintString"},
    "position": {"x": 600, "y": 0}
})
# Returns: {"node_id": "K2Node_CallFunction_1"}

# 4. Connect nodes: BeginPlay → Delay → PrintString
graph_cmd(command="connect", params={
    "asset_path": "/Game/Blueprints/BP_HelloWorld",
    "source_node": "K2Node_Event_0", "source_pin": "then",
    "target_node": "K2Node_CallFunction_0", "target_pin": "execute"
})

graph_cmd(command="connect", params={
    "asset_path": "/Game/Blueprints/BP_HelloWorld",
    "source_node": "K2Node_CallFunction_0", "source_pin": "then",
    "target_node": "K2Node_CallFunction_1", "target_pin": "execute"
})

# 5. Set input values (makes Blueprint functional!)
graph_cmd(command="set_pin_value", params={
    "asset_path": "/Game/Blueprints/BP_HelloWorld",
    "node_id": "K2Node_CallFunction_0",
    "pin_name": "Duration",
    "value": "5.0"
})

graph_cmd(command="set_pin_value", params={
    "asset_path": "/Game/Blueprints/BP_HelloWorld",
    "node_id": "K2Node_CallFunction_1",
    "pin_name": "InString",
    "value": "Hello World"
})

# 6. Compile and save
blueprint_cmd(command="compile", params={"asset_path": "/Game/Blueprints/BP_HelloWorld"})
blueprint_cmd(command="save", params={"asset_path": "/Game/Blueprints/BP_HelloWorld"})
```

**Result:** Fully functional Blueprint that prints "Hello World" 5 seconds after BeginPlay — no manual editing required!

### Configure Class Defaults (CDO)
```
blueprint_cmd(get_class_defaults, blueprint_path)                 ← discover settable property METADATA (paged, no values)
→ blueprint_cmd(set_class_defaults, blueprint_path, properties)   ← set defaults (auto-compiles; saves only with save=true)
```

**Example: Configure a Character Blueprint**
```python
# 1. Discover available properties — metadata only, one page (default limit 100).
#    For values, pass include_values=true; to page, follow discovery_pagination.next_offset.
blueprint_cmd(command="get_class_defaults", params={"blueprint_path": "/Game/Blueprints/BP_Enemy"})

# 2. Set multiple defaults in one call
blueprint_cmd(command="set_class_defaults", params={
    "blueprint_path": "/Game/Blueprints/BP_Enemy",
    "properties": {
        "MaxHealth": 100.0,
        "MovementSpeed": 400.0,
        "AttackDamage": 25.0,
        "DefaultInputAction": "/Game/Input/IA_EnemyAI"
    }
})
# Every property result carries `changed`; the value echo depends on `echo`
# (default "diff": no echo when unchanged, `changes` for a struct root, a previous/new pair for a scalar)
# Auto-compiles by default; saves only with "save": true (the response always reports `saved`)
```

For component object-reference properties, bare component names are accepted when
unambiguous. If a name collides with inherited members, use the qualified candidate from
`AMBIGUOUS_COMPONENT_REFERENCE`, for example `"OpenSeq": "OpenSeq@self"`. Adoptable
`analyze_for_migration.scs_collisions` recommendations already emit this qualified form.

**Example: Read specific defaults**
```python
blueprint_cmd(command="get_class_defaults", params={
    "blueprint_path": "/Game/Blueprints/BP_Enemy",
    "properties": ["MaxHealth", "MovementSpeed"]
})
```

### Configure Timeline
```
blueprint_compose (with Timeline node) -> blueprint_cmd(command="configure_timeline", params={...}) -> blueprint_cmd(command="compile")
```

**Example: Float track for door open animation**
```python
blueprint_cmd(command="configure_timeline", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "timeline_name": "OpenTimeline",
    "length": 1.5,
    "loop": False,
    "tracks": [
        {
            "type": "float",
            "name": "OpenAmount",
            "keys": [
                {"time": 0.0, "value": 0.0},
                {"time": 0.75, "value": 0.8},
                {"time": 1.5, "value": 1.0}
            ]
        }
    ]
})
```

### Configure Component Defaults
```
blueprint_cmd(command="create", params={...}) → blueprint_cmd(command="add_scs_component", params={...}) → blueprint_cmd(command="set_component_defaults", params={...})
```

**Example: Create an owned StaticMeshComponent, then set mesh, material, transform, and visibility**
```python
create_result = blueprint_cmd(command="create", params={
    "name": "BP_Barrel",
    "path": "/Game/Blueprints",
    "type": "Actor"
})

component_result = blueprint_cmd(command="add_scs_component", params={
    "asset_path": "/Game/Blueprints/BP_Barrel",
    "component_class": "StaticMeshComponent",
    "component_name": "OwnedStaticMesh",
    "parent_component": "DefaultSceneRoot",
    "compile": False
})

owned_component_name = component_result["variable_name"]

defaults_result = blueprint_cmd(command="set_component_defaults", params={
    "asset_path": "/Game/Blueprints/BP_Barrel",
    "component_name": owned_component_name,
    "properties": {
        "StaticMesh": "/Game/Meshes/SM_Barrel.SM_Barrel",
        "OverrideMaterials[0]": "/Game/Materials/MI_Barrel_Rusty.MI_Barrel_Rusty",
        "RelativeLocation": {"X": 100, "Y": 0, "Z": 50},
        "RelativeRotation": {"Pitch": 0, "Yaw": 90, "Roll": 0},
        "bVisible": False
    },
    "compile": True,
    "save": False
})
```

`set_component_defaults` only mutates owned SCS component templates, such as components created
with `add_scs_component`. It does not mutate inherited or native parent components — targeting a
native component returns `COMPONENT_NOT_FOUND` guiding to `set_class_defaults` (`<PropertyName>.<Field>`),
and targeting an inherited SCS component points to `set_component_defaults` on the owning parent
Blueprint. Inspect `partial_failure` and `errors[]` even when the command succeeds. Relative Blueprint
paths default to `/Game`; absolute mounted paths are valid when the root is project-owned and writable.

**Array property syntax:** `PropertyName[N]` is supported for indexed object-reference array slots
such as `OverrideMaterials[0]`; it is not generic arbitrary-array editing.

### Add an SCS Component

Use `blueprint_cmd(command="add_scs_component")` to add a component to a Blueprint's Components panel (SCS).

```python
# Add a StaticMeshComponent as a child of DefaultSceneRoot
blueprint_cmd(command="add_scs_component", params={
    "asset_path": "/Game/Blueprints/BP_JumpPad",
    "component_class": "StaticMeshComponent",
    "component_name": "JumpPadMesh",
    "parent_component": "DefaultSceneRoot",
    "compile": True
})
# Returns: {"variable_name": "JumpPadMesh", "component_class": "StaticMeshComponent", "is_scene_component": true, ...}
```

**Important:** Always use the returned `variable_name` for subsequent calls — the engine may deduplicate names. Only SceneComponent subclasses can specify `parent_component`.

**Typical workflow:** `add_scs_component` → `set_component_defaults` (set object-reference properties like StaticMesh asset).

### Remove an SCS Component

Use `blueprint_cmd(command="remove_scs_component")` to delete a component from a Blueprint's Components panel (SCS). Typical use: after migrating a Blueprint-layer component to a C++ `CreateDefaultSubobject` declaration.

```python
# Remove a component by its variable name
blueprint_cmd(command="remove_scs_component", params={
    "asset_path": "/Game/Blueprints/BP_JumpPad",
    "component_name": "StaticMeshComponent0",
    "compile": True
})
# Returns: {"removed_component": "StaticMeshComponent0", "compiled": true, "compile_status": "UpToDate"}
```

**Child promotion:** Children of the removed node are automatically re-parented to its parent — no children are lost.

**Validation:**
- Only valid on Actor-based Blueprints (those with a SimpleConstructionScript). Component and Widget Blueprints have no SCS and return `InvalidField`.
- If `component_name` is not found in the SCS, returns `ComponentNotFound`.
- Dirty top-level template differences are reported in `diff`.
- Dirty instanced sub-object loss returns `POTENTIAL_DATA_LOSS` with `required_acknowledgment`.
  Retry only after user confirmation by passing that exact array as `acknowledged_losses`;
  use `force: True` only as an explicit override.
- Compile failure returns `COMPILE_FAILED` and rolls back the removal before save.

### Rename an SCS Component

Use `blueprint_cmd(command="rename_scs_component")` when SCS migration analysis reports a
blocking name collision or a C++ constructor name would collide with an existing SCS node.

```python
blueprint_cmd(command="rename_scs_component", params={
    "asset_path": "/Game/Blueprints/BP_JumpPad",
    "old_name": "StaticMeshComponent0",
    "new_name": "JumpPadMesh",
    "compile": True
})
```

The command validates owned/inherited SCS nodes, Blueprint variables, inherited UPROPERTY
names, timeline references, and dependent Blueprint shadowing. Compile failure returns
`COMPILE_FAILED` and rolls back the rename.

**Typical post-migration workflow:**

```
compile_new_cpp_class
  → rebuild_project
  → blueprint_cmd(command="reparent", dry_run first) → blueprint_cmd(command="adopt_native_member") for variables the C++ class now declares (cleanup_migration only for migrated function graphs and variables that are not moved)
  -> blueprint_cmd(command="remove_scs_component") (for each component now declared in C++ constructor)
  -> blueprint_cmd(command="compile")
```

### Add / Remove Interface

```python
# Add a Blueprint interface
blueprint_cmd(command="add_interface", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "interface_path": "/Game/Interfaces/BPI_Interactable",
    "compile": True
})
# Returns: {"interface_name": "BPI_Interactable_C", "stub_functions": ["ExecuteInteraction", "CanInteract"], ...}

# Add a C++ interface (short name)
blueprint_cmd(command="add_interface", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "interface_path": "BlendableInterface",
    "compile": True
})

# Remove an interface: preserve_implementations is REQUIRED; preview first
blueprint_cmd(command="remove_interface", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "interface_path": "/Game/Interfaces/BPI_Interactable",
    "preserve_implementations": True,   # keep graphs as functions / events as custom events; False deletes the graphs and removes each event with its island (nodes another live entry also reaches are kept)
    "dry_run": True,
})
# Returns: functions[{function, implementation, node_count, disposition, in_asset_callers; with preserve_implementations False also removed_node_guids and retained_node_guids[{node_guid, reason}]}], validation_hash, fingerprint_before
# Apply: the same call with dry_run False and expected_validation_hash (expected_fingerprint = fingerprint_before is optional, checked when supplied)

# Replace one interface with another in one guarded transaction (graphs are adopted, body node GUIDs kept)
blueprint_cmd(command="replace_interface", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "old_interface": "/Game/Interfaces/BPI_Interactable",
    "new_interface": "/Script/MyGame.InteractableInterface",
    "function_map": [{"from": "Interact", "to": "Interact",
                      "pin_map": [{"entry": "input", "from_pin": "Caller", "to_pin": "Instigator"}]}],
    "dry_run": True,
})
# Apply with dry_run False + expected_validation_hash (expected_fingerprint optional); refuses while this asset still calls the old
# interface (run graph.apply_patch retarget_calls first). Implementers and callers of one BPI migrate in ONE reviewed wave:
# see resources/cpp-migration.md "Interface and user-type replacement".
```

**Interface path formats:** Blueprint asset path (`/Game/Interfaces/BPI_X`), C++ short name (`BlendableInterface`), or I-prefixed (`IBlendableInterface`) for `add_interface`/`remove_interface`; `replace_interface` takes class or asset paths (`/Script/Module.Name` for a native interface).

**Validation:**
- Adding an already-implemented interface → `InvalidOperation`
- Removing a non-implemented interface → `InvalidOperation`
- Non-interface class → `InvalidOperation`
- Unresolvable class → `ClassNotFound`
- `remove_interface` without `preserve_implementations` or with a non-boolean → `INVALID_FIELD`; apply without the dry run's `expected_validation_hash` → `STALE_PRECONDITION` (`expected_fingerprint` is optional and checked when supplied)
- `replace_interface` refusals (`INVALID_OPERATION`): old interface not implemented, new already implemented, an implemented function missing from `function_map`, incomplete `pin_map`, an in-asset caller of the old interface, a derived Blueprint overriding a mapped function

### Configure Tick Settings
```
blueprint_cmd(set_tick_settings, asset_path, start_with_tick_enabled, tick_interval) → auto-compiles
```

**Example: Enable tick on an Actor Blueprint**
```python
blueprint_cmd(command="set_tick_settings", params={
    "asset_path": "/Game/Blueprints/BP_Enemy",
    "start_with_tick_enabled": True,
    "tick_interval": 0.1,
    "compile": True,
    "save": False
})
# Returns: {"can_ever_tick": true, "start_with_tick_enabled": true, "tick_interval": 0.1, "compiled": true, "saved": false}
```

**Smart auto-set:** Setting `start_with_tick_enabled: true` automatically forces `can_ever_tick: true`. Only Actor-based Blueprints support tick settings.

### Configure Replication Settings
```
blueprint_cmd(set_replication_settings, asset_path, replicates, net_dormancy, ...) → auto-compiles
```

**Example: Enable replication on an Actor Blueprint**
```python
blueprint_cmd(command="set_replication_settings", params={
    "asset_path": "/Game/Blueprints/BP_NetworkedActor",
    "replicates": True,
    "replicate_movement": True,
    "net_dormancy": "DORM_Awake",
    "compile": True,
    "save": False
})
# Returns: {"replicates": true, "replicate_movement": true, "net_dormancy": "DORM_Awake", "net_use_owner_relevancy": false, ...}
```

**Valid `net_dormancy` values:** `DORM_Never`, `DORM_Awake`, `DORM_DormantAll`, `DORM_DormantPartial`, `DORM_Initial`. Invalid values return `InvalidValue` with the valid list.

### Reparent Blueprint
```
blueprint_cmd(reparent, asset_path, new_parent, dry_run?, expected_fingerprint?, compile?, save?, acknowledged_collisions?, report_path?)
```

`reparent` is guarded: run it with `dry_run: true` first. The dry run returns the collision preflight (`variable`, `function`, `scs`, `interface_overlap`), `required_acknowledgment`, the CDO delta and a `fingerprint`; it mutates and dirties nothing. Apply passes the acknowledgement keys back unchanged in `acknowledged_collisions`. It compiles with the editor's reparent flags (the new native parent's defaults win, `compile` defaults to true), saves only with `save: true` (requires compile), and reports `reparented: true` only after readback. A compile error or readback mismatch restores the Blueprint.

**Example: Migrate to C++ base class**
```python
blueprint_cmd(command="reparent", params={
    "asset_path": "/Game/Blueprints/BP_Enemy",
    "new_parent": "/Script/MyGame.AEnemyBase",   # full path; a short name must be unique
    "dry_run": True,
})
blueprint_cmd(command="reparent", params={
    "asset_path": "/Game/Blueprints/BP_Enemy",
    "new_parent": "/Script/MyGame.AEnemyBase",
    "expected_fingerprint": fingerprint,           # from the dry run
    "acknowledged_collisions": required_acknowledgment,
})
```

**Example: Reparent to another Blueprint**
```python
blueprint_cmd(command="reparent", params={
    "asset_path": "/Game/Blueprints/BP_SpecialEnemy",
    "new_parent": "/Game/Blueprints/BP_EnemyBase"  # Blueprint asset path
})
```

**Resolution order:** Blueprint asset path, then full class path, then unique short name. A short name that matches several classes refuses `AMBIGUOUS_CLASS` with every candidate; a family change refuses `INVALID_PARENT_CLASS`; blocking collisions refuse `NAME_COLLISION`; unacknowledged losses (including `save_game:<n>`) refuse `POTENTIAL_DATA_LOSS`.

**Moving a variable into the native parent:** do not remove it. Use `adopt_native_member` (`mappings: [{bp_variable, native_property}]`, `dry_run` first): nodes are retargeted instead of destroyed, defaults and placed-instance values are carried, and a rename needs a `[CoreRedirects]` property redirect (`MISSING_PROPERTY_REDIRECT` returns the line). Hand an SCS component to an inherited one with `adopt_scs_into_native`, swap a component class in place with `swap_scs_component_class`, and rename a member with `rename_member`. Full workflow and parameters: `resources/cpp-migration.md`, "Guarded native member adoption".

**Validation:**
- Returns error if Blueprint already has the specified parent
- Returns `InvalidParentClass` if the class cannot be resolved
- Returns `BlueprintNotFound` if the asset path is invalid

### Navigate Composite Subgraphs

Composite subgraphs (`UK2Node_Composite`) are collapsed regions inside a Blueprint graph. All graph tools accept an optional `subgraph_path` parameter to target nodes inside composites.

**Discover composites in a Blueprint:**
```python
# Method A: include_subgraphs on list_graphs
graph_cmd(command="list_graphs", params={
    "asset_path": "/Game/Blueprints/BP_Actor",
    "include_subgraphs": True
})
# Returns top-level graphs plus composite entries with:
#   "kind": "ubergraph" | "function" | "macro" | "delegate" | "interface_impl"
#   "owning_interface": "InterfaceClassName"  # interface_impl only
#   "parent_graph": "EventGraph"
#   "subgraph_path": "MyComposite"

# Method B: read subgraph_name from get_subgraph
graph_cmd(command="get_subgraph", params={
    "asset_path": "/Game/Blueprints/BP_Actor",
    "graph_name": "EventGraph"
})
# Composite nodes include: "subgraph_name": "MyComposite"
# Tunnel boundary nodes include: "is_tunnel_boundary": true
```

Graph targeting is currently name-based. If names collide across graph kinds, graph
commands resolve the first match. Prefer unique graph names until graph commands
support a stable graph reference or graph-kind discriminator.

**Read nodes inside a composite:**
```python
graph_cmd(command="get_subgraph", params={
    "asset_path": "/Game/Blueprints/BP_Actor",
    "graph_name": "EventGraph",
    "subgraph_path": "MyComposite"
})
```

**Add a node inside a composite:**
```python
graph_cmd(command="add_node", params={
    "asset_path": "/Game/Blueprints/BP_Actor",
    "node_class": "CallFunction",
    "params": {"function_name": "KismetSystemLibrary.PrintString"},
    "graph_name": "EventGraph",
    "subgraph_path": "MyComposite"
})
```

**Connect nodes inside a composite:**
```python
graph_cmd(command="connect", params={
    "asset_path": "/Game/Blueprints/BP_Actor",
    "source_node": "<tunnel_entry_id>",
    "source_pin": "then",
    "target_node": "<print_node_id>",
    "target_pin": "execute",
    "graph_name": "EventGraph",
    "subgraph_path": "MyComposite"
})
```

**Nested composites** — append path segments with dots (max 5 levels):
```python
graph_cmd(command="get_subgraph", params={
    "asset_path": "/Game/Blueprints/BP_Actor",
    "graph_name": "EventGraph",
    "subgraph_path": "OuterComposite.InnerComposite"
})
```

**Search recursively across composites (default behavior):**
```python
graph_cmd(command="search_nodes", params={
    "asset_path": "/Game/Blueprints/BP_Actor",
    "function_name": "PrintString"
})
# Results inside composites include "subgraph_path": "MyComposite"
```

**Authoring inside a composite** — a composite's graph is a target like any other. Read the bound
graph with `graph.get_subgraph`, then take its locator from `graph.get_authoring_context`. Each
composite choice publishes the child's own `graph_guid`, `graph_kind`, and root-relative
`subgraph_path`; pass those values through unchanged:

```python
# Step 1: create the Blueprint and add the Composite node to EventGraph
blueprint_compose(
    name="BP_CompositeActor", path="/Game/Blueprints/",
    nodes=[
        {"name": "BeginPlay", "class": "Event", "params": {"function_name": "Actor.ReceiveBeginPlay"}},
        {"name": "MyComposite", "class": "Composite"},
    ],
    connections=[{"from": "BeginPlay.then", "to": "MyComposite.execute"}],
)

# Step 2: get the canonical asset object path and discover the child graph locator.
asset_path = "/Game/Blueprints/BP_CompositeActor.BP_CompositeActor"
authoring_context = graph_cmd(command="get_authoring_context", params={"asset_path": asset_path})
root_choice = next(
    choice for choice in authoring_context["graph_choices"]
    if choice["graph_kind"] == "ubergraph" and not choice.get("subgraph_path")
)
composite_choice = next(
    choice for choice in authoring_context["graph_choices"] if choice.get("subgraph_path")
)
composite_graph = graph_cmd(command="get_subgraph", params={
    "asset_path": asset_path,
    "graph_name": root_choice["graph_name"],
    "subgraph_path": composite_choice["subgraph_path"],
    "compact": False,
})
graph_ref = {
    "graph_guid": composite_choice["graph_guid"],
    "graph_kind": composite_choice["graph_kind"],
    "subgraph_path": composite_choice["subgraph_path"],
}

# Select the tunnel entry and its paired exec output from the live readback.
tunnel_entry = next(
    node for node in composite_graph["nodes"]
    if node.get("is_tunnel_boundary") and any(
        pin["direction"] == "output" and pin["type"] == "exec"
        for pin in node["pins"]
    )
)
tunnel_exec_output = next(
    pin for pin in tunnel_entry["pins"]
    if pin["direction"] == "output" and pin["type"] == "exec"
)
graph_cmd(command="apply_patch", params={
    "asset_path": asset_path,
    "target": {"graph_ref": graph_ref},
    "patch_id": "<caller-generated UUID>",
    "expected_fingerprint": authoring_context["fingerprint"],
    "nodes": [
        {"client_id": "print_msg", "node_class": "CallFunction",
         "params": {"function_name": "KismetSystemLibrary.PrintString"},
         "defaults": {"InString": {"kind": "string", "value": "Inside composite!"}}},
    ],
    "connections": [
        {"from": {"node_guid": tunnel_entry["node_guid"], "pin": tunnel_exec_output["name"]},
         "to": {"client_id": "print_msg", "pin": "execute"}},
    ],
    "pin_updates": [],
    "dry_run": True, "compile": True, "save": False,
})
```

Then send the identical intent with `dry_run=False` and the preview's `validation_hash`.

**Safety rules:**
- Tunnel boundary nodes (`is_tunnel_boundary: true`) are structural — never delete or rewire them
- Composite names must not contain dots (the path separator)
- The v1 patch target is `graph_ref` only: `graph_guid` names the target graph itself and `subgraph_path`, when supplied, must equal that target's root-relative path. Pass the locator you discovered through unchanged — substituting another graph's GUID, or a root GUID with a child's path, is refused (`INVALID_FIELD`)
- Each request targets a single graph or composite level — preview and apply twice to touch two

**Error codes:**
- `SUBGRAPH_NOT_FOUND` / `SUBGRAPH_DEPTH_EXCEEDED` — from the read/inspection route (`get_subgraph`, name-plus-path); the guarded patch route instead refuses an unmatched target identity with `GRAPH_NOT_FOUND` and a mismatched GUID/path pair with `INVALID_FIELD`

### Review Blueprint
```
blueprint_cmd(command="get_info") → graph_cmd(command="list_graphs") → graph_cmd(command="get_subgraph") per graph → assess complexity
```

`blueprint_cmd(command="graph_metrics")` reports the live logic budget per entry (functional nodes, conditionals, unreachable nodes) and is the complexity signal to prefer over raw node counts. `totals` also carries `entry_nodes`, `result_nodes` and `all_nodes` (every authored node of the Blueprint's own graphs, collapsed bodies included); pass `asset_paths` instead of `asset_path` to measure several Blueprints in one call (`{assets: [...], count}`). An entry with `max_getter_fanout` above 1 has a variable getter feeding several consumers: `graph_cmd(command="split_getter", params={"asset_path": ..., "node_id": ..., "dry_run": True})` gives each extra consumer its own get node. To list every get/set of one variable with the entries that reach it, use `blueprint_cmd(command="find_variable_references", params={"asset_path": ..., "variable": ...})`.

**`get_info` behavior:** `include_inherited` now defaults to `false`, so the `functions` array lists the functions defined on the Blueprint itself. Pass `include_inherited: true` to also list inherited C++ functions; when they are listed, every entry carries `source: "blueprint"`/`"inherited"` (compact included) so the two stay distinguishable. For the full signature of an inherited C++ function use `reflect_cmd(command="class_detail", params={"class_name": <class>, "detail": "full"})` from the Reflect domain. `get_info` also returns `interfaces: [{name, path, is_blueprint, implementation_graphs}]` for the interfaces the Blueprint itself implements (parent-inherited ones are not listed). For Widget Blueprints it reports the UMG compiler's tick prediction: `tick_frequency` (`Auto`/`Never`), `tick_prediction` (`WontTick`/`OnDemand`/`WillTick`) and `tick_prediction_reason` (empty or `Script|Native|Anim|Latent`). A reparent to a native parent without `DisableNativeTick` therefore shows up as `WillTick`/`Native`; `graph_metrics.has_tick` only measures Blueprint Tick events and stays false in that case.

### Compact Serialization — Default Behavior of Graph Reads

`get_subgraph`, `search_nodes`, and `blueprint_cmd` `get_info` accept an optional `compact` boolean parameter, **default `true`**. Compact mode trims fields that AI agents rarely need, reducing response size by ~25-35% on a typical 30-node EventGraph.

**What gets stripped with `compact=true`:**

| Command | Stripped fields |
|---------|-----------------|
| `get_subgraph` | `position`, `node_class`, `pin_count`, hidden pins with no connections/defaults; surviving pins drop pin `category` (duplicate of `type`), empty `subcategory`/`sub_category_object`, `container_type: none`, `is_connected`/`is_reference`/`is_const`/`is_advanced`/`is_hidden: false`, and empty `default_value` |
| `search_nodes` | `node_class` (search results never included positions) |
| `blueprint_cmd` `get_info` | empty `inputs` / `outputs` arrays on functions; `source` is kept whenever `include_inherited=true` (compact without inherited omits it) |

**Pin skip predicate** (applies only to `get_subgraph`): a pin is excluded when ALL of these hold — `bHidden`, no `LinkedTo` connections, empty `DefaultValue`, empty `DefaultTextValue`, `DefaultObject == nullptr`. This preserves meaningful hidden class-reference pins (e.g. a hidden `WorldContextObject` pin with a non-null default).

**Preserved in every mode:** node `id`/`name`, node `class`, `display_name`, `connections`, pin `name`/`direction`/`type`. Compact mode never strips information needed to understand graph semantics — only noise.

**Examples:**
```python
# Default (compact=true) — use this for most reads
graph_cmd(command="get_subgraph", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "graph_name": "EventGraph"
})

# Verbose (compact=false) — when you need positions or hidden pins
graph_cmd(command="get_subgraph", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "graph_name": "EventGraph",
    "compact": False
})

graph_cmd(command="get_subgraph", params={
    "asset_path": "/Game/Blueprints/BP_Door",
    "node_ids": ["K2Node_CallFunction_3"],
    "compact": False  # include hidden pins for full inspection
})
```

**When to prefer `compact: false`:**
- **BP→C++ migration Ground Truth Table** — need every pin (including hidden class references) to produce faithful C++
- **Auto-layout verification** — need `position` x/y to check node placement after layout
- **Functions inventory audit** — pass `include_inherited: true` to `blueprint_cmd` `get_info`; every entry then carries `source` (`"blueprint"`/`"inherited"`) even in compact mode, so you do not need `compact: false` for this
- **Test assertions** — when a test explicitly checks for stripped fields

**When `compact: true` (default) is correct:**
- Tracing execution flow (connections are preserved)
- Finding entry points with `search_nodes`
- Counting nodes in a graph (total count is returned at top level, unaffected by compact)
- Reading variable defaults and types via `blueprint_cmd` `get_info` (variables are not affected — only functions)

### Modify Existing Blueprint
```
blueprint_cmd(command="get_info") -> blueprint_cmd(command="add_variable"/"remove_variable"/"add_function") -> blueprint_cmd(command="compile") -> blueprint_cmd(command="save")
```

## Benchmark Tests

Blueprint MCP workflows are validated by the benchmark testing framework in `Plugins/UnrealCortex/MCP/tests/`:

| Test File | Coverage |
|-----------|----------|
| `test_e2e.py` | Blueprint CRUD lifecycle, variable/function ops, compilation, error cases |
| `test_mcp_scenarios.py` | Blueprint Lifecycle scenario (create + structure + graph wiring + compile) |
| `test_blueprint_composites.py` | `blueprint_compose` composite tool end-to-end |
| `test_class_defaults.py` | CDO get/set with auto-compile; save only with `save: true` |

Run to validate after modifying Blueprint MCP tools or C++ command handlers.

