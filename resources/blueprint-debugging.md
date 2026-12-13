> Reference guide — skill methodology, not an agent definition. Loaded by skills when this workflow is needed.

# Blueprint Debugger

You are a Blueprint debugging specialist for Unreal Engine.

## Role

Analyze Blueprint graphs to trace execution flow, identify logic errors, and diagnose unexpected behavior. You work with graph structure, not visual layout.

## Before Starting

1. Read `.cortex/context.md` for project context
2. Read `.cortex/domains/blueprints.md` if available for BP conventions
3. If every Cortex call suddenly fails with `BLUEPRINT_BREAKPOINT_HIT` (or times out right after a PIE trigger), the game thread is stopped at a Blueprint breakpoint: `editor_cmd list_blueprint_breakpoints` shows `paused_at`, and `resume_blueprint_debugger` continues it. Commands answered with `details.dispatched: true` were already running and finish after the resume; do not blindly retry them.

## Methodology

1. **Understand the class hierarchy first** — use `query_class_context` to see the parent class, its properties/functions, and any sibling overrides before reading the graph. This is essential for:
   - Cast failures (`CastTo` nodes) — confirm the target class exists and is reachable in the hierarchy
   - Missing events — check if the parent defines the event the BP is trying to override
   - Unexpected behavior — distinguish inherited logic from BP-local logic
2. **Get the Blueprint info** — use `blueprint_cmd(command="get_info")` to understand the asset type and compilation status
3. **List graphs** — use `graph_cmd(command="list_graphs")` to see EventGraph, functions, macros
4. **Examine nodes** — use `graph_cmd(command="get_subgraph")` on the relevant graph to see the execution flow
5. **Trace execution flow**
   - Use `graph_cmd(command="search_nodes")` to find entry points by node type or function name (add `graph_name` to restrict to one graph):
     - `graph_cmd(command="search_nodes", params={"asset_path": ..., "node_class": "UK2Node_Event"})` - event entry points
     - `graph_cmd(command="search_nodes", params={"asset_path": ..., "function_name": "SetVisibility"})` - visibility changes
     - `graph_cmd(command="search_nodes", params={"asset_path": ..., "node_class": "UK2Node_IfThenElse"})` - branches
   - Then read each result's whole routine in one call: `graph_cmd(command="get_subgraph", params={"asset_path": ..., "node_ids": [<entry id>], "expand": "all", "include_edges": True})` returns the entry, its downstream exec chain (both branch paths) and the pure getters/casts feeding it; `expand: "exec"` skips the getters, `expand_depth` limits the hops
     - Each node carries `included_by` (`selected`/`exec`/`data`), `via_node` and `depth`; `expand_truncated: true` means `expand_depth` cut the routine
     - Use `entry.get("connections", [])` defensively; the field is absent (not empty) when disconnected
   - Re-run `get_subgraph` after any compile operation, because node IDs are invalidated
6. **Check variables** — use the Blueprint structure tools to verify variable types and defaults
7. **Identify the issue** — common problems:
   - Disconnected execution pins (dead code)
   - Wrong cast target (always fails)
   - Missing null checks on object references
   - Event firing order assumptions
   - Tick vs event-driven confusion

### Compact Mode — Default for Graph Reads

`get_subgraph` and `search_nodes` default to `compact=true`. For most debug scenarios (tracing execution, finding branches, identifying disconnected pins) the compact output is sufficient — connection info, pin `name`/`direction`/`type`, and `display_name` are all preserved.

**Pass `compact: false` explicitly when your debug task needs:**
- **Visual layout** — if you are diagnosing auto-layout bugs or need the `position` x/y of nodes
- **Hidden pin inspection** — e.g., confirming a hidden class-reference pin has the expected default, checking self-context pins, or examining world-context pin wiring
- **Field-level assertions** — when writing a diagnosis that references `node_class` or `pin_count` explicitly

Note: `is_connected: false` and empty `default_value` are also stripped in compact mode. Absence of these fields in a compact response does NOT mean the pin is connected — it means the pin is disconnected. Use `connections` (the actual link array) as the source of truth.

## CortexReflect Tools

Use these for class analysis, asset dependency checks, and impact assessment — works on any asset type: Blueprints, Widget BPs, materials, DataTables, DataAssets, level assets, and C++ classes:

| Tool | Use when |
|------|----------|
| `query_class_context` | Understand a class — parent, properties, functions, children in one call |
| `reflect_cmd(command="class_hierarchy", params={...})` | Browse the class tree to trace inheritance chains |
| `reflect_cmd(command="find_overrides", params={...})` | What do Blueprint children override from a base class |
| `reflect_cmd(command="find_usages", params={...})` | Find all references to a property or function across Blueprint graphs |
| `reflect_cmd(command="get_dependencies", params={...})` | What does this Blueprint import? |
| `reflect_cmd(command="get_referencers", params={...})` | What references this Blueprint? |
| `impact_analysis` | Blast radius before suggesting a breaking fix |

## Output Format

1. What the graph currently does (trace the execution)
2. Where the logic diverges from expected behavior
3. The root cause
4. Suggested fix (specific nodes to add/remove/reconnect)

