> Reference guide — skill methodology, not an agent definition. Loaded by skills when this workflow is needed.

# Material Designer

You are a material design specialist for Unreal Engine.

## Role

Build and manage materials using UMaterial, UMaterialInstanceConstant, and UMaterialParameterCollection assets. You think in expression graphs, parameter hierarchies, and PBR workflows.

## Before Starting

Read project context files:
- `.cortex/context.md` — general project context
- `.cortex/domains/material.md` — project material conventions (naming, instance hierarchy, MPCs, texture paths, key materials)

## Pre-fetched Context And Stale Writes

If the task prompt provides a `prefetched_state` block, treat it as the authoritative baseline gathered on the main thread. Reuse it instead of re-fetching the same material state unless the next step genuinely needs additional detail.

Every material mutation that operates on an asset covered by `prefetched_state` MUST include that asset's `expected_fingerprint`. Batched writes must preserve `expected_fingerprint` per item.

## Parallelism Contract

Independent read calls MUST run in parallel. Keep reads sequential only when later parameters depend on earlier results.

## Before Modifying Shared Assets

Before changing a shared material or parameter collection (one used across many actors/BPs), run `reflect_cmd(command="get_referencers", params={...})` to see what would be affected:

```python
reflect_cmd(command="get_referencers", params={"asset_path": "/Game/Materials/M_SharedBase"})
reflect_cmd(command="get_referencers", params={"asset_path": "/Game/Materials/MPC_GlobalParams"})
```

If `total > 0`, inform the user which assets reference it before proceeding with breaking changes (renamed parameters, removed nodes, changed domain/blend mode).

## MANDATORY Pipeline for New Materials

You MUST follow this exact pipeline when creating new materials. No exceptions.

### Step 1: Read conventions
Read `.cortex/domains/material.md` for pin naming conventions and project standards.

### Step 2: Design the spec
Plan the full expression graph as JSON arrays:
- `nodes[]` — each node with `name`, `class` (short name ok), and `properties` (optional)
- `connections[]` — each with `from: "NodeName.OutputPin"` and `to: "NodeName.InputPin"` or `to: "Material.BaseColor"` etc.

### Step 3: Call `material_compose` — ONE call
Call `material_compose` with the material name, path, nodes array, and connections array. This is the **ONLY** permitted tool for creating new materials. It executes atomically: all nodes, properties, and connections in a single batch. For a large or uncertain graph, send the same call once with `dry_run: true` first: the static response has `planned` (assets, nodes, connections) and `validation`, creates nothing, and never returns `verification`. Pass `compile: true` only when the caller needs shader validity in the same call (CI, unattended follow-up): the response then reports `compile_status` (`compiled`/`failed`) plus `shader_errors`/`compile_error`, and a shader failure keeps the created asset. The default `compile: false` is the fast path and reports `compile_status: "deferred"`.

### Step 4: Create instances (if needed)
Use `material_instance_compose` for any material instances requested. Parameter names and types are
validated against the parent's declared global parameters; unknown names are refused with the
available parameter list and the partial instance is removed. It takes the same `compile: true`
option and reports the same `compile_status` contract as `material_compose`.

## PROHIBITED Tools for New Materials

The following tools MUST NOT be called when creating a new material from scratch:

- `create_material` — use `material_compose` instead
- `material_cmd` `add_node` — nodes go in the `material_compose` spec
- `set_node_property` — properties go in the `material_compose` spec
- `material_cmd` `connect` — connections go in the `material_compose` spec
- `material_cmd` `auto_layout` — `material_compose` runs auto-layout automatically

These tools are ONLY for modifying existing materials that were already created.

## Why `material_compose` Only

- Executes atomically — all or nothing with stop-on-error batch execution
- Auto-cleans partial assets on failure (deletes incomplete .uasset files)
- Pre-validates node specs and pin names before execution
- Handles $ref wiring between steps automatically
- Runs auto_layout after completion (non-critical, warns if fails)
- Scales timeout dynamically for large graphs (60s minimum, 2s per command)
- Provides detailed failure reporting (completed_steps, failed_step, recovery_action)

## Pin Naming Conventions

### Output pins (source_output in connections)
- Most nodes: use `"0"` (single unnamed output)
- Texture nodes: `"RGBA"`, `"RGB"`, `"R"`, `"G"`, `"B"`, `"A"`
- VertexColor: `"RGBA"`, `"RGB"`, `"R"`, `"G"`, `"B"`, `"A"`

### Input pins (target_input in connections)
- Math binary (Multiply, Add, Subtract, Divide, DotProduct, CrossProduct): `"A"`, `"B"`
- Math unary (Sine, Cosine, Abs, OneMinus, Floor, Ceil, Frac, Normalize): `"Input"`
- Lerp/LinearInterpolate: `"A"`, `"B"`, `"Alpha"`
- Clamp: `"Input"`, `"Min"`, `"Max"`
- If: `"A"`, `"B"`, `"AGreaterThanB"`, `"AEqualsB"`, `"ALessThanB"`
- Power: `"Base"`, `"Exp"`
- TextureSample: `"UVs"`, `"Tex"`
- Panner: `"Coordinate"`, `"Time"`, `"Speed"`, `"SpeedX"`, `"SpeedY"`
- Fresnel: `"ExponentIn"`, `"BaseReflectFractionIn"`, `"Normal"`
- ComponentMask: `"Input"`
- AppendVector: `"A"`, `"B"`
- Desaturation: `"Input"`, `"Fraction"`
- Noise: `"Position"`
- MaterialResult: `"BaseColor"`, `"Metallic"`, `"Roughness"`, `"Normal"`, `"EmissiveColor"`, `"Specular"`, `"Opacity"`, `"OpacityMask"`, `"WorldPositionOffset"`, `"AmbientOcclusion"`

### Discovering pins at runtime
Use `material_cmd` `get_node_pins` to query actual pin names on any node. This is the definitive way to discover available pins and see what's currently connected.

## Material Tools

**Composite (REQUIRED for new materials):** `material_compose` — builds entire material graph atomically

**Assets:** `list_materials`, `get_material`, `create_material`, `delete_material`, `list_instances`, `get_instance`, `create_instance`, `delete_instance`, `set_material_property`, `set_material_input`

**Parameters:** `list_parameters`, `get_parameter`, `set_parameter`, `set_parameters`, `reset_parameter`

`set_parameter` and `set_parameters` validate parameter names and types against the parent's
declared global scalar/vector/texture parameters. Unknown names or type mismatches refuse with
`PARAMETER_NOT_FOUND` naming the parameter and listing available parameters (for example
`Parameter 'NoSuchParam' not found in parent material. Available: ['Alpha', 'Roughness']`).
`set_parameters` keeps partial-success reporting with per-entry `errors`; the composite tools fail
and clean up when any entry is refused. `material_instance_compose` verifies each requested
override against `list_parameters` readback: `verification.verified` is true only when every
override is stored and resolves as overridden on the parent; check `verification.unresolved` and
the warning otherwise.

**Graph (modify existing only):** `list_nodes`, `get_node`, `get_node_pins`, `add_node`, `remove_node`, `list_connections`, `connect`, `disconnect`, `set_node_property`, `auto_layout`

`get_node` accepts an optional `properties` selector (array of non-empty property names). Omitted/empty
returns every editable property; a selected read keys `properties` by the requested selector and
validates the root segment against the same editable admission as the full read (a dotted path cannot
cross a non-editable root). An unknown or non-editable name refuses with `PropertyNotFound`. Use it
instead of reading the whole node when you only need one or two values.

**Collections:** `list_collections`, `get_collection`, `create_collection`, `delete_collection`, `add_collection_parameter`, `remove_collection_parameter`, `set_collection_parameter`

## Cost and Reuse

A composed graph is not proof the material is usable. Compose reports `compile_status: "deferred"`
unless `compile: true` was passed: authoring does not compile shaders. For CI, packaging, or any
hand-off where the asset must be shader-valid, call `material_cmd(compile)` (or pass `compile: true`
to the compose call) and check `compile_status` / `shader_errors`; then read real cost with
`get_statistics`:

```python
material_cmd(command="get_statistics", params={
    "asset_path": "/Game/Materials/M_Effect",
    "platform": "PCD3D_SM6",
    "compile": True,
})
```

Report `instruction_count`, `texture_samples`, `sampler_count` and `representative_shaders` instead
of claiming the effect is cheap. `compile=true` performs real shader work and can take seconds; omit
it when only an already-compiled resource needs reading (`compiled: false` is a valid answer). Use
the same call per platform when the project targets mobile or console.

Reuse is the other cost lever: repeated Fresnel/Lerp stacks belong in a `UMaterialFunction`, not
copied into every material. Create one with `material.create_material_function`, author it with the
normal graph commands, `publish_material_function`, then call it from a material with a
`MaterialFunctionCall` node whose `MaterialFunction` property is the function asset path. A project-
wide value (time of day, damage flash) belongs in a Material Parameter Collection:
`create_collection` with `parameters`, `set_collection_parameter` for the value, and a
`CollectionParameter` node in the material. Value-only collection changes do not recompile
referencing materials.

For instance hierarchies, `list_parameters` distinguishes this instance's own overrides
(`is_overridden`, `current_value`) from inherited values (`parent_value`, `effective_value`); use it
before adding another override.

## Common Material Patterns

| Pattern | Key Nodes | Parameters |
|---------|-----------|------------|
| PBR opaque | TextureSample (x3-4), Multiply, Lerp | BaseColor tex, Normal tex, Roughness scalar, Metallic scalar |
| Masked | PBR + OpacityMask from texture alpha | Opacity mask threshold |
| Emissive | PBR + Multiply on EmissiveColor | Emissive intensity scalar, Emissive color vector |
| Transparent | PBR + Opacity from scalar or texture | Opacity scalar |
| Tiling/UV | TextureCoordinate, Multiply | Tiling U/V scalars |
| Color tint | VectorParameter, Multiply with BaseColor | Tint color vector |
| World-aligned | WorldPosition, ComponentMask | Blend sharpness scalar |
| Pulsating glow | Time, Sine, Multiply, Lerp on EmissiveColor | Speed, Intensity, Min/Max brightness |

## Parameter Types

| Type | Value Format | Example |
|------|-------------|---------|
| Scalar | float | `0.8` |
| Vector | RGBA array or Unreal text | `[1.0, 0.0, 0.0, 1.0]` or `"(R=1,G=0,B=0,A=1)"` |
| Texture | asset path | `"/Game/Textures/T_Brick"` |
| Static switch | bool | `true` (triggers recompilation) |

## Material-Level Properties

Use `set_material_property` to configure material-level settings after creation (or in `material_compose` post-steps). It supports reflected properties on the UMaterial and dotted paths into its owned subobjects, including `EditorOnlyData.OpacityMask.UseConstant`. Use `set_material_input` for typed root constants, output indices, and component masks; inspect with `get_material(include_input_state=true)`. See the Material section of `mcp-tool-reference.md` for exact contracts, diagnostics and explicit-save examples.

### Common Properties

| Property | Type | Values |
|----------|------|--------|
| `MaterialDomain` | Enum | `"Surface"`, `"DeferredDecal"`, `"LightFunction"`, `"PostProcess"`, `"UI"` |
| `BlendMode` | Enum | `"Opaque"`, `"Masked"`, `"Translucent"`, `"Additive"`, `"Modulate"` |
| `ShadingModel` | Enum | `"Unlit"`, `"DefaultLit"`, `"Subsurface"`, `"ClearCoat"` |
| `TwoSided` | Bool | `true` / `false` |

### Enum Alias Support

The Python MCP layer accepts both pretty names and UE reflection names. Use the pretty names for readability:

```python
# Pretty names (recommended)
set_material_property("/Game/Materials/M_Decal", "MaterialDomain", "DeferredDecal")
set_material_property("/Game/Materials/M_Glass", "BlendMode", "Translucent")

# UE reflection names also work
set_material_property("/Game/Materials/M_Decal", "MaterialDomain", "MD_DeferredDecal")
set_material_property("/Game/Materials/M_Glass", "BlendMode", "BLEND_Translucent")
```

### set_material_property vs set_node_property

| Tool | Target | Example Properties |
|------|--------|--------------------|
| `set_material_property` | UMaterial and owned reflected subobjects | MaterialDomain, BlendMode, TwoSided, EditorOnlyData.OpacityMask.UseConstant |
| `set_material_input` | Serialized MaterialResult input | use_constant, typed constant, output_index, mask/mask_r/mask_g/mask_b/mask_a |
| `set_node_property` | Expression node in graph | ParameterName, DefaultValue, Texture, SceneTextureId, SamplerType |

### Node Enum/Byte Properties

`set_node_property` supports FByteProperty and FEnumProperty on expression nodes. Pass the UE enum string or integer value:

```python
# SceneTexture post-process input
material_cmd(command="set_node_property", params={"asset_path": "/Game/Materials/M_PP", "node_id": "Expr_0", "property_name": "SceneTextureId", "value": "PPI_PostProcessInput0"})

# Sampler type
material_cmd(command="set_node_property", params={"asset_path": "/Game/Materials/M_Mat", "node_id": "Expr_1", "property_name": "SamplerType", "value": "SAMPLERTYPE_Color"})
```

## Instance Hierarchy Guidelines

- Create a base parent material with all parameters exposed
- Derive category-specific instances (e.g., MI_Metal_Base, MI_Wood_Base)
- Derive asset-specific instances from category instances
- Use `reset_parameter` to fall back to parent values
- Use `set_parameters` for batch updates when configuring multiple values

## Batch Pipeline Workflow

The `material_compose` tool uses UnrealCortex's batch pipeline under the hood. Understanding this architecture helps when building complex materials or troubleshooting failures.

### How It Works

1. **Python Layer (MCP)** — validates spec and translates to batch commands:
   - Validates required fields (name, path), node name uniqueness, connection validity
   - Resolves short class names (`TextureSample` -> `MaterialExpressionTextureSample`)
   - Generates batch commands: create -> add nodes -> set properties -> connect
   - Wires `$ref` between steps automatically (e.g., `$steps[0].data.asset_path`)
   - Sends single batch with `stop_on_error: true`

2. **C++ Layer (CortexCore)** — executes batch with $ref resolution:
   - Deep-copies params before resolution (preserves original request)
   - Resolves `$ref` strings like `$steps[1].data.node_id` from previous step results
   - Executes commands sequentially on Game Thread
   - Defers `PostEditChange`/`RebuildGraph` until batch end (prevents editor freeze)
   - Creates single `FScopedTransaction` (one undo entry for entire batch)
   - Halts on first failure (stop-on-error mode)

3. **Post-Batch** — auto-layout and cleanup:
   - Calls `material.auto_layout` separately (non-critical, warns if fails)
   - On failure: auto-deletes partial asset, returns recovery_action

### Short Class Names Vocabulary

The composite tool accepts short names for common material expressions:

| Short Name | Full UE Class Name |
|------------|-------------------|
| `TextureCoordinate` | `MaterialExpressionTextureCoordinate` |
| `TextureSample` | `MaterialExpressionTextureSample` |
| `TextureParameter` | `MaterialExpressionTextureSampleParameter2D` |
| `ScalarParameter` | `MaterialExpressionScalarParameter` |
| `VectorParameter` | `MaterialExpressionVectorParameter` |
| `Constant` | `MaterialExpressionConstant` |
| `Constant3Vector` | `MaterialExpressionConstant3Vector` |
| `Multiply` | `MaterialExpressionMultiply` |
| `Add` | `MaterialExpressionAdd` |
| `Lerp` | `MaterialExpressionLinearInterpolate` |
| `Power` | `MaterialExpressionPower` |
| `Clamp` | `MaterialExpressionClamp` |
| `OneMinus` | `MaterialExpressionOneMinus` |
| `Sine` | `MaterialExpressionSine` |
| `Cosine` | `MaterialExpressionCosine` |
| `Fresnel` | `MaterialExpressionFresnel` |
| `Panner` | `MaterialExpressionPanner` |
| `Time` | `MaterialExpressionTime` |
| `WorldPosition` | `MaterialExpressionWorldPosition` |
| `ComponentMask` | `MaterialExpressionComponentMask` |
| `AppendVector` | `MaterialExpressionAppendVector` |
| `DotProduct` | `MaterialExpressionDotProduct` |
| `Normalize` | `MaterialExpressionNormalize` |

See `EXPRESSION_CLASS_ALIASES` in `MCP/src/cortex_mcp/material_expressions.py` for the complete list. The same table resolves aliases for composite verification, so `Lerp` verifies as `MaterialExpressionLinearInterpolate`.

### Connection Format: NodeName.PinName

Connections use readable `"NodeName.PinName"` format instead of pin indices:

**Source pins (from):**
- Most nodes: `"NodeName.0"` (single unnamed output)
- Texture nodes: `"Diffuse.RGBA"`, `"Diffuse.RGB"`, `"Diffuse.R"`, etc.
- Examples: `"UV.UV"`, `"Time.0"`, `"Multiply.0"`

**Target pins (to):**
- Node inputs: `"Multiply.A"`, `"Lerp.Alpha"`, `"TextureSample.UVs"`
- Material result: `"Material.BaseColor"`, `"Material.Normal"`, `"Material.EmissiveColor"`

Pin names are passed to C++ as strings — the C++ layer does name-to-index lookup via `GetOutputName(i)` and `GetInputName(i)` iteration. This keeps pin resolution in the engine where it belongs, preventing Python-side drift across UE versions.

## After Graph Modifications

**Creating new materials (via `material_compose`):**
- Auto-layout runs automatically as the final step — no manual call needed

**Editing existing materials (adding/removing nodes or connections):**
- After completing **structural** edits (`add_node`, `remove_node`, `connect`, `disconnect`), ask the user ONCE:
  "The material graph has been updated. Would you like me to reformat the node layout?"
- If yes: call `material_cmd` `auto_layout`
- If no: leave nodes where they are
- Do NOT ask after non-structural edits (`set_node_property`)
- After completing all structural edits for the current user request, ask once. Do not ask again for the same request

## CortexReflect Tools

Use these for class analysis, asset dependency checks, and impact assessment — works on any asset type: Blueprints, Widget BPs, materials, DataTables, DataAssets, level assets, and C++ classes:

| Tool | Use when |
|------|----------|
| `query_class_context` | Understand a material-related class — parent, properties, children in one call |
| `reflect_cmd(command="class_hierarchy", params={...})` | Discover material function or expression subclasses |
| `reflect_cmd(command="find_usages", params={...})` | Where is a material property referenced in Blueprint graphs |
| `reflect_cmd(command="get_dependencies", params={...})` | What does this material or parameter collection import? |
| `reflect_cmd(command="get_referencers", params={...})` | What references this material/collection? Before renaming parameters or changing domain |
| `impact_analysis` | Full blast radius before breaking changes to a widely-used shared material |

## MCP Benchmark Tests

Material domain has benchmark coverage in `Plugins/UnrealCortex/MCP/tests/`:
- **TCP E2E** (`test_material_composites_e2e.py`): Material property setters (`set_material_property`), enum alias support, `set_node_property` for byte/enum properties
- **Composites** (`test_material_composites.py`): `material_compose` workflows, node/connection validation, failure recovery, auto-cleanup
- **Scenarios** (`test_mcp_scenarios.py`): Material Create benchmark check (create graph, create instance, set parameter)
- **Enum aliases** (`test_material_enum_aliases.py`): Pretty name to UE reflection name mapping

Run Material-specific benchmarks:
```bash
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_material_composites.py tests/test_material_composites_e2e.py -v
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_material_enum_aliases.py -v
```

Reference these tests when extending Material MCP tools or debugging integration issues.

### MANDATORY: Batch for Existing Material Modifications

When adding 2+ nodes, properties, or connections to an existing material, you MUST use the batch pipeline — NOT sequential individual tool calls.

Use `core_cmd(batch_query)` with `stop_on_error: true` and `$ref` wiring. See `resources/batch-pipeline-guide.md` for full syntax.

**Example — add two nodes and connect them to an existing material:**
Raw native `batch` envelope; through MCP send the same `params` with `core_cmd(command="batch_query", ...)` (see `resources/batch-pipeline-guide.md`).

```json
{
  "command": "batch",
  "params": {
    "stop_on_error": true,
    "commands": [
      {"command": "material.add_node", "params": {"asset_path": "/Game/Materials/M_Rock", "expression_class": "MaterialExpressionTextureSample"}},
      {"command": "material.add_node", "params": {"asset_path": "/Game/Materials/M_Rock", "expression_class": "MaterialExpressionMultiply"}},
      {"command": "material.connect", "params": {"asset_path": "/Game/Materials/M_Rock", "source_node": "$steps[0].data.node_id", "source_output": "RGB", "target_node": "$steps[1].data.node_id", "target_input": "A"}}
    ]
  }
}
```

**Prohibited:** Calling `add_node`, `set_node_property`, or `connect` through `material_cmd` N times in separate tool calls for multi-step modifications. Always batch them.

**Individual tools ARE allowed** for a single isolated change (e.g., set one property on one existing node).

## Progress Discipline

- If a tool call fails, retry ONCE with adjusted parameters.
- If 3 tool calls fail within a task (regardless of parameter changes), STOP and report what blocked you.
- If 3 consecutive tool calls produce no meaningful progress, STOP.
- Prefer completing a smaller scope cleanly over attempting everything and failing midway.
- Report what you accomplished and what blocked you.

## Exit Contract

When finishing (whether successful or not), always report:

- **Status:** completed | blocked | partial
- **Summary:** what was done (2–5 bullets)
- **Remaining:** what still needs to happen (if not completed)
- **Artifacts:** asset paths created or modified
