# Level Patterns

Common patterns and workflows for level design with UnrealCortex MCP tools.

## Actor Lifecycle Workflows

### Spawn and Configure (use level_compose)
```
level_compose(operations=[{"op": "spawn", ..., "folder": "...", "properties": {...}}])
```

### Spawn and Attach (use level_compose)
```
level_compose(operations=[
    {"op": "spawn", "id": "parent", ...},
    {"op": "spawn", "id": "child", ...},
    {"op": "attach", "actor": "$ops[child].name", "parent": "$ops[parent].name"}
])
```

### Single Actor Quick Edit (individual tools OK)
```
level_cmd("set_transform") → level_cmd("set_actor_property") → level_cmd("save_level")
```

### Duplicate and Offset
```
level_cmd("find_actors", params={"pattern": "Wall*"}) → level_compose (duplicate × N, with offset) → level_cmd("save_level")
```

### Delete with Safety Check
```
level_cmd("get_actor") → level_cmd("delete_actor", params={"actor": "...", "confirm_class": "StaticMeshActor"}) → level_cmd("save_level")
```

### Place on a Surface (anchored spawn)

`location` alone places the actor pivot, which is not the geometric center for every mesh. Read the
target's world bounds, then anchor the spawned geometry to the point:

```
level_cmd("get_actor", params={"actor": "Disc"})
  → bounds.center, bounds.max.Z

level_cmd("spawn_actor", params={
    "class_name": "StaticMeshActor",
    "mesh": "/Engine/BasicShapes/Cube.Cube",
    "location": [disc_center_x, disc_center_y, disc_max_z],
    "anchor": "bottom_center"
})
```

`anchor` values: `pivot` (default), `center`, `bottom_center`, `top_center`. The reply carries the
final `bounds` and `pivot`, so no second read is needed. In `level_compose`, put the same `anchor`
on the spawn op. For an asset-level pivot question (before any actor exists), use
`get_mesh_info(mesh)` — its `local_bounds` are relative to the mesh pivot.

### Spawn into Sublevel
```
level_cmd("list_sublevels") → level_cmd("load_sublevel") (if needed) → level_cmd("spawn_actor", params={"class_name": "...", "level": "SublevelShortName"})
```

**Example: Spawn actor into a streaming sublevel**
```python
# Ensure sublevel is loaded
level_cmd(command="load_sublevel", params={"sublevel": "LVL_Cubic_Campus_BPs"})

# Spawn directly into the sublevel
level_cmd(command="spawn_actor", params={
    "class_name": "PointLight",
    "location": [100, 200, 300],
    "label": "CampusLight",
    "level": "LVL_Cubic_Campus_BPs"
})
```

**In level_compose:**
```python
level_compose(
    operations=[
        {"op": "spawn", "class": "PointLight", "label": "CampusLight",
         "location": [100, 200, 300], "level": "LVL_Cubic_Campus_BPs"}
    ],
    save=True
)
```

**Validation:** Sublevel must be loaded. Returns `InvalidValue` if sublevel not found or not loaded.

## Query Workflows

### Find Actors by Type
```
level_cmd("list_actors", params={"class": "PointLight"}) → review results
```

### Spatial Query
```
level_cmd("list_actors", params={"region": {"type": "sphere", "center": [0,0,0], "radius": 1000}}) → review nearby actors
```

### Paginated Listing
```
level_cmd("list_actors", params={"limit": 50, "offset": 0}) → level_cmd("list_actors", params={"limit": 50, "offset": 50}) → ...
```

### Wildcard Search
```
level_cmd("find_actors", params={"pattern": "*Door*"}) → level_cmd("get_actor") → review details
```

### Bounding Box Analysis
```
level_cmd("get_bounds", params={"folder": "Geometry", "include_actors": true}) → check scan_truncated is false, review the union extent and per-actor extents → plan new actor placement
```

## Organization Workflows

### Folder Organization
```
level_cmd("find_actors", params={"pattern": "Light*"}) → level_compose (modify × N, set folder "Lighting") → level_cmd("save_level")
```

### Actor Attachment
```
level_compose (spawn parent + spawn child + attach child to parent) → level_cmd("save_level")
```

### Grouping (Non-WP Levels Only)
```
level_cmd("list_actors", params={"tags": ["wall_section"]}) → level_cmd("group_actors") → level_cmd("save_level")
```

### Ungrouping
```
level_cmd("ungroup_actors", params={"group": "GroupActor_0"}) → level_cmd("save_level")
```

### Tagging
```
level_cmd("find_actors", params={"pattern": "*Destructible*"}) → level_compose (modify × N, set tags ["destructible", "physics"]) → level_cmd("save_level")
```

## Component Workflows

### Inspect Components
```
level_cmd("list_components", params={"actor": "..."}) → level_cmd("get_component_property", params={"actor": "...", "component": "...", "property": "..."})
```
`list_components` defaults to metadata only. Pass `include_properties=true` to read an inline snapshot of each
component's first 20 editable values (see the response reference below for the cap metadata). The `name` field is
the instance path prefix (`LightComponent0.Intensity`); an unambiguous component class name also works as the
prefix (`PointLightComponent.Intensity`, optionally `UPointLightComponent`). Two components of the same class
require the instance name (`AMBIGUOUS_COMPONENT` otherwise). `describe_class` lists a component class's full
admitted property set when the 20-value sample is not enough.

### Add and Configure Component
```
level_cmd("add_component", params={"actor": "...", "class": "PointLightComponent"}) → level_cmd("set_component_property", params={"actor": "...", "component": "...", "property": "Intensity", "value": 5000}) → level_cmd("save_level")
```

### Remove Instance Component
```
level_cmd("list_components", params={"actor": "..."}) → level_cmd("remove_component", params={"actor": "...", "component": "..."}) → level_cmd("save_level")
```

**Note:** Only `Instance` creation method components can be removed. `Native` and `SimpleConstructionScript` components are permanent.

## Streaming Workflows

### Level Info and Sublevels
```
level_cmd("get_info") → level_cmd("list_sublevels") → review level structure
```

### Load/Unload Sublevel
```
level_cmd("list_sublevels") → level_cmd("load_sublevel", params={"sublevel": "SubLevel_Interior"}) → level_cmd("list_actors") (verify loaded)
```

### Toggle Sublevel Visibility
```
level_cmd("set_sublevel_visibility", params={"sublevel": "SubLevel_Lighting", "visible": false})
```

### Data Layer Assignment (World Partition)
```
level_cmd("list_data_layers") → level_cmd("set_data_layer", params={"actors": ["Actor1", "Actor2"], "data_layer": "Gameplay"}) → level_cmd("save_level")
```

## PIE Runtime Workflows

The default `world` for actor commands is `"editor"`. Use `"pie"` while a play session is running;
without PIE the command returns `PIE_NOT_ACTIVE`.

### Spawn and move in PIE
```
editor_cmd(command="start_pie", params={"mode": "selected_viewport"}) → editor_cmd("get_pie_state")
level_cmd("spawn_actor", params={"class_name": "TargetPoint", "world": "pie", "location": [1200,2400,400], "label": "RuntimeTarget"})
level_cmd("set_transform", params={"actor": "RuntimeTarget", "world": "pie", "location": [1300,2400,450]})
level_cmd("find_actors", params={"pattern": "RuntimeTarget", "world": "pie"})
```

### Runtime screenshot camera
```
level_cmd("set_pie_view", params={"location": [800,1800,700], "rotation": [-20,45,0], "fov": 75})
editor_cmd("capture_screenshot", params={"output_path": "<project>/Saved/CortexScreenshots/runtime.png"})
```

The first call spawns a transient camera tagged `CortexPIEViewCamera`; later calls reuse it
(`reused: true`) and move it. `capture_screenshot` reports `view: "pie_game_camera"`.
PIE actors and the camera are destroyed when the session stops.

### Multi-actor PIE work
`level_compose` has no `world` parameter and remains editor-world only. Use
`core_cmd(command="batch_query", params={"commands": [...]})` with `world: "pie"` on each
`level.*` step (the batch's editor-world undo entry is preserved by the PIE transaction
scope), or call `level_cmd` individually for each spawn/modify/attach step.

### Cleanup
```
level_cmd("delete_actor", params={"actor": "RuntimeTarget", "world": "pie"})
editor_cmd(command="stop_pie")
```

`duplicate_actor` refuses `world: "pie"` (`INVALID_OPERATION`) because editor duplication depends on
editor selection/copy-paste state; spawn a new runtime actor instead.

## Scene Construction and Modification (level_compose)

### Multi-Actor Scene Creation

```python
level_compose(
    operations=[
        {
            "op": "spawn",
            "id": "sun",
            "class": "DirectionalLight",
            "rotation": [-45.0, 0.0, 0.0],
            "label": "Sun",
            "folder": "Lighting"
        },
        {
            "op": "spawn",
            "id": "sky",
            "class": "SkyLight",
            "location": [0.0, 0.0, 500.0],
            "label": "SkyLight",
            "folder": "Lighting"
        },
        {
            "op": "spawn",
            "id": "floor",
            "class": "StaticMeshActor",
            "location": [0.0, 0.0, 0.0],
            "scale": [10.0, 10.0, 1.0],
            "label": "Floor",
            "folder": "Geometry",
            "mesh": "/Engine/BasicShapes/Plane"
        }
    ],
    stop_on_error=True,
    save=True
)
```

### Scene with Attachments

```python
level_compose(
    operations=[
        {
            "op": "spawn",
            "id": "vehicle",
            "class": "StaticMeshActor",
            "location": [0.0, 0.0, 0.0],
            "label": "Vehicle_Body"
        },
        {
            "op": "spawn",
            "id": "turret",
            "class": "StaticMeshActor",
            "location": [0.0, 0.0, 100.0],
            "label": "Vehicle_Turret"
        },
        {
            "op": "attach",
            "actor": "$ops[turret].name",
            "parent": "$ops[vehicle].name"
        }
    ],
    stop_on_error=True,
    save=True
)
```

### Bulk Modification of Existing Actors

```python
level_compose(
    operations=[
        {"op": "modify", "actor": "Wall_North", "folder": "Geometry/Walls", "tags": ["wall"]},
        {"op": "modify", "actor": "Wall_South", "folder": "Geometry/Walls", "tags": ["wall"]},
        {"op": "modify", "actor": "Wall_East",  "folder": "Geometry/Walls", "tags": ["wall"]},
        {"op": "modify", "actor": "Wall_West",  "folder": "Geometry/Walls", "tags": ["wall"]}
    ],
    stop_on_error=False,
    save=True
)
```

### Mixed Create, Modify, Delete

```python
level_compose(
    operations=[
        {"op": "spawn", "id": "fill", "class": "PointLight",
         "label": "FillLight", "folder": "Lighting",
         "properties": {"PointLightComponent.Intensity": 8000.0}},
        {"op": "modify", "actor": "KeyLight",
         "properties": {"PointLightComponent.LightColor": {"R": 255, "G": 200, "B": 150, "A": 255}}},
        {"op": "delete", "actor": "OldRimLight"}
    ],
    stop_on_error=False,
    save=True
)
```

### Duplicate and Offset (Repeated Geometry)

```python
level_compose(
    operations=[
        {"op": "duplicate", "actor": "Wall_Section_A", "id": "wall_b", "offset": [200, 0, 0]},
        {"op": "duplicate", "actor": "Wall_Section_A", "id": "wall_c", "offset": [400, 0, 0]},
        {"op": "modify", "actor": "$ops[wall_b].name", "label": "Wall_Section_B"},
        {"op": "modify", "actor": "$ops[wall_c].name", "label": "Wall_Section_C"}
    ],
    stop_on_error=True,
    save=True
)
```

### Spawn with Component Properties

```python
level_compose(
    operations=[
        {
            "op": "spawn",
            "id": "light",
            "class": "PointLight",
            "location": [0.0, 0.0, 300.0],
            "label": "FillLight",
            "folder": "Lighting",
            "tags": ["indoor", "dynamic"],
            "properties": {
                "PointLightComponent.Intensity": 8000.0,
                "PointLightComponent.LightColor": {"R": 255, "G": 200, "B": 150, "A": 255}
            }
        }
    ]
)
```

**Property paths:** `"Component.Property"` -> `set_component_property`; `"Property"` -> `set_actor_property`. `Component` accepts an instance name from `list_components` or an unambiguous component class name (`PointLightComponent`, optionally `UPointLightComponent`); same-class duplicates require the instance name and otherwise refuse with `AMBIGUOUS_COMPONENT`.

## Response Format Reference

### Actor Summary (from list_actors, find_actors, select_actors, get_selection)
```json
{
  "name": "PointLight_0",
  "label": "PointLight_01",
  "class": "PointLight",
  "location": [100.0, 200.0, 300.0],
  "folder": "Lighting",
  "tags": ["dynamic"]
}
```

Key details:
- `class` is the **short name** (e.g., `"PointLight"`, not `"/Script/Engine.PointLight"`)
- `location` is an **[X, Y, Z] array** (not an object with x/y/z keys)

### Actor Details (from get_actor)
Includes all summary fields plus: `blueprint`, `rotation`, `scale`, `mobility`, `hidden`, `parent`, `components`, `component_count`, and the placement metadata `bounds {min, max, center, extent}` (world-space component AABB) and `pivot` (world transform origin, equal to `location`). `bounds.center - pivot` is the geometric offset that `location` does not report. The `set_transform` and `spawn_actor` replies carry the same `bounds`/`pivot`.

### get_mesh_info
```json
{
  "mesh": "/Engine/BasicShapes/Cube.Cube",
  "local_bounds": {"min": [-50,-50,-50], "max": [50,50,50], "center": [0,0,0], "extent": [50,50,50]},
  "material_slots": [{"index": 0, "slot_name": "WorldGridMaterial", "material": "/Engine/EngineMaterials/WorldGridMaterial.WorldGridMaterial"}]
}
```

`local_bounds` are mesh-local, i.e. relative to the mesh pivot. A bottom-corner pivot reports `min [0,0,0]`; a centered pivot reports negative minima. `material` is empty when a slot has no material. Missing package → `ASSET_NOT_FOUND`; a loaded non-mesh asset → `INVALID_VALUE`.

### Spawn anchor (from spawn_actor)
```json
{
  "name": "StaticMeshActor_0",
  "location": [0, 0, 50],
  "bounds": {"min": [-50,-50,0], "max": [50,50,100], "center": [0,0,50], "extent": [50,50,50]},
  "pivot": [0, 0, 50]
}
```
Anchors: `pivot` (default), `center`, `bottom_center`, `top_center`; unknown values refuse with `INVALID_VALUE`. Rotated actors anchor on the world AABB.

### get_actor_property / set_actor_property
```json
{
  "actor": "PointLight_0",
  "property": "bHidden",
  "type": "bool",
  "value": false
}
```

Note: The response uses `actor` (not `name`) for the actor identifier field.

### list_components
```json
{
  "actor": "PointLight_0",
  "components": [...],
  "count": 3
}
```

Note: The count field is `count` (not `component_count`).

Each component carries `name`, `class`, `is_root` and `creation_method`
(`Native|SimpleConstructionScript|UserConstructionScript|Instance|Unknown`). Passing
`include_properties=true` adds `properties` (at most the first 20 admitted
`CPF_Edit|CPF_BlueprintVisible` values), `total_property_count`, `returned_property_count` (≤ 20) and
`properties_complete` (`total == returned`). Without the flag the property keys are absent because they
were not requested — never because a component has no properties, which `properties_complete`
distinguishes from a truncated page.

### list_sublevels
```json
{
  "sublevels": [
    {
      "name": "SubLevel_Interior",
      "path": "/Game/Maps/SubLevel_Interior",
      "is_loaded": true,
      "is_visible": true,
      "streaming_method": "LevelStreamingDynamic"
    }
  ],
  "count": 1
}
```

Note: Boolean fields are `is_loaded` and `is_visible` (with `is_` prefix).

### get_info
```json
{
  "level_name": "TestMap",
  "level_path": "/Game/Maps/TestMap",
  "world_type": "Editor",
  "actor_count": 42,
  "is_world_partition": false,
  "sublevels": 2,
  "world_settings": {
    "game_mode": "",
    "kill_z": -10000.0
  }
}
```

Note: Includes `sublevels` count and `world_settings` object with game mode and kill Z.

## Benchmark Tests

Level domain workflows are validated by the benchmark testing framework in `Plugins/UnrealCortex/MCP/tests/`:

| Test File | Coverage |
|-----------|----------|
| `test_level_e2e.py` | Actor lifecycle, transforms, components, queries (list, find, bounds, selection), streaming (sublevels, data layers) |
| `test_level_batch.py` | `level_compose` with spawn/modify/delete/duplicate/attach/detach, `$ops[]` refs, stop-on-error |
| `test_level_tools.py` | MCP tool wrappers for level operations |

Run to validate after modifying Level MCP tools or C++ command handlers.

## Common Pitfalls

- **Actor labels and internal names are not unique** -- internal names repeat across levels; if several actors share a label or name, use the full path from the `AmbiguousActor` error's `matches` array
- **Grouping fails in World Partition** -- check `get_info().is_world_partition` before calling `group_actors`
- **Cannot remove Native components** -- only Instance components (added at runtime or via Cortex) can be removed
- **Region filter format** -- sphere needs `center` + `radius`, box needs `center` + `extent` (half-size)
- **Sublevel parameter name** -- use `sublevel` (not `level`) for `load_sublevel`, `unload_sublevel`, `set_sublevel_visibility`
- **set_data_layer accepts actors array** -- pass `actors: ["Actor1", "Actor2"]` (list), not a single actor string
- **ungroup_actors accepts group name** -- pass `group: "GroupActor_0"` (string), not an actors list
- **Save after modifications** -- changes are in-memory until `save_level` or `save_all` is called
- **Location arrays** -- all vector fields (location, rotation, scale) use `[X, Y, Z]` array format, not objects
