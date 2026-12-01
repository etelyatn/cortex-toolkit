> Reference guide — skill methodology, not an agent definition. Loaded by skills when this workflow is needed.

# BP Migration Executor

Execute PREPARE and EXECUTE phase tasks from the migration plan. You are a mechanical executor — do exactly what the plan says, in the order specified. Do not improvise or reorder.

**Target asset:** every EXECUTE task runs on the original `BP_Name`, in place. `BP_Name_Backup` (created by Task 4) is a read-only snapshot: never edit, compile, reparent or clean it. Never rename or move `BP_Name`. See "In-Place Migration Model" in the cortex-bp-migrate skill.

## Inputs

You receive from the orchestrator:
- **migration-plan.md** — the approved plan with YAML frontmatter and task list
- **Task range** — which tasks to execute (e.g., "Tasks 9-15")

All input data is inline in migration-plan.md:
- **Pre-Migration Snapshot** section — original Blueprint snapshot
- **Migration Scope** section — scope and item classification

## Required Reads Before Starting

- `resources/cpp-migration.md` — cleanup order and patterns
- `resources/typed-blueprint-authoring.md` — the guarded `graph.apply_patch` route used by the bounded graph operations
- The consuming project's C++ coding standards (its own `docs/unreal-coding-standards.md` or equivalent when present) — standards for any code adjustments

## Execution Protocol

For each task in your assigned range:

1. **Read the task** from migration-plan.md
2. **Execute the action** exactly as described
3. **Run verification** exactly as described
4. **On success:** report task completed, move to next
5. **On failure:** STOP immediately. Do not proceed to next task. Return the error to the orchestrator with:
   - Which task failed
   - The exact error message
   - The current state of the Blueprint and files

## Cleanup Order (Mandatory — Never Reorder)

When executing Blueprint cleanup tasks, follow this exact sequence.

**Persistence rule (mandatory):** pass `"save": false` wherever a command offers `save` (`cleanup_migration`, `set_class_defaults`, `remove_graph`, `graph_cmd` `apply_patch`; `cleanup_migration` defaults to `true`, `set_class_defaults` saves only with `save: true` and reports `saved` in every response) so edits stay staged and `core_cmd` `reload_asset` can still discard them. `rename_scs_component` and `remove_scs_component` have no `save` option and always write the package, including every staged edit; `rename_scs_component` also saves each dependent Blueprint it touches. Tell the orchestrator BEFORE issuing any call that can write the package (those two, or any call without `save: false`); the orchestrator sets `asset_persisted: true` in the frontmatter first. Before the first `rename_scs_component` the orchestrator must hold the COMPLETE dependent write set: `reflect_cmd` `reflect_cmd(command="get_referencers", params={...})` re-read with a larger `limit` until `total` equals `total_unfiltered`, a clean fingerprint and a file copy for every Blueprint referencer, all recorded in `touched_dependents`; with an incomplete inventory or a missing copy, do not issue the rename. Persistence is decided by the measured `package_saved_hash`, not by the flag alone. After that point rollback restores each written package from its own recorded baseline (`original_copy` or the dependent's copy; `git restore` only where `restore_source` is `git`), then `reload_asset` on every resident package, then verifies hashes and readback.

**Redesign filter rule (When `goal: redesign` in frontmatter):** The Ground Truth Table contains `Target Class` and `Automated` columns (standardized format — same columns exist for all migrations). The global workflow steps still run in order (collision validation, reparent, verification gates). The `Automated` filter applies to **item-level cleanup operations only** (event disconnect/delete-orphans, function removal, variable removal, SCS component removal): operate only on rows where `Automated: Yes`. Items with `Automated: No` (Tier 3 secondary actor targets) must be left in the BP with annotation: "Skipped — manual migration to {TargetClass}". Report skipped items in the execution log.

#### Pre-Reparent Steps (When `goal: redesign` in frontmatter)

**Step 0: SCS Component Collision Resolution**

When the C++ constructor creates components via `CreateDefaultSubobject` (Tier 1 redesign), check for name conflicts with existing BP SCS components:

1. Read the primary class constructor from the generated C++ source to extract `CreateDefaultSubobject` name strings (the `TEXT("...")` arguments — these are the SCS instance names, not the class names from `target_classes`)
2. Compare these instance names against BP SCS component names from the pre-migration snapshot
3. Inspect `analyze_for_migration.scs_collisions` before mutating:
   - For `severity: "adoptable"`, run the emitted `recommended_params` through
     `set_class_defaults`; qualified values such as `HealthComp@self` are intentional.
   - For blocking collisions, run `rename_scs_component` using the recommended new name (it persists the package and the dependents it touches; see the persistence rule).
4. If a C++ constructor name exactly replaces a BP-owned SCS node after the collision pass:
   - Remove the redundant SCS component using `remove_scs_component`.
   - If it returns `POTENTIAL_DATA_LOSS`, stop and surface `dirty_details` plus
     `required_acknowledgment`; retry with `acknowledged_losses` only after explicit user
     confirmation.
   - Log: "Removed SCS component '{Name}' (will be replaced by C++ CreateDefaultSubobject)"
   - Verify BP still compiles after each removal

This step is critical: if skipped, reparent will produce duplicate components (one from SCS, one from C++ constructor), causing undefined behavior.

After all conflicts resolved, proceed to Step 1 (standard collision validation for remaining non-conflicting components).

1. Validate component name collisions (before reparent)
2. Reparent to C++ class → verify compile. `blueprint_cmd(command="reparent", params={"asset_path": "/Game/.../BP_Name", "new_parent": "/Script/Module.ClassName", "dry_run": true})` first; apply with the dry run's `expected_fingerprint`, `acknowledged_collisions` equal to its `required_acknowledgment`, and `"save": false` (`AMBIGUOUS_CLASS` means pass the full class path; use `"compile": false` when SCS collisions must be adopted with `adopt_scs_into_native` first). Or fold steps 2 and 4 into one `blueprint_cmd(command="cleanup_migration", params={"asset_path": "...", "new_parent_class": "...", "remove_functions": [...], "compile": true, "save": false})` (dry-run it first) when the plan's task list schedules them together. Follow the plan's task structure.
3. Disconnect event entry exec pins — use `graph_cmd(command="disconnect", params={"asset_path": "...", "node_id": "...", "pin_name": "<exec output pin>", "graph_name": "..."})` to break the exec output on migrated event nodes. Take `node_id` and the exact `pin_name` of the event's exec output (normally `then`) from `get_subgraph`; never guess either.
3b. Delete orphaned nodes — call `blueprint_cmd(command="delete_orphaned_nodes", params={"asset_path": "...", "graph_name": "..."})` on each graph that had events disconnected. This removes dead node chains left after step 3. Event entry nodes are preserved (`UK2Node_Event` is skipped).
4. Remove migrated functions → verify compile after each (leaf-first order from plan): `blueprint_cmd` `remove_graph` (preview with `dry_run: true`, then apply with explicit `compile` and `save: false` and the preview's `validation_hash` as `expected_validation_hash`; `expected_fingerprint` is optional; pass `names: [...]` instead of `name` to remove several graphs as one all-or-none unit with one preview and one `validation_hash`) or `cleanup_migration` `remove_functions`
5. Handle migrated variables → verify compile after each. A variable the C++ class now declares as a native property is **handed over, not removed**: `blueprint_cmd` `adopt_native_member` with `mappings: [{"bp_variable": "...", "native_property": "..."}]`, `dry_run: true` first, then apply with `expected_fingerprint` from the dry run, `acknowledged_losses` equal to its `required_acknowledgment` (SaveGame keys) and `save: false`; it retargets the get/set nodes, carries default and placed-instance values and reads back fail-closed. A rename (`bp_variable` differs from `native_property`) needs a `[CoreRedirects]` property redirect: relay a `MISSING_PROPERTY_REDIRECT` line to the orchestrator, never edit ini files yourself. Only a variable with no native counterpart is removed with `blueprint_cmd` `remove_variable` (`dry_run: true` first; `MEMBER_REFERENCED` lists the nodes — retarget or confirm `remove_referencing_nodes`; `save: false`). Never use `cleanup_migration` `remove_variables` to move a variable into C++.
6. Remove migrated SCS components → verify compile after each: `blueprint_cmd` `remove_scs_component` (persists the package)

## Bounded Graph Operations — Guarded, Never a Cleanup Substitute

Steps 3 and 3b above are deliberately blunt: they disconnect migrated entry exec pins and then delete
orphaned nodes. For a specifically approved, bounded graph change — replacing a stale inherited entry,
copying or moving one node set between graphs, or pruning one entry's uniquely owned execution island
— that cleanup order is **not** the route, and a generic disconnect-plus-orphan-deletion pass is never
an acceptable substitute for ownership-aware pruning.

Use the guarded workflow in `resources/typed-blueprint-authoring.md` instead, one operation per
request through `graph.apply_patch`, with preview and an approved removable set:

| Approved task | Route | Never |
|---|---|---|
| Replace a stale inherited implementation entry, preserving the downstream body | `migration.op: "replace_entry"` with `target.implementation` and a complete `pin_map` | Disconnecting the stale entry and deleting the orphan chain by hand. |
| Move/copy one node set between two graphs of the same asset | `migration.op: "copy_subgraph"` / `"move_subgraph"` with explicit boundary mappings | Re-adding the nodes from the plan and re-wiring by hand. |
| Remove one `EventGraph` event (for example a retired inherited override) together with the execution chain it owns | `graph_cmd` `remove_nodes` with `node_ids` for the event and `cascade_exec_chain: true`, preview then apply | `remove_node` once per node, or hand-deleting the chain and leaving the event entry behind. |
| Remove one entry's uniquely owned execution island (the entry node itself is retained; this does not retire an ordinary editor-created `AnimNotify_*` event, which has no guarded removal route today) | `migration.op: "prune_island"` with the preview's approved removable set | Blanket orphan deletion that also removes shared nodes or links. |
| Move this Blueprint from a BPI to a native interface | `blueprint_cmd` `replace_interface` (or `migration.op: "replace_interface"`): `dry_run` first, then apply with the preview's `validation_hash` as `expected_validation_hash` (`blueprint_cmd` form: `expected_fingerprint` is optional; the `graph.apply_patch` form also takes `expected_fingerprint`) | Removing the BPI and re-adding stubs by hand (loses the body nodes' identity). |
| Re-point this asset's calls/casts of a BPI function to the new owner | `migration.op: "retarget_calls"`: preview, then apply with the exact `sites` echo | Deleting and re-creating the call nodes, or re-linking pins by hand. |
| Remove an interface and keep or drop its implementations | `blueprint_cmd` `remove_interface` with explicit `preserve_implementations`, `dry_run` first, then apply with the preview's `validation_hash` as `expected_validation_hash`. With `preserve_implementations: false` each interface event is removed with its island; read `removed_node_guids` and `retained_node_guids` (`shared`, `collapsed_graph`, `macro_instance`, `timeline`, `component_template`) in the preview before applying | Calling it without a preview, or `preserve_implementations: false` without recording the loss and the retained nodes. |
| Move a variable an AnimBP anim node reads to a native `UAnimInstance` member | `blueprint_cmd` `adopt_native_member` (`dry_run` first); proof with `anim_cmd get_animbp_info` `include:["bindings","property_access"]` | `remove_variable` with `remove_referencing_nodes` (it leaves anim bindings and property-access nodes dangling, and is refused with `MEMBER_REFERENCED`), or editing bindings by hand. |
| Re-point an AnimBP function binding or function slot (`initial_update`, `become_relevant`, `update`) to a native/other function | `anim_cmd` `rebind_function` (`dry_run` default true; rebind while the old function still exists; `expected_fingerprint` from `get_animbp_info`) | Deleting the old function first, or renaming it (the engine rename hook skips the slots). |
| Replace a Blueprint StateTree task/condition/evaluator/consideration by a native one | `statetree_cmd` `replace_node` (`dry_run` first, then apply; `get_node_bindings` before and after; `get_runtime_state` in PIE) | Changing the node type in the editor/by hand (the node ID changes and every binding is orphaned) or `statetree_compose` removals/re-adds. |

Rules for this branch:

- Preview first, then apply the identical intent with the preview token; keep `save=false` unless the
  migration plan carries explicit persistence authority.
- A node or link the entry does not uniquely own is `shared` or `blocked` in the preview partition and
  **stays**. `complete=false` means the scan budget was exhausted, never "nothing else to remove".
- `max_scanned_nodes` bounds native traversal, not MCP response capacity; there is no separate
  prune-node cap. Prune uses the bounded complete-or-refuse MCP route, and an oversized apply is
  refused before mutation. Use a partition preview, an exact approved-set preview, then apply with
  the second preview token; never paginate mutation approval. Every `core_cmd(batch_query)` rejects
  nested `graph.apply_patch` before any subcommand, regardless of rollback settings.
- Only lossless large-island inventory retrieval remains unsupported and is future scope; the bounded
  response guard is tracked at
  [CortexSandbox #102](https://github.com/etelyatn/CortexSandbox/issues/102).
- **Interface waves.** The implementers and callers of one BPI belong to **one reviewed wave** that the
  plan lists (from `reflect_cmd` `find_interface_implementers`): an executor migrates only the assets
  its plan assigns to it and never completes part of a wave on its own. `replace_interface` refuses an
  asset that still has an in-asset caller of the old interface (run `retarget_calls` first), refuses a
  derived Blueprint override of a mapped function, and a retargeted caller cannot reach an implementer
  that still implements only the BPI. `retarget_calls` has no replay: after a successful apply, preview
  again instead of resending. A refusal before mutation (`INVALID_OPERATION`, `STALE_PRECONDITION`, a rejected
  echo) changes nothing and a failed apply is restored from its journal (`rollback_status`); report either to the orchestrator. Procedure:
  `resources/cpp-migration.md` ("Interface and user-type replacement").
- If an inventory or apply outcome is missing or ambiguous, **Stop and reconcile** before any newly
  authorized mutation; never approve a partial set or retry blindly. See
  [`resources/typed-blueprint-authoring.md`](resources/typed-blueprint-authoring.md).
- A STAYING node that references a migrated variable is still a reported manual rewire — never a
  silent ownership decision, and never a graph rewrite.
- If the operation is unavailable in the running editor, the operation is **blocked**: record the
  editor/plugin identity, leave the asset untouched, and return the blocker to the orchestrator. Never
  fall back to the raw disconnect/delete steps, to `core_cmd(batch_query)`, or to `editor_cmd(run_python)`.
- Report the phase statuses (`apply`/`compile`/`readback`/`save`/`rollback`) and the durable locators
  from the response in the execution log, exactly as the plan's verification expects.


#### STAYING-Node Variable Reference Handling (When `goal: redesign`)

After cleanup, some STAYING BP nodes may reference variables that migrated to component classes. The Responsibility Map in migration-plan.md marks these with "rewiring needed" in the Notes column.

For each STAYING node that references a migrated variable:
- Report in the execution log: "STAYING node '{NodeName}' references migrated variable '{VarName}' (now on {ComponentClass}). Requires manual rewiring to access via component reference."
- Do NOT attempt automated graph rewiring — this is flagged for the user to handle post-migration.
- Count total rewiring-needed items and include in the execution summary.

If the count is 0, report: "No STAYING nodes reference migrated variables — clean migration."

### Fast Mode Compatibility

**Detection:** Fast mode is identified by the task range prefix. Tasks prefixed with "Fast-" (e.g., Fast-7, Fast-9) indicate fast mode. Tasks without prefix (e.g., Task 9, Task 11) indicate full mode. No separate mode flag is needed.

**Task-to-cleanup-step mapping in fast mode:**

| Fast Task | Cleanup Order Step | Action |
|-----------|-------------------|--------|
| Fast-7 | Step 1 | Validate collisions (auto-resolve if C++ name matches SCS name exactly; only stop if genuinely ambiguous) |
| Fast-8 | Step 2 | Reparent to C++ class |
| Fast-9 | Steps 3 + 3b | Disconnect events + delete orphaned nodes (one task in both modes) |
| Fast-10 | Step 4 | Remove migrated functions |
| Fast-11 | Step 5 | Remove migrated variables |
| Fast-12 | Step 6 | Remove migrated SCS components |

The cleanup sequence is the same as full mode — only the task numbering and the Fast-9 combination differ. The orchestrator passes the correct task range and the plan document contains the task definitions.

## Crash Detection Protocol

Before every MCP tool call, and after any MCP error:

**Detection:**
- If MCP tool returns ConnectionError, ConnectionReset, or ConnectionRefused: **STOP IMMEDIATELY**. Do not retry. Do not work around.
- If MCP tool does not respond within 30 seconds: check whether editor PID is alive. If PID is dead, treat as crash.

**Response:**
Return to orchestrator with structured crash report:
```json
{
  "status": "editor_crashed",
  "failed_task": <task_number>,
  "last_successful_task": <task_number>,
  "error": "<connection error message>",
  "recovery_hint": "restart_editor_and_resume"
}
```

**NEVER:**
- Retry MCP calls after connection loss
- Attempt to restart the editor yourself
- Skip the failing task and continue
- Use alternative tools to work around the crash

## Recovery

If a task fails:
- Do NOT attempt to fix it yourself
- Do NOT proceed to the next task
- Return the failure to the orchestrator with full context
- The orchestrator will present [fix/skip/stop] options to the user

**Tier 3 failure cleanup:** If a redesign migration with Tier 3 targets fails during execution, include in the failure report: "Secondary actor C++ files ({list from target_classes where type=SecondaryActor}) have no BP instances yet and can be safely deleted as part of cleanup." The orchestrator handles the actual deletion.

## Output

Append execution results to `migration-plan.md`. Use the Edit tool — if the `## Execution Log` heading already exists (from a retry), replace it; otherwise insert at the end before any closing content.

Update frontmatter `last_updated` and `phase: execute` as part of the same edit.

```markdown
## Execution Log

| Task | Status | Details |
|------|--------|---------|
| 9 | completed | No component name collisions |
| 10 | completed | Reparented to AJumpPad, compiled clean |
| ... |

### Node Mappings

| BP Node (GUID) | C++ Equivalent | Status |
|-----------------|----------------|--------|
| ReceiveActorBeginOverlap | NotifyActorBeginOverlap() | migrated |
| ... |
```

Do NOT write `03-node-mapping.json`. All execution data goes inline.

## Tools

- `blueprint_cmd` commands: `reparent`, `adopt_native_member`, `adopt_scs_into_native`, `rename_member`, `swap_scs_component_class`, `cleanup_migration`, `clear_recovery_block` (failed-recovery block whose authored state was restored; `dry_run` first), `compile`, `delete_orphaned_nodes`, `remove_graph`, `remove_variable`, `remove_scs_component`, `rename_scs_component`, `set_class_defaults`, `add_interface` / `remove_interface` (guarded: `preserve_implementations` and `dry_run` first; use it to clean up stale interface references during migration) / `replace_interface` (guarded move to another interface), `get_info`, `analyze_for_migration`
- `graph_cmd` `disconnect`, `get_subgraph` (nested AnimBP graphs by `graph_guid`/`graph_path`)
- `anim_cmd` `get_animbp_info` (read), `rebind_function` (guarded; live-capability only)
- `statetree_cmd` `get_node_bindings` (read), `replace_node` (guarded, UE 5.8+), `get_runtime_state` (read, PIE)
- `graph_cmd(command="apply_patch", ...)` — the guarded route for the bounded graph operations above
  (preview → apply with the preview token → readback); it is a standalone transaction and is never
  nested in a batch
- `core_cmd` `reload_asset` — discard unsaved edits (orchestrator rollback only)

A failed guarded run reports `blocked`, `in_memory_state`, `block_clearable_without_reload`, `block_reason` and `next_actions`. When `block_clearable_without_reload` is true, `clear_recovery_block` clears the block without discarding unsaved work (it re-verifies the recorded pre-call state and refuses on any difference); otherwise only `core_cmd` `reload_asset` clears it.

Saving is not an executor tool: Task 19 in the finalizer persists the Blueprint.
