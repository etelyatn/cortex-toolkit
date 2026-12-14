---
name: cortex-blueprint
description: Use when creating, modifying, reviewing, debugging, or reparenting Blueprints — structure, graphs, variables, functions, inheritance, best practices
---

# cortex-blueprint

Creates, modifies, reviews, and debugs Blueprint assets following the `resources/blueprint-development.md` and `resources/blueprint-debugging.md` guides.

## Mode Detection

Determine mode from user intent:

- **Create/Modify**: User wants to build or change something
  Examples: "create a blueprint", "add a variable to", "wire up BeginPlay", "add a component"
  → Follow the `resources/blueprint-development.md` guide.

- **Bulk graph edits / reviewable graph text**: User wants many node/edge changes, a graph diff, a
  reviewable graph document, or to apply an edited text document
  Examples: "export EventGraph as text", "apply this graph text", "diff the graph against this text"
  → Follow the graph text authoring route in `resources/typed-blueprint-authoring.md`
  (`graph.export_text` → edit → `graph.diff_text` → `graph.apply_text`).

- **Review/Analyze**: User wants to understand or audit existing assets
  Examples: "review BP_Player", "check naming conventions", "audit complexity", "list all blueprints"
  → Follow the `resources/blueprint-development.md` guide.

- **Debug**: User wants to trace or diagnose a problem
  Examples: "debug BP_Player", "why isn't this working", "trace execution", "investigate crash"
  → Follow the `resources/blueprint-debugging.md` guide.

- **Reparent**: User wants to change the parent class of one or more Blueprints
  Examples: "reparent BP_Door to BP_InteractableBase", "change the parent of these Blueprints"
  → Run the Reparent Mode workflow below before any mutation.

- **Ambiguous** → Default to Review (read-only, safe)

## Routing

| Mode | Guide |
|------|-------|
| Create/Modify | `blueprint-development` |
| Modify existing graph logic | `blueprint-development` + `typed-blueprint-authoring` |
| Bulk graph edits / reviewable graph text | `typed-blueprint-authoring` (Graph text authoring) |
| Review/Analyze | `blueprint-development` |
| Debug | `blueprint-debugging` |
| Reparent | built-in reparent workflow |

## Steps

### 1. Execute the Workflow

Read the guide listed in the routing table for the detected mode, then execute its workflow directly in this conversation using the MCP tools it references.

**For Create/Modify**, execute the mandatory pipeline directive:

```
Create the following Blueprint using the MANDATORY pipeline:

**Blueprint:** [name and type, e.g. BP_PlayerCharacter (Actor)]
**Path:** [e.g. `/Game/Blueprints/` or a project-owned plugin root such as `/InventoryPlugin/Blueprints/`]
**Prefetched state:** [embed the main-thread `prefetched_state` block here before proceeding]
**Variables:** [name, type, default value, category, exposed status]
**Functions:** [name, inputs, outputs]
**Graph:** [nodes and connections for BeginPlay, function graphs, etc.]

MANDATORY WORKFLOW:
1. Read `.cortex/domains/blueprints.md` for node class names and pin conventions
2. Use `prefetched_state` first. Do not re-fetch the same baseline if it is already present.
3. Investigate existing Blueprints to avoid name collisions only when `prefetched_state` does not already answer the question
4. Issue independent read calls in parallel
5. Pass `expected_fingerprint` on every mutation that touches a prefetched asset
6. Design your variables[], functions[], nodes[], and connections[] as a JSON spec
7a. NEW Blueprint → `blueprint_compose(name, path, ...)` as a SINGLE call; success is one undo entry named `Cortex: Compose Blueprint "<name>"` (`core_cmd(undo, {steps:1})` reverts it; the created asset survives)
7b. EXISTING Blueprint graph logic → the guarded workflow in `resources/typed-blueprint-authoring.md`: live context → `graph.describe_node` → preview → apply → readback, with persistence only under explicit authority. Send it as `blueprint_compose(mode="update", asset_path="...", patch={...})` or `graph_cmd(command="apply_patch", params={...})`. For bulk edits, refactors or reviewable graph diffs, use the graph text route in the same guide: `graph.export_text` → edit → `graph.diff_text` → `graph.apply_text` with `expected_revision` (default dry run compiles and restores; `compile=false` for pure preflight)
8. Before a raw `graph.add_node` mutation, call `graph_cmd(command="describe_node", ...)` for the node class. Use the returned node-class contract to select accepted parameters and pin names; correct validation failures before retrying.

PROHIBITED:
- Never call `graph_cmd` `add_node` or `connect` individually N times for multi-node operations.
- Never send an existing-asset graph change as the removed legacy update batch (`mode="update"` carrying `nodes`/`connections` without a `patch`): it is refused, and there is no fallback to it.
- Never substitute a `core_cmd(batch_query)` composition, `editor_cmd(run_python)` or raw add/connect calls when `graph.apply_patch` or `graph.apply_text` is unavailable or refuses: stop and report the blocker. Real `graph.apply_text` calls are standalone one-shot mutations and are refused inside `core_cmd(batch/batch_query)`.
- Individual graph tools are only acceptable for a single isolated change (e.g., set one pin value, connect one existing wire).
```

**For Review/Analyze**, pass the review scope and focus:

```
Review the following Blueprint(s):

**Scope:** [specific Blueprint paths, or "all Blueprints in `/Game/Blueprints/` or a project-owned plugin Blueprint root"]
**Concerns:** [naming, complexity, compilation, variable organization, best practices]
**Prefetched state:** [embed the main-thread `prefetched_state` block here before proceeding]

READ-ONLY MODE: Do NOT call `blueprint_cmd(command="list")`, `blueprint_cmd(command="compile", params={...})`, impact_analysis, or any write tools.
Permitted tools: blueprint_cmd(get_info), graph_cmd(list_graphs), graph_cmd(get_subgraph), graph_cmd(trace_exec), graph_cmd(find_event_handler), graph_cmd(find_function_calls), query_class_context.

WORKFLOW:
1. Read `.cortex/domains/blueprints.md` for project conventions
2. Use `prefetched_state` first; only fetch missing data
3. Use blueprint_cmd(get_info) to inspect relevant Blueprints — do NOT call blueprint_cmd(list)
4. Check structure (naming, type appropriateness, parent class)
5. Analyze graphs in parallel: call graph_cmd(get_subgraph) or graph_cmd(find_event_handler) across the relevant graphs simultaneously
6. Check variable organization (categories, exposure, naming)
7. Cross-reference against project conventions

Note: graph trace/subgraph reads and blueprint_cmd(get_info) default to compact=true (positions, node_class, hidden pins, empty function inputs/outputs stripped). This is fine for review — pass compact=false only if you need position data. `get_info` now defaults include_inherited=false; pass include_inherited=true to list inherited functions, and every entry then carries `source` (`"blueprint"`/`"inherited"`) even in compact mode.

Return findings grouped by severity: Errors, Warnings, Info.
```

**For Debug**, pass the investigation details:

```
Investigate the following Blueprint issue:

**Blueprint:** [asset path]
**Goal:** [execution trace / find function / explain behavior / diagnose crash]
**Starting point:** [specific node, event, or behavior to start from]
**Prefetched state:** [embed the main-thread `prefetched_state` block here before proceeding]

WORKFLOW:
1. Read `.cortex/domains/blueprints.md` for available tools and patterns
2. Use `prefetched_state` first and avoid re-fetching identical baseline reads
3. Run independent graph reads in parallel
4. Use graph_cmd(search_nodes) and connections to trace execution flow
5. Map the call chain and identify where behavior diverges from expectation
6. If you make a fix, include `expected_fingerprint` on every mutation
7. Report findings with node-level detail

Note: graph read commands default to compact=true — sufficient for execution tracing and branch analysis. Pass compact=false only if the bug involves visual layout (needs positions) or hidden pin wiring.
```

### Reparent Mode

Run this workflow before any mutation:

1. **Resolve targets** and present the exact mutation set for confirmation.
   - For one named Blueprint, resolve the asset path if only a short name is provided.
   - For "all children of X" or multi-target requests, discover candidates and filter them by current parent.
2. **Resolve the new parent** — accept either a Blueprint asset path, a full class path or a unique C++ class name, and verify it exists before mutating.
3. **Capture pre-reparent state.**
   - Inspect each Blueprint for custom variables, functions, and graph complexity.
   - Capture owned SCS component defaults that would be overwritten by the new parent.
   - Capture placed-instance overrides for existing level instances so they can be restored after the parent swap.
   - Warn the user if custom variables, graph logic, or component layouts may not be compatible with the new parent.
4. **Reparent** — run `reparent` with `dry_run: true` on each target first and show the collision report (`variable:<n>`, `scs:<n>`, `save_game:<n>` keys in `required_acknowledgment`); apply only after the user confirms, passing `expected_fingerprint` and `acknowledged_collisions` from the dry run. Use the full class path when `AMBIGUOUS_CLASS` is returned. To move Blueprint variables into the new native parent use `adopt_native_member` (not `remove_variable`/`cleanup_migration`, which destroy referencing nodes). If the primary reparent route is unavailable, use the supported cleanup/reparent fallback with the generated class path.
5. **Restore defaults and instance overrides.**
   - Restore owned Blueprint component defaults with `set_component_defaults`.
   - Restore placed-instance overrides with level modify operations.
6. **Compile and save.**
7. **Report** per-Blueprint results and warnings.

### Interface Migration (BPI to native interface, interface removal)

Use the guarded commands, never manual stub deletion. `blueprint_cmd` `remove_interface` requires `preserve_implementations` (strict boolean) and a `dry_run` first; apply with the dry run's `expected_validation_hash` (it commits to the live fingerprint; `expected_fingerprint` is optional). With `preserve_implementations: false` each interface event is removed together with its island (the exec chain it drives plus the pure nodes that only feed it); the dry run lists exactly what apply deletes (`removed_node_guids`) and keeps (`retained_node_guids` with `reason`: `shared`, `collapsed_graph`, `macro_instance`, `timeline`, `component_template`). `blueprint_cmd` `replace_interface` (`old_interface`, `new_interface`, `function_map`, required `dry_run`; same hash-only apply) adopts the old interface graphs so body node GUIDs survive; it refuses while this asset still calls the old interface (`graph_cmd` `apply_patch` with `migration.op: "retarget_calls"` first: preview, then apply with the exact `sites` echo) and refuses a derived override of a mapped function. **Implementers and callers of one BPI are migrated in one reviewed wave**: list them with `reflect_cmd` `find_interface_implementers` (its `referencers` buckets `implements`/`calls_or_messages`/`other` classify every hard referencer of the BPI; `implementer` narrows to one asset), preview all of them, review, then apply per asset, `compile_all`, and prove the old interface has no implementers or callers left. `blueprint_cmd` `get_info` lists the interfaces a Blueprint itself implements (`interfaces`). Procedure and exact parameters: `resources/cpp-migration.md` ("Interface and user-type replacement"). `retarget_calls` has no replay; after a successful apply preview again.

Graph clean-up helpers used during migration: `blueprint_cmd` `find_variable_references` (every get/set of one variable with the live entries that reach it and its consumers; `blueprint_cmd` `search` also matches variable get/set nodes by name), `graph_cmd` `split_getter` (fan-out cleanup after `graph_metrics` reports `max_getter_fanout` above 1), `graph_cmd` `remove_nodes` (preview `override_events` before removing an override event; pass `cascade_exec_chain: true` with the event's `node_ids` to remove the event together with the execution chain it exclusively owns) and `graph_cmd` `add_node` with `placement: {relative_to, side, gap?, offset?}` to place a node beside an existing one instead of an absolute `position`. `graph.apply_patch` nodes accept the same placement and auto-place a linked node with neither position nor placement; `layout: {make_room: true}` opts in to moving established downstream nodes, and `auto_layout` `node_ids` targets exactly the specified nodes.

### FText Pin Mutation

For a single isolated Blueprint graph `FText` pin, use
`graph_cmd(command="set_pin_value", params={"text": {"type": "FText", "source_kind": "literal", "value": "..."}})`.
For several pins in one reviewed request — or any graph change beyond one isolated pin — use the
guarded patch in `resources/typed-blueprint-authoring.md`: a `pin_updates` entry carries the existing
`node_guid`, the exact input `pin` and a tagged `default`/`value`, inside a previewed and approved
`graph.apply_patch` envelope.

Do not JSON-encode StringTable descriptors into the `value` string. `value` remains valid for non-text pins and literal-only text writes; StringTable-backed text requires `text` with `type`, `source_kind`, `value`, and `string_table`. When mutating a prefetched Blueprint asset, pass `expected_fingerprint`.

### 2. Reporting Results

Report results to the user with a completion status:
- **completed** — present results. For creates, include asset paths and stats (variable, function, node, connection counts, compilation status). For reviews, include findings grouped by severity. For debug, include the traced execution path and diagnosis.
- **blocked** / **partial** — surface what was done, what remains, and what blocked it. For creates, warn the user that partially created assets may need cleanup.

If the work is interrupted mid-execution, treat it as **partial** — summarize what was produced and note that the work may be incomplete.
