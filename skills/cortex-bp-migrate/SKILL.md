---
name: cortex-bp-migrate
description: Blueprint-to-C++ migration pipeline with conversational analysis, plan-driven execution, visual progress tracking, and hard gates. Supports --audit, --resume, and --fast (streamlined mode for simple migrations).
---

# Blueprint to C++ Migration Pipeline

Migrate a Blueprint to C++ using either:
- Full mode (default): 4-stage pipeline, ANALYZE → PLAN → EXECUTE → COMPLETE, with hard gates
- Fast mode (`--fast`): 3-stage streamlined flow with a single approval gate for eligible simple migrations

## Blueprint/C++ completion checks

Before analysis or generation, read the project's `.agents/skills/ripper-blueprint-cpp-principles/SKILL.md` when it exists. Apply its four principles, including current project/Unreal conventions and meaningful naming, during the work and include its evidence-backed checklist in the completion report for every migration mode, including fast mode and "Everything possible". Audits/plans report inspected/planned coverage, not implemented delivery. This is a check within the existing pipeline, not another stage.

If the project has no shared principles skill, use this same four-part report against its agreed C++/Blueprint ownership boundary and the widget rules below:

```markdown
### Blueprint/C++ check

- [ ] Project and Unreal conventions — <Relevant project rules, Unreal patterns, reflected APIs and logical names; evidence or exception.>
- [ ] Correct ownership — <Native functionality/state and Blueprint presentation; evidence or exception.>
- [ ] Editable presentation — <Designer-owned visuals, localized FText references and templates; evidence or exception.>
- [ ] Verified integration — <Applicable references, build/compile, save/reload and affected behavior; evidence or gaps.>
```

Start unchecked; mark [x] only for completed scoped checks supported by actual evidence. Keep missing verification unchecked with its precise gap, and use N/A with a factual reason for genuine exceptions. Bare ticks, a native build alone, and matching display text do not prove Blueprint or localization integration. Do not add tests, runtime runs, or review stages solely to fill the checklist; unmet mandatory acceptance still requires correction or existing authorized disposition.

## Widget migration ownership and naming

For Widget Blueprints, migrate gameplay/state/action decisions and lifecycle to C++; keep designer-owned rendering in the Widget Blueprint. This applies in every mode, including "Everything possible" and fast mode.

- Native owns purchases, eligibility, data selection, subscriptions, entry recycling, and the semantic state (for example, locked or tutorial-active). Blueprint owns how that state looks: sizes, colors, fonts, padding, transforms, styles, animation, and layout. A color or visibility change driven by gameplay is not automatically a reason to hardcode its visual treatment in C++.
- Reuse the existing Designer tree and presentation functions. Send semantic state to a small Blueprint presentation hook where needed. Existing native text/image assignment is appropriate for binding model data; visual templates and display policies must remain editable in Blueprint defaults or existing presentation graphs. Do not introduce a view-model framework just for migration.
- Author widget labels and localized format templates as editable FText in the owning Widget Blueprint Class Defaults, preserving existing String Table IDs/keys and format arguments. C++ chooses labels from semantic state and formats model values; it should not embed designer-owned String Table paths/keys or presentation text in constructors. Keep approved copy/translations in the project's localization source and String Tables, not duplicate Blueprint literals. During migration, serialize defaults against the final native parent, then save/reload and verify typed String Table metadata and rendered labels; matching display text alone is insufficient.
- Before generating BindWidget fields, record old Designer name -> proposed native/Designer name. Follow project naming conventions, with descriptive PascalCase role names such as DescriptionRichTextBlock, UpgradeImage, BuyButton, and BalanceTextBlock. Do not copy placeholder names, numeric suffixes, or prefixes such as DescriptionText_1, Insert_Image_Here, Txt_ButtonText, or WBP_BuyButton into native APIs. Name methods for their actual effects.
- Rename the native field and Designer widget together using Unreal's reference-aware widget rename operation. Preserve graph references, animation targets, delegate/property bindings, focus targets, and references in child/referencing Blueprints. Do not perform raw UObject renames or binary replacements. Do not weaken required bindings to BindWidgetOptional to hide a mismatch.
- Before completion, inspect the C++ diff for presentation literals/setters and the Blueprint for retained styling/animation. Compile all affected widgets, confirm exact binding name/type pairs, and check the real owning screen after recycling/reopening. A native build alone does not prove repaired widget bindings or unchanged presentation.

## Entry Point

Parse user input for:
- **Blueprint path** (required, except for a project-wide `--audit`) — e.g., `BP_JumpPad` or `/Game/Blueprints/BP_JumpPad`
- **`--audit`** — run ANALYZE stage only, present design without executing. With a Blueprint path it audits that Blueprint. With no path, or with a content folder (for example `/Game/Blueprints`), it runs the Project-Wide Audit (see below). If combined with `--fast`, run analysis with auto-defaults and report fast mode eligibility, but stop after presenting the design (do not execute).
- **`--resume`** — detect and resume from saved migration state. If the plan's frontmatter contains `mode: fast`, resume within the Fast Mode Pipeline (route to Stage A/B/C based on `phase` and `current_task`).
- **`--fast`** — streamlined mode for simple migrations (1 gate instead of 4, fewer phases). Auto-detected eligibility; falls back to full pipeline if criteria not met.

## Fast Mode Eligibility

When `--fast` is specified, the pipeline checks eligibility AFTER the technical analysis (ANALYZE Step 2) completes. Eligibility cannot be checked before analysis because the criteria depend on analysis results.

**All criteria must be true:**

| Criterion | Check | Source |
|-----------|-------|--------|
| High confidence | `migration_confidence` = "high" | `blueprint_cmd analyze_for_migration` |
| No external dependents | `referencers` = 0 | `reflect_cmd(command="get_referencers", params={...})` |
| No child Blueprints | `blueprint_children_count` = 0 | `reflect_cmd(command="class_detail", params={...})` (reflect `class_detail`; `analyze_for_migration` does not emit it) |
| No timelines | `timelines` array is empty | `blueprint_cmd analyze_for_migration` |
| No event dispatchers | `event_dispatchers` array is empty | `blueprint_cmd analyze_for_migration` |
| No interfaces | `interfaces_implemented` array is empty | `blueprint_cmd analyze_for_migration` |
| C++ parent class | `parent_class_path` starts with `/Script/` (not `/Game/`); `parent_class` is the immediate parent, `native_parent_class` the first native ancestor | `blueprint_cmd analyze_for_migration` |
| No structural ConstructionScript | UserConstructionScript contains only visual-sync nodes (no structural logic) | `blueprint_cmd analyze_for_migration` + graph inspection |
| Single pass | All functional groups migrate in one pass (no HIGH-risk items requiring deferral) | Derived from functional group analysis |
| Not redesign goal | Goal is not "Redesign/restructure" | User-selected goal (or auto-selected by --fast) |

**If eligible:** Proceed with fast mode flow (see Fast Mode Pipeline below).

**If not eligible:** Report which criteria failed and fall back to full pipeline:
```
Fast mode not available for {BP_Name}:
  ✗ Has 3 referencers (fast mode requires 0)
  ✗ Implements IInteractable interface

Falling back to full pipeline (4-stage with gates).
```
The full pipeline continues from where fast mode left off — the analysis data is already collected, so ANALYZE Step 2 results are reused. The pipeline enters ANALYZE Step 3 (present design) directly using the auto-selected defaults (Goal: "Reusability / base class", Constraints: "No constraints", Scope: "Everything possible"). Do NOT re-ask goal questions — the user chose `--fast`, which implies these defaults.

## Resume Detection

If `--resume` flag OR `docs/migration/blueprint-to-cpp/{BP_Name}/migration-plan.md` exists:

1. Read `migration-plan.md` YAML frontmatter
2. Parse: `status`, `current_task`, `failed_task`, `phase`, `blueprint_hash`, `mode`, `goal`, `redesign_tier`, `asset_persisted`, `backup_path`, `backup_verified`, `vcs`, `git_commit_before`, `original_copy`, `restore_source`, `touched_dependents`, `placed_instances_baseline`
3. **Route by mode and phase:** If frontmatter contains `mode: fast`, resume within the Fast Mode Pipeline, otherwise in the full pipeline. `phase` takes the values `analyze`, `plan`, `prepare`, `execute`, `verify`, `finalize`, `complete`, and each is written at a defined step (see Phase Writes). Fast routing: Stage A for `analyze`/`plan`, Stage B for `prepare`/`execute`/`verify` (Stage B contains the PREPARE tasks and the inline verification), Stage C for `finalize`. Fast mode numbers its tasks 1-14 and full mode 1-21, so a task number is only meaningful together with `mode`. `phase` is a hint only: the readback below overrides it, and a stale `phase` is corrected from the readback.
4. **Route by goal:** If frontmatter contains `goal: redesign`, use redesign-aware analysis path in ANALYZE (extended presentation, tier classification, responsibility groups).
5. Verify workspace state. The asset itself is the source of truth, not `current_task`:
   - Do files in `files_created` actually exist on disk? Does the C++ class exist and compile?
   - Does the backup snapshot exist on disk? `core_cmd(command="asset_fingerprint", params={"paths": ["<backup_path>"]})` — a non-empty `package_saved_hash` means the file is saved; an empty hash means the backup was never saved (it is lost if the editor restarted).
   - **Measure persistence first.** `core_cmd(command="asset_fingerprint", params={"paths": ["/Game/.../BP_Name"]})`: a `package_saved_hash` different from `blueprint_hash` means the file on disk changed (persisted), whatever `asset_persisted` says; set the flag and correct the frontmatter (see In-Place Migration Model, measured persistence).
   - **Read the live Blueprint back.** Call `blueprint_cmd(command="analyze_for_migration", params={"asset_path": "/Game/.../BP_Name", "sections": ["variables", "functions", "scs_components", "graphs"]})`. `parent_class_path` equal to the target class means the reparent step is done; each migrated variable, function and SCS component already absent means its cleanup step is done. When the frontmatter disagrees with the readback, trust the readback and correct the frontmatter.
   - **After an editor crash or restart, unsaved edits are gone.** If the hash equals `blueprint_hash`, the asset on disk is the pristine original, so every EXECUTE step is pending regardless of `current_task`. In a still-running session the staged in-memory edits are live: trust the readback. If the hash differs, the disk holds the partially migrated state and the readback decides which steps remain.
   - **Staleness:** compare `blueprint_hash` (the original's `package_saved_hash` recorded before the first mutation) with the current hash only while the original is untouched; once they differ the plan itself changed the file, and the backup snapshot is the reference.
   - **Backup missing:** while the original is untouched, recreate and save it (the backup task, including the name-collision rule). Once the reparent is done never recreate it, because it would snapshot the half-migrated asset; record "no backup" and verify against the Pre-Migration Snapshot only.
   - **Placed-instance baseline:** if `placed_instances_baseline` is set, confirm the file still exists. While the original is untouched and level placements exist but no baseline was exported, export it now; after the reparent never create one (record "no baseline").
   - **Plans written by the retired rename-swap flow:** if a `BP_Name_Migration` asset exists, stop. That copy is not part of this flow and must not be renamed over the original; ask the user to delete it (`blueprint_cmd(command="delete", ...)` after confirmation) and restart. If the old flow was interrupted after it renamed the original to `BP_Name_Backup`, there may be no asset at the `BP_Name` path, only a redirector (check with `core_cmd(command="list_redirectors", params={"path": "/Game/...", "recursive": false})`), and referencers already point at the backup. Do not continue the migration: tell the user, and offer a source-control restore of both `.uasset` files, or repair by renaming the backup back to `BP_Name` with `blueprint_cmd` `rename` (this rewrites the referencers to the restored path), then restart the migration from the first PREPARE step.
6. Present resume point to user with options: [resume / rewind / restart]
   - **resume:** continue at the first task whose readback is not satisfied.
   - **rewind:** run Rollback (see In-Place Migration Model), keep the backup and C++ files, and re-run from the first EXECUTE step (collision validation).
   - **restart:** run Rollback, delete the backup and the files in `files_created`, and re-run from the first PREPARE step.
7. On resume: create TaskCreate entries for remaining tasks, continue from saved phase

## Pre-Flight Check (Task 0)

Before entering any stage, verify the editor is alive and MCP is healthy.

**Steps:**
1. Load the cortex-editor skill — checks the full diagnostic chain (editor process, port file, MCP connection, domains)
   - If all checks pass AND `blueprint` domain is registered -> proceed to ANALYZE
   - If editor not running OR port file stale -> go to step 2
   - If MCP connection fails but editor is running -> go to step 3
   - If `blueprint` domain is missing -> editor may need full restart (not just reconnect). Run `cortex-editor`, then re-run `cortex-editor`

2. **Editor not running:** Load the cortex-editor skill to start the editor
   - The skill handles: engine path lookup, background launch with `-AutoDeclinePackageRecovery`, port file polling (120s timeout), MCP verification
   - After the skill completes -> re-run `cortex-editor` to confirm `blueprint` domain is registered

3. **MCP connection failed (editor running):** Load the cortex-editor skill
   - `cortex-editor` retries `get_status` up to 4 times over ~55 seconds when initial connection fails. It is for when the editor process is healthy but the MCP client lost its connection. Prefer this over a full restart when the editor is still running.
   - If reconnect fails -> use `cortex-editor` (full restart cycle)

**This check runs:**
- At pipeline start (before ANALYZE)
- Before each phase (before EXECUTE, VERIFY, FINALIZE)
- After any editor crash recovery

**On failure after 2 retries (respecting pipeline-wide restart cap of 3):** Ask the user to choose:
```
Editor could not be started. Options:
[1] Retry — try starting editor again
[2] Manual — I'll start it myself, then continue
[3] Stop — abort migration
```
If user picks [2] Manual: wait for user to confirm editor is ready, then run `cortex-editor` to verify MCP connection and `blueprint` domain before proceeding.

**Note:** Do NOT use inline bash commands (`tasklist`, `grep`, port file globbing) for editor lifecycle operations. Always delegate to the Cortex core skills which handle edge cases (stale port files, PID validation, multiple editor instances) consistently.

**Never launch or restart the editor with raw bash commands** (e.g., `start "" "$ENGINE_PATH/..."` or `UnrealEditor.exe &`). Load the `cortex-editor` or `cortex-editor` skill instead. Raw launch bypasses graceful shutdown, port file management, and MCP verification.

### Pipeline-Wide Restart Limit

Track editor restarts in frontmatter field `editor_restarts`.

- Hard cap: `3` total restarts across the full migration pipeline
- Increment after every successful orchestrator-triggered restart (`cortex-editor`)
- If `editor_restarts >= 3`: stop immediately and present:
  ```
  Editor has restarted 3 times in this migration.
  This usually indicates an underlying engine/plugin issue.
  Please investigate manually (logs, crash report, plugin state), then resume with --resume.
  ```

### Pre-Phase Verification (referenced by all phases)

Before starting ANY phase:
1. Run `cortex-editor` — verify editor alive + MCP connected + `blueprint` domain registered
2. If editor is down -> use `cortex-editor` or `cortex-editor` as appropriate
3. Only proceed once MCP connection is confirmed and `blueprint` domain is registered
4. If editor cannot be started after 2 attempts (respecting pipeline-wide restart cap) -> present:
   ```
   Editor is down before phase start. Options:
   [1] Retry — try starting editor again
   [2] Manual — I'll start it myself, then continue
   [3] Stop — save progress, resume later with --resume
   ```
   If user picks [2] Manual: wait for confirmation, re-run `cortex-editor` before proceeding.

This prevents wasted phase execution when the editor is already dead.

### Session Model

All phases execute in the current session. There is no per-phase model selection; the workflow runs on whatever model the user's session uses. The phase guides (`resources/bp-migration-executor.md`, `resources/bp-migration-verifier.md`, `resources/bp-migration-finalizer.md`, `resources/cpp-migration-specialist.md`) contain the methodology.

**Why phase methodology matters:** During the BP_JumpPad migration, low-capability models confused TCP command names with MCP tool names, returned "UNKNOWN_COMMAND" errors, and couldn't distinguish "editor not running" from "stale port file." If your session model struggles with MCP tool calls, switch to a stronger model.

## In-Place Migration Model

The original Blueprint is migrated **in place**. It keeps its asset path, so every referencer (level placements, child Blueprints, variables and casts in other Blueprints) stays attached. There is no migrated copy and nothing is renamed.

**Backup task preconditions (Task 4 in full mode, Fast-2 in fast mode), in this order, before any write to the original:**

1. **Clean original.** `core_cmd(command="asset_fingerprint", params={"paths": ["/Game/.../BP_Name"]})` must report `is_dirty: false`. If it is dirty, stop and ask the user to save or discard the unsaved edits: `duplicate` would copy them into the backup, a later save would persist them, and a `reload_asset` rollback would silently drop them. Record its `package_saved_hash` as `blueprint_hash`; if a hash was recorded during ANALYZE it must still match, otherwise the plan is stale.
2. **Restore points.** (a) Record the version-control state: `vcs` (`git`, `p4` or `none`), and for git the output of `git rev-parse HEAD` as `git_commit_before`. (b) Always take a file copy of the pristine `.uasset` (clean, proven by step 1) to `<project>/Saved/Migration/{BP_Name}/BP_Name.uasset.orig`, record the path as `original_copy`, and record the package's baseline hash (`blueprint_hash`, step 1). **The copy is the pristine baseline of that package.** (c) Record `restore_source` for the package: `git` only when `git status --porcelain -- <uasset path>` is empty (the saved file equals the file at `git_commit_before`); otherwise `copy` (a saved but uncommitted package, or no or unsupported version control). When the original is not clean in git, stop and ask the user to commit or stash their changes; if they explicitly accept migrating on top of them, continue with `restore_source: copy`. HEAD is never assumed to be the baseline: a `git restore` of a package whose `restore_source` is `copy` would discard the user's saved, uncommitted work.
3. **Backup name.** `BP_Name_Backup` may already exist (a multi-pass migration, a re-run, or a backup kept from an earlier migration). Check with `asset_fingerprint` first. Never overwrite or delete it without asking the user: pick the next free name (`BP_Name_Backup2`, ...) and record it as `backup_path`. On resume, if `backup_path` exists only in memory (empty `package_saved_hash`) and the original is still untouched, save it instead of duplicating again.
4. **Create, save, verify.**

```
blueprint_cmd(command="duplicate", params={"asset_path": "/Game/.../BP_Name", "new_name": "BP_Name_Backup", "new_path": "/Game/..."})
blueprint_cmd(command="save", params={"asset_path": "<backup_path>"})
core_cmd(command="asset_fingerprint", params={"paths": ["<backup_path>"]})
```

`duplicate` only marks the new package dirty, and the editor restart in PREPARE runs with `save=no`, so the backup must be saved immediately or it is lost. Saving it is safe because the backup has no referencers and is not the migrated asset. `backup_verified` is true only when `asset_fingerprint` returns a non-empty `package_saved_hash` (computed from the saved file) and `is_dirty: false` for the backup. The backup is a **read-only snapshot**: never edit, compile-fix, reparent or open it for editing. It exists for comparison (`compare_blueprints`, `analyze_for_migration`) and as a keepsake. It is NOT a restore source.
5. **Placed-instance baseline.** Placed instances reference `BP_Name`, not the backup, so the backup cannot serve as their "before" state. When `reflect_cmd(command="get_referencers", params={...})` shows level placements, export them before the first mutation: `level_cmd(command="export_class_instances", params={"class": "/Game/.../BP_Name", "maps": ["/Game/Maps/Main"], "out_path": "<project>/Saved/Migration/{BP_Name}_placed_instances_baseline.json"})` (`class` accepts a Blueprint asset path; `maps` are the referencing map packages; `out_path` must be under `Saved`, `Content` or `Config`; `changed_only` defaults to true). The export reads **saved** maps only and refuses World Partition maps: ask the user to save open level edits first, and for a refused map record that the placed-instance check is not comparable instead of failing the task. Record the path as `placed_instances_baseline`. The verifier runs the same export after the migration and diffs it against this file. If the file is missing on resume or after a crash and the original is already reparented, record "no baseline" and report the check as not comparable instead of exporting a new baseline.
6. **Other unsaved assets.** The editor restart in PREPARE runs with `save=no` and discards unsaved edits in every open asset. Before it, ask the user to save or discard any other unsaved work (name the assets they mention and fingerprint them), and only then restart.

Record `backup_path`, `backup_verified`, `blueprint_hash`, `vcs`, `git_commit_before`, `original_copy`, `restore_source` and `placed_instances_baseline` in the frontmatter in that task's edit.

**Why there is no rename swap.** Earlier versions renamed the original to `_Backup`, fixed redirectors, then renamed a migrated copy to the original name. `IAssetTools::RenameAssets` runs `FAssetRenameManager::FixReferencesAndRename` (Engine/Source/Developer/AssetTools/Private/AssetRenameManager.cpp), which loads and rewrites every referencer to the renamed path. Renaming the original to `_Backup` therefore moves every referencer onto the backup, and the later rename of the copy leaves them there. Never rename or move the original and never promote a copy over it. Renaming the *backup* (the archive option) is safe only because the backup has no referencers; it leaves exactly one redirector at the old backup path, which has no referencers and is harmless. Never run `fixup_redirectors` over a folder as part of a migration.

**Persistence points.** Mutations stay in memory (dirty package) until something writes the package, and every write persists the whole package including earlier staged edits:

- `blueprint_cmd` `rename_scs_component` and `remove_scs_component` always write the package (they have no `save` option). `rename_scs_component` also saves each dependent Blueprint it touches (children); its response lists them per dependent.
- `blueprint_cmd` `cleanup_migration` writes the package unless `save` is `false`; `set_class_defaults` writes it only with `save: true` (every response reports `saved`). **Always pass `"save": false`** to them during EXECUTE.
- `blueprint_cmd` `save` (the finalize save task) and `core_cmd` `save_asset` write the package.
- `blueprint_cmd` `reparent`, `compile`, `remove_variable` and `delete_orphaned_nodes`, and `graph_cmd` `disconnect`, only stage changes.

Set `asset_persisted: true` in the frontmatter **before** issuing any call that can write the package (every call in the first three bullets, including `cleanup_migration` when `save` is not explicitly `false` and `set_class_defaults` with `save: true`), in the same edit that records the task. The flag is conservative bookkeeping: if the call then fails or is interrupted, it stays `true`.

**Dependent write set (complete before the first `rename_scs_component`; never repaired afterwards).** `rename_scs_component` saves every dependent Blueprint it finds, and a package that was saved without a pre-write copy cannot be restored. So the copies must exist first:

1. Read the complete referencer inventory: `reflect_cmd(command="get_referencers", params={"asset_path": "/Game/.../BP_Name", "limit": 500})`. `reflect_cmd(command="get_referencers", params={...})` has only `limit` (default 100; no offset or cursor) and reports `total` (rows returned) and `total_unfiltered` (all rows, config rows included). While `total < total_unfiltered`, call it again with a larger `limit`. If the inventory cannot be completed, **stop**: the rename is blocked until the user accepts renaming the component by hand or skipping it. A truncated list is a blocker, not something to patch after the save.
2. Every referencer whose `asset_class` is a Blueprint class (children, hard-referencing Blueprints) is a dependent. For each: `asset_fingerprint` must show `is_dirty: false` (otherwise the user saves or discards it, because the native save would persist its unsaved edits), then copy its `.uasset` to `<project>/Saved/Migration/{BP_Name}/dependents/` and record `{package, file, copy, baseline_hash: package_saved_hash, restore_source}` in `touched_dependents`, with `restore_source` chosen like the original's (`git` only when `git status --porcelain` for that file is empty, otherwise `copy`). Every copy must exist before the call. Maps chosen for the placed-instance baseline come from the same complete inventory.
3. Write `touched_dependents` to the frontmatter, then issue the rename. After the call, compare the dependents its response reports as saved with the manifest. A saved dependent the manifest lacks means there is no pre-write copy: stop, tell the user that package can only be recovered from version control, and do not describe the migration as having a complete rollback checkpoint.

**Measured persistence (authoritative).** Anyone can write the package behind the agent's back (the user pressing Save All, an editor shutdown prompt, a pause between sessions). So the flag never decides rollback or resume alone: re-run `asset_fingerprint` on `BP_Name` and compare `package_saved_hash` with `blueprint_hash`. A different hash means the file on disk changed: treat it as persisted, set `asset_persisted: true` and correct the frontmatter. An equal hash with `is_dirty: true` means staged edits only.

**Rollback** (abort, rewind, restart, or a failed verification the user does not want to fix):

Rollback restores the exact pre-migration bytes of every package that was written, then makes the editor reload them, then proves both. Do all three steps for the original and for every `touched_dependents` entry.

1. **Restore the bytes** (only for a package whose measured hash differs from its `baseline_hash`; a package that was never written needs no file restore):
   - `restore_source: git`: show the exact command (for example `git restore --source <git_commit_before> -- Content/.../BP_Name.uasset`; `p4 revert` for Perforce) and run it only after explicit confirmation.
   - `restore_source: copy` (always for a saved but uncommitted baseline, and for projects without version control): close the asset (`core_cmd(command="close_asset", params={"asset_path": "...", "save": false})`) and copy `original_copy` (or the dependent's `copy`) back over the `.uasset`. If the copy fails (sharing violation or read-only attribute), stop: ask the user to close the editor, copy the file (clearing the read-only attribute if needed), relaunch it, then continue with step 3 (the relaunch loads the restored bytes, so no reload is needed).
2. **Reload the resident package, in every case** (also after a git or Perforce restore, and when nothing was persisted): disk bytes alone do not change the loaded object, and a later save would write the discarded migration over the restored package. Tell the user that every unsaved edit to the package is dropped, then call `core_cmd(command="reload_asset", params={"asset_path": "/Game/.../BP_Name"})` for the original and for each dependent. `reload_asset` closes the editors, reloads the package from disk and reopens them; require `reloaded: true` in every result and stop on any error. Do not use `close_asset` as the reload: it only closes editors.
3. **Verify disk and memory.** `asset_fingerprint` for each package must show `package_saved_hash` equal to its recorded baseline (`blueprint_hash` for the original, `baseline_hash` for each dependent) and `is_dirty: false`. Then read back the live content by role. **Owning original:** `analyze_for_migration` (original parent class and the migrated members present again) and `blueprint_cmd list_scs_components` (the pre-rename component names; this lists only the Blueprint's own SCS nodes, so it is valid only here). **Dependent that inherits the component (a child Blueprint):** `list_scs_components` does NOT walk parent SCS nodes and will not list the inherited name even after a correct restore. Read it with `blueprint_cmd(command="export_snapshot", params={"asset_path": "<dependent>", "sections": ["components"], "out_path": "<project>/Saved/Migration/{BP_Name}/dependents/<name>_rollback_check.json"})`, which emits `inherited:<name>` records (with this child's own overrides) and compare against the pre-migration snapshot or the recorded names. **Reference-only dependent (a caller that merely references the component or class):** it owns no component; confirm that its recorded member references and overrides are back to the pre-rename names (`analyze_for_migration` sections or `graph_cmd` `search_nodes` for the old name), never via `list_scs_components`. Any mismatch stops the rollback with the package named; never continue to step 6 on an unverified restore.
4. Abort and restart only: delete the files in `files_created` and revert `files_modified` with the version-control tool the project uses (`git restore -- <path>` for a modified file after confirmation; there is no automatic mechanism otherwise, so list the files for the user) and rebuild afterwards if the editor is still running the C++ class. Rewind keeps the C++ files.
5. Abort and restart only: delete the backup, `blueprint_cmd(command="delete", params={"asset_path": "<backup_path>"})`. Rewind keeps the backup.
6. Update frontmatter `status: failed` (abort), `status: planned` with `phase: execute` and `current_task` set to the last PREPARE task (rewind), or restart from a fresh plan (restart), `asset_persisted: false` and `touched_dependents: []`.

## Phase Writes

Every `phase` value is written by exactly one step, in the same frontmatter edit that records that step. Fast mode writes the same values at its own steps:

| `phase` | Full mode writes it | Fast mode writes it |
|---------|---------------------|---------------------|
| `analyze` | ANALYZE Step 4 (initial plan document) | Stage A, A7 (plan document) |
| `plan` | PLAN Step 4 (task list appended) | Stage A, A7 |
| `prepare` | when the plan is approved, before Task 1 | when the single gate is approved, before Fast-1 |
| `execute` | Task 8 (editor restarted, class registered) | Fast-6 (same step) |
| `verify` | start of Task 16 (VERIFY) | start of Fast-13 (inline verification) |
| `finalize` | start of Task 18 (the finalizer's first step) | start of Fast-14 |
| `complete` | end of Task 21 (final report) | end of Fast-14 |

A crash between two writes leaves the earlier value. That is safe because resume reads the asset back (see Resume Detection) and corrects `phase`; never route on `phase` alone.


## Implementation Notes

### Content Anchors

When this skill references a location, use unique text anchors rather than line numbers.

### Append Mechanism (Idempotent)

When this skill says "append to migration-plan.md":
1. Read `migration-plan.md` first.
2. Locate the target `##` heading.
3. If the heading exists, replace that entire section (until the next `##` heading).
4. If the heading does not exist, insert the new section at the end.
5. Update frontmatter `phase` and `last_updated` in the same edit.

### Guide Scoping

The phase guides are long. Read only the sections relevant to the current phase:

| Phase | Reads |
|-------|-------|
| Executor | `resources/bp-migration-executor.md` — frontmatter + Pre-Migration Snapshot + Migration Scope + Generated C++ Code + Task List (tasks in range only) |
| Verifier | `resources/bp-migration-verifier.md` — frontmatter + Pre-Migration Snapshot + Migration Scope + Execution Log + Node Mappings |
| Finalizer | `resources/bp-migration-finalizer.md` — frontmatter + Execution Log + Node Mappings + Verification Results + Task List (tasks in range only) |

### Artifact Rules

Each migration produces at most 3 files:
- `migration-plan.md` — primary document, updated through all stages
- `design.md` — optional, complex migrations only
- `rollback.json` — machine-readable rollback state

Do NOT write legacy artifacts:
- `01-pre-migration.json`
- `02-migration-plan.json`
- `generated/*.h`
- `generated/*.cpp`
- `03-node-mapping.json`
- `04-verification.json`
- `05-rollback.json`
- `report.json`

## Fast Mode Pipeline

> **ROUTING:** If `--fast` was NOT specified, skip this entire section and proceed directly to **Stage 1: ANALYZE**.

**Applies when:** `--fast` flag is set AND eligibility check passes.

**Key differences from full pipeline:**
- 3 stages instead of 4 (ANALYZE+PLAN combined, EXECUTE+VERIFY combined, FINALIZE+COMPLETE combined)
- 1 approval gate instead of 4 (after plan generation, before execution)
- No goal questions (auto-select "Reusability / base class")
- No separate design approval gate
- Inline verification only (no separate verifier phase)
- Auto-archive backup after successful finalize
- 2 phase executions total (executor + finalizer, each following its guide)

**Fast mode flow:**

```
Stage A: ANALYZE + PLAN (no gate between them)
  └─ ONE approval gate ──────────────────────────
Stage B: EXECUTE + VERIFY (inline verification)
Stage C: FINALIZE + COMPLETE (auto-cleanup)
```

### Stage A: Analyze and Plan (Combined)

**Step A1: Pre-Flight Check**
Run Pre-Flight Check (Task 0) — same as full pipeline. Editor must be alive.

**Step A2: Technical Analysis (No Goal Questions)**
Skip the 3 conversational goal questions. Auto-select defaults:
- Goal: "Reusability / base class"
- Constraints: "No constraints"
- Scope: "Everything possible"

Call MCP tools (same as full pipeline ANALYZE Step 2):
1. `blueprint_cmd(command="analyze_for_migration", ...)`
2. `reflect_cmd(command="get_referencers", params={...})`
3. `reflect_cmd(command="class_hierarchy", params={...})`
4. `query_class_context`

**Step A3: Eligibility Gate**
Check fast mode eligibility criteria (from section above).
If not eligible -> fall back to full pipeline at ANALYZE Step 3.

**Step A4: Graph Node Inspection**
Read the migrating graphs with the PLAN Step 1 protocol: `graph_cmd` `list_graphs`, paged `search_nodes` inventory per graph, then `get_subgraph` with `compact: false` and `include_edges: true` on every node that carries logic, to capture pin values, connections, and logic. Build the Ground Truth Table mapping each BP node to its C++ equivalent. This step is NOT skipped in fast mode because it's critical for code accuracy.

**`compact: false` is REQUIRED on `get_subgraph`** — the default compact output strips hidden pins (world-context, self, class-reference) and position data that the migration Ground Truth Table depends on. Missing hidden pins means missing world-context arguments in generated C++ latent function calls.

(Full protocol: see PLAN Step 1. Key sub-steps: list all nodes per graph, inspect each node's pins/connections/defaults, build BP-node-to-C++-equivalent mapping table.)

**Step A5: Generate C++ Code**
Generate the C++ header and source files using the analysis results and Ground Truth Table. Apply all code generation rules (naming, includes, UPROPERTY/UFUNCTION macros, component initialization). Cross-reference every generated line against the Ground Truth Table.
(Full protocol: see PLAN Step 2 and Step 2.5. Key sub-steps: generate header with UPROPERTY/UFUNCTION declarations, generate source with component creation and function bodies, cross-reference every line against Ground Truth Table.)

**Checkpoint after A5:** At this point you have: analysis results, eligibility confirmed, Ground Truth Table, and generated C++ code. If your context is getting large, write `migration-plan.md` NOW (partial — snapshot + scope + ground truth + code) before generating the task list in A6. Complete the remaining sections in A7.

**Step A6: Generate Compressed Task List**
Fast mode uses a compressed task list. Tasks that are skipped or combined:

| Full Pipeline Task | Fast Mode | Reason |
|-------------------|-----------|--------|
| Task 1: Verify MCP | Keep (already done in A1) | — |
| Task 2: Staleness check | **Skip** | We just analyzed it |
| Task 3: Build.cs check | **Check only** (no pause on success) | Auto-add modules if needed |
| Task 4: Backup snapshot (clean check, restore points, duplicate + save + on-disk check) | Keep | Required (comparison + checkpoint) |
| Task 5-6: Write C++ | Keep | Required |
| Task 7: Build | Keep | Required |
| Task 8: Restart editor | Keep (automated) | Required |
| Task 9: Collision check | **Check only** (no pause on success) | Auto-resolve if possible |
| Task 10: Reparent | Keep | Required |
| Task 11: Disconnect events + delete orphaned nodes (cleanup steps 3 and 3b) | Keep | Required |
| Task 12-14: Remove funcs/vars/components | Keep | Required |
| Task 15: Smoke test | **Merge with verify** | Combined in Stage B |
| Task 16: Structural verify | **Inline** (compile + parent + count) | No verifier phase |
| Task 17: Dependency check | **Skip** | referencers = 0 (known) |
| Task 18: Final orphan sweep | Keep | Required |
| Task 19: Save | Keep | Required |
| Task 20: Recompile dependents | Keep (runs even with 0 dependents) | Safety |
| Task 21: Final report | Keep (simplified) | Required |

**Use the following 14-task list exactly as written.** The mapping table above is for reference only — do not re-derive the task list from the mapping.

**Effective fast mode task list (14 tasks):**

```
── PREPARE ──────────────────────────────────
Fast-1: Check/update Build.cs (auto, no pause)
Fast-2: Backup snapshot (clean check, restore points, duplicate, save, on-disk check; no placed-instance baseline because fast mode requires 0 referencers)
Fast-3: Write C++ header
Fast-4: Write C++ source
Fast-5: Build project
Fast-6: Restart editor, verify class

── EXECUTE (in place, on BP_Name) ───────────
Fast-7: Validate collisions (auto, no pause)
Fast-8: Reparent to C++ class
Fast-9: Disconnect events + delete orphans
Fast-10: Remove migrated functions
Fast-11: Remove migrated variables
Fast-12: Remove migrated SCS components

── VERIFY (orchestrator, not executor) ─────
Fast-13: Inline verification (compile + parent + components)

── FINALIZE ─────────────────────────────────
Fast-14: Final orphan sweep + save + recompile dependents + report
```

**Step A7: Write Plan Document**
Write `migration-plan.md` with all sections (same artifact model as full pipeline — Phase 3 single-document format). Include:
- YAML frontmatter with `mode: fast`, `complexity: simple`, compressed task list
- Pre-migration snapshot (inline)
- Design decisions (auto-generated, no user input)
- Generated C++ code (inline)
- Compressed task list

**Step A8: ONE Approval Gate**
Present the complete plan summary to the user:

```
Fast Migration: {BP_Name} → {ClassName}

  Confidence: HIGH
  Referencers: 0
  Components: {N} ({M} migrating, {K} staying)
  Graphs: {N} ({events} events migrating)
  Tasks: 14 (compressed from 21)
  Estimated: ~5-8 minutes

  Migrating:
    Variables: {list}
    Functions: {list}
    Components: {list}
  Staying in BP: {list or "nothing"}

  C++ class preview:
    {ClassName} : {ParentClass}
    Components: {list}
    Overrides: {list}

  [Approve]       — execute all tasks automatically
  [Review]        — show full C++ code before approving
  [Full Pipeline] — switch to full 4-stage pipeline with gates
  [Cancel]        — abort migration
```

**If IMPROVEMENTs were flagged in Step A5:** Add an additional option to the gate:
- [Review improvements] — show faithful vs. improved code, choose which to use

Present the faithful/improvement binary choice (same format as full pipeline Step 5) before executing. The faithful version is always the default.

- **[Approve]:** Proceed to Stage B. Update frontmatter: `status: approved`.
- **[Review]:** Show full generated C++ code. Then re-present the gate.
- **[Full Pipeline]:** Fall back to full pipeline at PLAN Step 4 (plan approval gate). The plan document already exists, so the full pipeline picks up from the plan review.
- **[Cancel]:** Abort. Clean up plan document.

### Stage B: Execute and Verify (Combined)

**Step B1: PREPARE tasks (orchestrator inline)**
Handle Fast-1 through Fast-6 directly. Same as full pipeline PREPARE but:
- Fast-1 (Build.cs): auto-add modules, don't pause for approval. If modules need adding, add them and log it.
- Fast-6 (restart): automated via `cortex-editor` (same as Phase 2)
- Update frontmatter after each task (same as Phase 2 Task 4). Use numeric IDs (1-14) in `current_task` regardless of mode — the `mode: fast` field distinguishes fast from full pipeline. Write `phase: prepare` before Fast-1, `phase: execute` at Fast-6, `phase: verify` at the start of Fast-13 and `phase: finalize` at the start of Fast-14 (see Phase Writes).

**Step B2: Pre-phase** Run Pre-Phase Verification.

**Step B3: Execute executor phase** — follow `resources/bp-migration-executor.md`, using:
- Full text of migration-plan.md
- Task range: Fast-7 through Fast-12 (EXECUTE tasks only)

**EXECUTE tasks:**
The executor phase handles Fast-7 through Fast-12. Same cleanup order as full mode:
1. Validate collisions (auto-resolve: if C++ component name matches SCS name, that's expected — skip)
2. Reparent
3. Disconnect events + delete orphaned nodes (combined into one task)
4. Remove functions
5. Remove variables
6. Remove SCS components

**Step B4: Inline verification (no separate verifier phase)**
After the executor phase completes, run Fast-13 inline:
1. Compile `BP_Name` -> must compile clean
2. Verify parent class is the target C++ class
3. Compare component count against pre-migration snapshot
4. Verify migrated variables are gone
5. Verify migrated functions are gone
6. Check orphaned node count = 0

**NO verification gate in fast mode.** If all checks pass -> proceed directly to Stage C.

**If any check fails:** Update frontmatter `complexity: complex` (prevents circular routing back to inline verification), then stop and present:
```
Fast mode verification failed:
  ✗ {check}: {details}

Options:
[1] Fix — investigate and retry
[2] Full verify — run the full verifier phase on current state (does NOT re-execute migration)
[3] Stop — save progress, resume later
```

### Stage C: Finalize and Complete (Combined)

**Pre-phase:** Run Pre-Phase Verification.

**Execute finalizer phase** — follow `resources/bp-migration-finalizer.md`, using:
- Full text of migration-plan.md
- Task range: Fast-14

The finalizer phase handles in one task:
1. Final orphan sweep and clean compile of `BP_Name`
2. Explicit save (`blueprint_cmd` `save`)
3. `recompile_dependents` (should be 0 dependents, but run anyway for safety)
4. Verify backup exists
5. Append final report section to migration-plan.md
6. Write rollback.json

**Auto-cleanup (no backup menu in fast mode):**
After the finalizer phase completes:
- If `backup_verified: true` -> auto-archive the backup to `/Game/Migration/Backups/<leaf of backup_path>` (the recorded name, e.g. `BP_Name_Backup2` after a collision) with `blueprint_cmd` `rename` (moved out of content browser sight; safe because the backup has no referencers). The rename leaves one redirector at the old backup path; leave it (it has no referencers) and do NOT run `fixup_redirectors`.
- If `backup_verified: false` -> log explicit warning: "WARNING: No backup snapshot exists. The original Blueprint can only be recovered from source control."
- Report: "Backup auto-archived to /Game/Migration/Backups/ (fast mode). Delete manually when confident, or use source control to recover if needed."

**Final output:**
```
Fast Migration Complete: {BP_Name} → {ClassName}

  Duration: {time}
  Tasks: 14/14 completed
  C++ class: {ClassName} ({header_path})
  Blueprint: /Game/.../{BP_Name} (reparented)
  Backup: auto-archived to /Game/Migration/Backups/

  Plan: docs/migration/blueprint-to-cpp/{BP_Name}/migration-plan.md
```

Update frontmatter: `status: completed`, `phase: complete`.

## Stage 1: ANALYZE

**Goal:** Understand user goals, analyze the Blueprint technically, present a migration design for approval.

### Step 1: Ask Goal Questions (Conversational — Before Any MCP Calls)

Ask the user one question at a time:

1. "Why are you migrating this Blueprint?" — options: Performance, Reusability/base class, Complexity management, Cleanup/tech debt, Redesign/restructure
2. "Any constraints for this migration?" — options: Keep specific things in BP, Avoid adding module dependencies, No constraints
3. "What scope are you thinking?" — options: Everything possible, Logic only (keep visual BP), Specific features (I'll choose), Not sure (recommend for me)

### Logic vs Cosmetic Check

Before recommending what to migrate, separate the semantic decision from its visual treatment. Does game logic depend on the value, or does it only render that state?

**Moves to C++ (logic-driven):** State, action eligibility, and values that affect game rules, persistence, collision, or simulation. For UI, migrate the decision to show a locked/tutorial/selected state; keep its color, sizing, layout, and animation treatment authored in BP. A gameplay trigger alone does not make visual parameters native responsibilities.

**Stays in BP (purely cosmetic):** Operations where NO other logic reads or reacts to the value — decorative colors, visual-only material swaps, spatial construction for decorative geometry (door frames, wall segments where no gameplay depends on positions).

See `cpp-migration.md` "Logic vs Cosmetic" section for the full classification.

### Step 2: Run Blueprint Analysis (Technical — Via MCP Tools)

Call these MCP tools in sequence:
1. `blueprint_cmd(command="analyze_for_migration", params={"asset_path": "..."})` — full Blueprint snapshot. Pass `sections` (for example `["variables", "functions", "graphs", "timelines"]`) to bound the response; an unknown section is refused before any output.
2. `reflect_cmd(command="get_referencers", params={...})` — dependency scan (children, level placements, external callers)
3. `reflect_cmd(command="class_hierarchy", params={...})` — parent class chain
4. `query_class_context` — existing C++ in project
5. `blueprint_cmd(command="graph_metrics", params={"asset_path": "..."})` — reachability-aware logic budget per entry (`functional_nodes`, `conditionals`, `max_getter_fanout`, `ghost_entries`, `unreachable`, `violations`). Use `totals.functional_nodes` as the complexity signal instead of raw node counts; `totals` also carries `direct_functional_nodes`, `macro_instances` and `macro_expansion_nodes` (`functional_nodes = direct_functional_nodes + macro_expansion_nodes`, so a reviewer can reconcile against the authored unit), plus `entry_nodes`, `result_nodes`, `unreachable_nodes`, `disabled_nodes` and `all_nodes` (every authored node of the Blueprint's own graphs, counted once). Pass `asset_paths` (array, instead of `asset_path`) to measure several Blueprints in one call: `{assets: [payload | {asset_path, error}], count}`. Unconnected entries and unreachable nodes are not logic to migrate. A `max_getter_fanout` above 1 means one variable getter feeds several consumers: `graph_cmd` `split_getter` gives each extra consumer its own get node (preview with `dry_run`), and `blueprint_cmd(command="find_variable_references", params={"asset_path": "...", "variable": "..."})` lists every get/set of one variable with the live entries that reach it and its consumers (a variable's uses by name are also matched by `blueprint_cmd` `search`, as `variable_get`/`variable_set`). `blueprint_cmd` `get_info` lists the interfaces the Blueprint itself implements (`interfaces`).

**Widget Blueprints:** `analyze_for_migration` lists the FULL widget tree in `widgets` (pre-order), each row carrying `is_variable` and `bound_events_in_graph`; `entity_summary` keeps only the variable or event-bound widgets. Only widgets with `is_variable: true` (the `entity_summary` widget entries) become BindWidget candidates; plain layout widgets stay in the Designer. `umg_cmd` `get_tree` emits `is_variable` but not `bound_events_in_graph`; take that field from the analysis. Guard: plugin builds that predate UnrealCortex #119 report `type: "WidgetBlueprint"` (not `Widget`) and can return an empty `widgets` array for a Widget Blueprint that has widgets. If the Blueprint is a Widget Blueprint (`type` is `Widget` or `WidgetBlueprint`) and `widgets` is empty, read the tree with `umg_cmd(command="get_tree", params={"asset_path": "..."})` and treat that as the widget inventory. A `get_tree` read is complete only when its response reports `tree_complete: true`; otherwise re-read with a larger `max_nodes`/`depth` before planning. Never plan BindWidget fields from an empty or incomplete tree.

**Type vocabulary:** `type` is one of `Interface`, `FunctionLibrary`, `MacroLibrary`, `AnimBlueprint`, `EditorUtility`, `Widget`, `Component`, `Actor`, `Object`, `Unknown`. `parent_class` is the immediate parent without the `_C` suffix, `native_parent_class` the first native ancestor, `parent_class_path` the object path.

**Animation Blueprints (`type: AnimBlueprint`):** `graph_metrics` skips animation/state-machine graphs and `AnimGraphNode_*` nodes are unsupported for migration confidence, so the generic analysis alone does not describe the anim graphs. Add: `graph_cmd(command="list_graphs", params={"asset_path": "...", "include_subgraphs": true})` (state, transition and conduit graphs with `graph_guid`/`path`; read one with `get_subgraph` by `graph_guid`, or `graph_path` when `graph_guid_unique` is false), and `anim_cmd(command="get_animbp_info", params={"asset_path": "...", "include": ["bindings", "node_functions", "property_access", "lifecycle", "notify_handlers"]})`. Plan the native `UAnimInstance` base from `bindings`/`property_access` (`root_declared_in:"blueprint"`), `node_functions`, `lifecycle` (`native_equivalent`, `non_thread_safe_calls`, `uses_multithreaded_update`) and `notify_handlers`; `unsupported_binding_nodes` or `truncated` means the analysis is incomplete. Migration order: reparent, `adopt_native_member` for variables (retargets anim bindings and property-access nodes), `anim_cmd rebind_function` for functions (dry run first, while the old function exists; then retire the old function with `blueprint_cmd remove_graph`). `notify_handlers` is mapping/readiness only (`native_declares`, `conflict`): guarded removal of an ordinary editor-created `AnimNotify_*` event entry is currently unavailable (`retire_entries` refuses non-override events, `prune_island` keeps the entry; open request `docs/requests/graph/2026-11-05-graph-policy-driven-reviewed-removal-node-families.md`), so do not plan a native handler for a shipped AnimBP expecting Cortex to retire the event. The commands move references and data, never logic; sequence and details: `resources/cpp-migration.md` ("StateTree Task and AnimBP Binding Migration").

**StateTree task/condition Blueprints:** use the `cortex-statetree` skill (`replace_node`, UE 5.8+) after the native node exists; the same resource has the Ripper-derived sequence.

From the results:
- Compute functional groups and coupling matrix from the `graphs`, `per_graph_elements`, `variables` and `functions` data and the `graph_metrics` entries
- Classify risk: timelines = HIGH, event dispatchers = MEDIUM, simple events = LOW
- Classify UserConstructionScript nodes: visual_sync stays in BP, structural moves to C++ (see cpp-migration.md resource, "Visual Sync Classification")
- Build SAFE/WARNING/BREAKING dependency impact table

#### Redesign Analysis (When Goal = "Redesign/restructure")

When the user selects "Redesign/restructure" as the migration goal, perform additional analysis after the standard MCP tools:

1. **Responsibility detection** — group BP functions, variables, and components by logical responsibility. Use functional group analysis from coupling matrix. Name each group by its domain (for example, "Health Management", "Movement", "Combat", "UI Binding"). A responsibility = a cohesive set of variables + the functions that read/write them + the components they reference.
2. **Existing C++ integration scan** — use `query_class_context` results to identify existing C++ classes that overlap with detected responsibilities. Also call `reflect_cmd(command="find_usages", params={...})` on key BP functions/variables to find cross-references. Flag merge opportunities where BP logic duplicates existing C++ functionality. **Early exit:** if no overlap found after checking BP parent class and its siblings in the hierarchy, skip further scanning. Do not exhaustively search the entire project.
3. **Tier classification** — classify the migration using these rules:

   **Default hierarchy:** Tier 1 > Tier 2 > Tier 3. Always prefer the lower tier.

   - **Tier 1 (Component extraction):** Responsibilities map to self-contained components. *Indicators:* groups have clear data ownership, minimal cross-group variable access, groups map to standard component patterns.
     - Use `USceneComponent` (or subclass) if the responsibility involves spatial data (transforms, attachment, collision)
     - Use `UActorComponent` if the responsibility is pure logic with no spatial meaning
   - **Tier 2 (Subsystem/utility extraction):** Logic is stateless or shared across multiple actors. *Indicators:* functions don't reference `this` actor's instance state, logic is called from multiple BPs, utility/helper pattern.
     - `UWorldSubsystem` — state scoped to current level, destroyed on level transition
     - `UGameInstanceSubsystem` — state persists across level transitions
     - `UBlueprintFunctionLibrary` — purely stateless utility functions
   - **Tier 3 (True actor split):** BP genuinely represents multiple distinct game entities. *Indicators:* responsibility groups have no shared state, different groups are placed/referenced independently, groups represent different actor archetypes. **Tier 3 is rare — default to Tier 1 unless strong evidence of distinct entities. Tier 3 is specified but unvalidated.**

   **Tiebreaker: actor-state reference = Tier 1.** If a responsibility group references actor instance state (member variables, components), it is Tier 1 regardless of how many BPs share the pattern. Tier 2 is reserved for truly stateless logic or logic whose state lives in a subsystem.

   **Construction script exclusion:** If a responsibility group contains UserConstructionScript nodes with structural logic, it cannot extract to a component (only actors have UserConstructionScript). These nodes must stay on the primary class or remain in BP.

   **Existing C++ merge detection:** Before generating new component/subsystem classes, check if the project already has a matching C++ class (for example, an existing `UHealthComponent`). Use `reflect_cmd(command="class_hierarchy", params={...})` under `UActorComponent` and `query_class_context`. If found, propose merging into the existing class rather than generating a duplicate.

4. **Target class mapping** — for each responsibility group, assign a target C++ class:
   - Class name following Unreal conventions (Components: `U{Responsibility}Component`, Subsystems: `U{Name}Subsystem`, Secondary actors: `A{Name}`)
   - Parent class (`UActorComponent` vs `USceneComponent` for Tier 1; subsystem type for Tier 2)
   - UCLASS specifiers: primary class gets `Blueprintable` if source BP was; components get `BlueprintSpawnableComponent` if addable in BP editors; internal-only components get `ClassGroup=(Custom)`
5. **Serialize responsibility groups** — write a `## Responsibility Groups` section to migration-plan.md with named groups and their member items (variables, functions, components). This is the concrete input for redesign validation/refinement during PLAN (see `resources/cpp-migration-specialist.md`).

### Step 3: Present Migration Design

Synthesize user goals (Step 1) with technical analysis (Step 2). Present:

1. **Blueprint summary** — components, variables, functions, complexity, parent class
2. **Functional groups** with coupling warnings (max 6 groups; merge small ones)
3. **Dependency impact table** — SAFE/WARNING/BREAKING per public member
4. **Scope recommendation** — based on user's stated goals. **Apply anti-over-engineering filter:** do NOT recommend migrating spatial construction, visual setup, or component configuration — these stay in BP regardless of scope setting. See "Anti-Over-Engineering Rule" in `resources/cpp-migration-specialist.md` and "When NOT to Migrate" in `resources/cpp-migration.md`.
5. **MIGRATING / STAYING / DEFERRED columns** — what moves to C++, what stays in BP, what's deferred. The STAYING column must explicitly list items kept in BP with reasons (not just "everything else").

#### Extended Presentation (When Goal = "Redesign/restructure")

When goal is "Redesign/restructure", the design presentation adds these sections after the standard content:

6. **Architecture proposal** — describe the target class structure:
   - Primary class name, parent, and UCLASS specifiers
   - Extracted classes (components, subsystems, or secondary actors) with their types and parents
   - Rationale for each extraction (why this responsibility is a separate class)
   - Tier classification with justification
7. **Responsibility map** — which BP items go to which target class:

   | Item | Target Class | Type | Action |
   |------|-------------|------|--------|
   | MaxHealth, CurrentHealth | UHealthComponent | Component (Tier 1) | MIGRATING |
   | TakeDamage(), OnHealthChanged | UHealthComponent | Component (Tier 1) | MIGRATING |
   | MovementSpeed, JumpForce | AMyCharacterBase | Primary | MIGRATING |
   | BeginPlay, Tick | AMyCharacterBase | Primary | MIGRATING |
   | Widget reference | BP | -- | STAYING |

8. **Integration points** — how extracted classes communicate, using this decision table:

   | Pattern | When to Use |
   |---------|------------|
   | Cached `UPROPERTY()` pointer | Owner -> Component (primary class holds component pointers set in constructor) |
   | `GetOwner<T>()` | Component -> Owner (tightly coupled, single owner type) |
   | `IInterface` + `Execute_*()` | Component -> Owner (reusable component, multiple possible owner types) |
   | `DECLARE_DYNAMIC_MULTICAST_DELEGATE` | One-to-many notification, decoupled (for example, OnHealthChanged) |
   | Owner mediation | Component -> Component (A calls owner, owner calls B) |
   | `UInterface` | Cross-actor communication (Tier 3) |

   **Anti-pattern:** avoid `GetComponentByClass<>()` for frequently-accessed components from the owner — use cached `UPROPERTY()` pointer set in constructor instead. Reserve `GetComponentByClass` for external/cross-actor lookups only.

   **Component-to-component:** recommend pattern 1 (owner mediation) or 2 (delegates). Explicitly discourage direct `GetOwner()->FindComponentByClass<OtherComp>()` which couples components to each other.

9. **Variable reference analysis** — identify STAYING BP nodes that reference MIGRATING variables. These nodes will need rewiring to access data via component (for example, `HealthComp->MaxHealth` instead of `MaxHealth`). List them explicitly as "requires rewiring after migration."
10. **Tier classification** — present as adjustable: "This is classified as Tier {N} ({description}). Is this the right decomposition, or should any of these be split differently?"
11. **For Tier 3 only: Manual migration steps** — list steps requiring human judgment. Add warning: "Tier 3 (true actor split) is an advanced migration pattern. The automated portion handles C++ generation and primary class reparent. All secondary actor placement and reference updates are manual. Proceed?"

### Step 4: Hard Gate — User Approves Design

Present the migration design and ask the user for approval:
- [Approve] — proceed to PLAN stage
- [Adjust scope] — user modifies scope, moves items between MIGRATING/STAYING/DEFERRED columns
- [Adjust tier] — user changes tier classification or target class assignments (redesign only)
- [Cancel] — abort migration

On approval, write `docs/migration/blueprint-to-cpp/{BP_Name}/migration-plan.md` with initial content:

~~~markdown
---
blueprint: /Game/.../{BP_Name}
target_class: {ClassName}
target_header: Source/{Module}/{ClassName}.h
target_source: Source/{Module}/{ClassName}.cpp
status: planned
current_task: 0
total_tasks: 0          # Updated in PLAN stage
failed_task: null
phase: analyze
created: "{ISO timestamp}"
last_updated: "{ISO timestamp}"
blueprint_hash: {package_saved_hash of the original from core_cmd asset_fingerprint, recorded at ANALYZE and re-recorded by the backup task}
migration_pass: 1
total_planned_passes: 1
deferred_groups: []
tasks: []               # Populated in PLAN stage
files_created: []
files_modified: []
editor_restarts: 0
asset_persisted: false     # set true BEFORE any call that can write the package (see In-Place Migration Model); never reset except by rollback
backup_path: null          # /Game/.../{BP_Name}_Backup, set by the backup task (Task 4 / Fast-2)
backup_verified: false     # true once asset_fingerprint shows a saved, clean backup
placed_instances_baseline: null  # Saved/ path of the pre-migration export_class_instances report, when level placements exist
vcs: null                  # git | p4 | none, recorded by the backup task
git_commit_before: null    # git rev-parse HEAD at the backup task (git projects)
original_copy: null        # Saved/Migration/{BP_Name}/BP_Name.uasset.orig, the pristine baseline copy
restore_source: null       # git | copy, how the original is restored (git only when its file was clean in git)
touched_dependents: []     # complete write set before rename_scs_component: [{package, file, copy, baseline_hash, restore_source}]
complexity: {simple or complex}  # From Migration Complexity Classification
goal: {performance|reusability|complexity|cleanup|redesign}
redesign_tier: null       # Set to 1, 2, or 3 when goal is "redesign"
target_classes: []        # List of {name, type, parent, file_h, file_cpp} for multi-class output
---

# {BP_Name} -> {ClassName} Migration

## Pre-Migration Snapshot

| Field | Value |
|-------|-------|
| Blueprint | `/Game/.../{BP_Name}` |
| Parent Class | `{parent}` |
| Type | `{type}` |
| Compiled | `{yes/no}` |
| Total Nodes | `{N}` |
| Migration Confidence | `{high/medium/low}` |
| Referencers | `{N}` |
| Children | `{N}` |

### Variables

| Name | Type | Default | Exposed | Category | Usage Count |
|------|------|---------|---------|----------|-------------|
| ... |

### SCS Components

| Name | Class | Is Root |
|------|-------|---------|
| ... |

### Graphs

| Name | Nodes | Events | Variables Read | Variables Written | Components Referenced |
|------|-------|--------|----------------|-------------------|----------------------|
| ... |

## Design Decisions

- {3-5 bullets from ANALYZE synthesis}

## Migration Scope

| Migrating to C++ | Staying in Blueprint | Deferred |
|-------------------|---------------------|----------|
| ... | ... | ... |

<!-- When goal = "redesign" — add these sections -->

## Responsibility Groups

| Group Name | Variables | Functions | Components | Target Class |
|-----------|-----------|-----------|------------|-------------|
| {name} | {list} | {list} | {list} | {TargetClass} |
| ... | ... | ... | ... | ... |

## Architecture Proposal

**Tier:** {1: Component extraction | 2: Subsystem extraction | 3: Actor split}

**Target Classes:**

| Class | Type | Parent | UCLASS Specifiers | Purpose |
|-------|------|--------|-------------------|---------|
| {PrimaryClass} | Primary | {BP parent} | Blueprintable | Main actor identity |
| {ComponentClass} | Component | UActorComponent/USceneComponent | BlueprintSpawnableComponent | {responsibility} |
| ... | ... | ... | ... | ... |

## Responsibility Map

| BP Item | Target Class | Action | Notes |
|---------|-------------|--------|-------|
| {var/func/component} | {TargetClass} | MIGRATING / STAYING | {rewiring needed?} |
| ... | ... | ... | ... |

## Integration Points

| From | To | Pattern | Detail |
|------|-----|---------|--------|
| {PrimaryClass} | {ComponentClass} | Cached UPROPERTY | `UPROPERTY() UHealthComponent* HealthComp` |
| {ComponentClass} | {PrimaryClass} | GetOwner<T> | `GetOwner<APrimaryClass>()` |
| ... | ... | ... | ... |

<!-- Tier 3 only -->
## Manual Migration Steps

- [ ] {Step requiring human judgment — for example, place secondary actors in levels}
- [ ] ...
~~~

Do NOT write `01-pre-migration.json` or `02-migration-plan.json`. All this data is now inline.

Optional `design.md` decision (make this decision NOW, during ANALYZE): Only create a separate `design.md` if ANY of:
- Multi-pass migration (`total_planned_passes > 1`)
- Any HIGH risk items (timelines, event dispatchers, interfaces)
- Deferred groups that need explanation
- Complex dependency chains requiring detailed analysis

Simple migrations (like BP_JumpPad: high confidence, 0 referencers, no timelines) should NOT generate `design.md`.

**If `--audit` flag:** Save the migration report to file (see below), then present design and exit.

### Save Migration Report to File

**After presenting the migration design (audit or full mode), always save the complete recommendations to a persistent file.** This ensures the analysis survives editor restarts and can be referenced in future sessions.

Write to: `docs/migration/blueprint-to-cpp/{BP_Name}/migration-report.md`

Contents:
- Audit summary (outcome, reasoning)
- Migration analysis table (what moves, what stays, why)
- Blueprint integration guide (what to remove, what to keep, step-by-step integration)
- Warnings and notes
- Timestamp

Report to user: "Migration report saved to `docs/migration/blueprint-to-cpp/{BP_Name}/migration-report.md`"

### Project-Wide Audit (`--audit` without a Blueprint path, or with a folder)

Audits many Blueprints without executing anything. Do not write a per-Blueprint `migration-plan.md`; the only artifact is the aggregated report.

1. **Export the analysis in one call.** `blueprint_cmd(command="export_migration_analysis", params={"path_prefix": "/Game/...", "types": ["Actor", "Widget", "Component", "FunctionLibrary", "Object"], "sections": ["variables", "functions", "graphs", "timelines", "event_dispatchers", "interfaces_implemented", "complexity_metrics", "entity_summary", "graph_metrics"], "out_path": "<project>/Saved/Migration/audit_analysis.jsonl"})`. Use `paths` (array) instead of `path_prefix` to audit an explicit list. `types` uses the `blueprint_cmd` `list` vocabulary (`Interface`, `FunctionLibrary`, `MacroLibrary`, `AnimBlueprint`, `EditorUtility`, `Widget`, `Component`, `Actor`, `Object`, `Unknown`; case-insensitive); the export has no `exclude_types`, so list the families to keep. Add `"widgets"` to `sections` when Widget Blueprints are in scope and apply the widget guard from ANALYZE Step 2. The command writes the JSONL (one `{asset_path, analysis, graph_metrics?}` row per Blueprint; failed assets are `{asset_path, error_code, error_message}` rows) and an `audit_analysis.index.json` with one row per Blueprint: `name`, `asset_path`, `type`, `parent_class`, `native_parent_class`, `parent_chain`, `metrics` (`functional_nodes`, `has_tick`, `unreachable_nodes`, `conditionals`), `violations`, `migration_confidence`, `unsupported_node_types`, `blockers`. Read the index first; open JSONL rows only for the assets you rank. Check `totals.matched_assets` and `warnings` (a folder that matched nothing is reported) and list the error rows. It is synchronous and can take minutes on large folders; scope `path_prefix` before running it.
2. **Plan the waves.** `reflect_cmd(command="export_dependency_graph", params={"path_prefixes": ["/Game/..."], "out_path": "<project>/Saved/Migration/audit_deps.json"})` writes the typed dependency graph and a wave order: wave 0 depends on nothing in scope, and every node's dependencies are in earlier waves (members of a cycle share one wave and are listed in `cycles`). By default only the hard kinds (`inherits`, `implements`, `struct_use`, `enum_use`, `widget_tree_child`, `listview_entry`) order the waves; pass `ordering_kinds` to make soft kinds (`casts`, `spawns`, `creates_widget`, `calls_message`, `level_placement`, `config`) order them too. Migrate wave by wave, lowest wave first, and migrate each cycle as one unit. `unresolved` counts Blueprints whose parent class could not be resolved; report them instead of ranking them.
3. **Optional audit steps** (run only when relevant and say which you skipped):
   - `reflect_cmd(command="find_name_lookups", params={"path_prefixes": ["/Game/..."], "out_path": "<project>/Saved/Migration/audit_name_lookups.json"})` finds C++ and Blueprint timer code that reaches Blueprint functions, properties or events **by string name**. Migrating or renaming those members breaks the lookup silently. It is literal-only: a computed name is not found, so an empty result is not proof of absence.
   - `reflect_cmd(command="find_duplicate_graphs", params={"path_prefixes": ["/Game/..."], "out_path": "<project>/Saved/Migration/audit_duplicates.json"})` groups identical graphs (strict `exact_groups`) and near-identical ones (loose `similar_groups`, same graph name in different Blueprints). A duplicated body should be migrated once, into a shared base class or component, not once per Blueprint.
   - `reflect_cmd(command="find_interface_implementers", params={"interface": "/Game/.../BPI_X", "path_prefixes": ["/Game/..."], "out_path": "<project>/Saved/Migration/audit_bpi_x.json"})` lists the implementers and the callers (`message`, `typed_call`, `interface_cast`, matched by resolved owner) of one Blueprint Interface or native interface, plus `referencers` (`implements`, `calls_or_messages`, `other`: every hard referencer of the BPI, classified per asset; with `out_path` the reply carries only the counts, the file the lists). Pass `implementer` to narrow to one asset and get `implementer_handles` per interface function; callers and referencers stay global because interface dispatch is a runtime value. All implementers **and** callers of one BPI are one reviewed migration wave (`replace_interface` per implementer, `retarget_calls` per caller asset; procedure in `resources/cpp-migration.md`, "Interface and user-type replacement"); report `unresolved_callers` and the `other` referencers for manual review.
   - `reflect_cmd(command="find_type_usages", params={"user_type": "/Game/.../UDS_X", "path_prefixes": ["/Game/..."], "out_path": "<project>/Saved/Migration/audit_uds_x.json"})` classifies where a user struct or enum is used (variables, pins, make/break struct, DataTable rows, DataAssets, SaveGame, nested structs). Replacing it with a native type is `data_cmd` `plan_type_replacement` → `[CoreRedirects]` in `Config/DefaultEngine.ini` + editor restart → `verify_type_replacement`; `load_failures`/`skipped_assets` are never proof of absence.
   - `reflect_cmd(command="find_broken_config_paths", params={})` lists INI references to content that no longer exists; for an asset about to move, `reflect_cmd(command="get_referencers", params={...})` also returns its config references as `type: "config"` rows.
4. **Aggregate** into `docs/migration/blueprint-to-cpp/_audit/audit-report.md`: one row per Blueprint (type, immediate and native parent, wave, `metrics.functional_nodes`, violations, timelines/dispatchers/interfaces from the analysis rows, `migration_confidence`, fast-mode eligibility from the criteria above), ranked by wave and then migration value and risk, with a short recommendation per row, the cycles, the by-name and duplicate findings, and the list of assets skipped or failed (with the error).
5. Report the path to the user and stop. Start a real migration by invoking this skill with the chosen Blueprint path.

### Migration Complexity Classification

After ANALYZE completes, classify the migration as simple or complex:

Simple migration (ALL must be true):
- `migration_confidence` = high
- `referencers` = 0
- `blueprint_children_count` = 0 (from `reflect_cmd(command="class_detail", params={...})`)
- No timelines
- No event dispatchers
- No interfaces implemented
- Parent is a C++ class (not another Blueprint)
- Single migration pass (`total_planned_passes` = 1)
- No UserConstructionScript nodes beyond visual sync (see cpp-migration.md "Visual Sync Classification")

Complex migration: anything that fails one or more simple criteria.

Record in frontmatter: `complexity: simple` or `complexity: complex`.

This classification determines the phase execution strategy in EXECUTE stage.

---

## Stage 2: PLAN

**Goal:** Generate complete C++ code and a granular task list. All hard thinking happens here — EXECUTE is mechanical.

### Step 1: Inspect Migrating Graph Nodes (Ground Truth)

Before generating any C++ code, inspect the actual Blueprint graph nodes to understand exactly what functions are called, what casts are performed, and what properties are accessed.

**Reading graphs.** Use these reads, in this order, for every graph the approved design migrates:

1. `graph_cmd(command="list_graphs", params={"asset_path": "...", "include_subgraphs": true})` — every user-visible graph with its `kind` (`ubergraph`, `function`, `macro`, `delegate` or `interface_impl`; interface implementations also carry `owning_interface`). Collapsed and macro subgraphs appear with their `subgraph_path`. Macro, delegate-signature and collapsed graphs are listed and readable; none is skipped. Delegate graphs are readable but **not mutable**, so reading them never implies an edit.
2. Node inventory: `graph_cmd(command="search_nodes", params={"asset_path": "...", "graph_name": "..."})` with **no filter**. With no filter it returns every node (compact rows) of that graph in `results`; add `limit` (1–200) to the first call, then pass `cursor` set to `_pagination.next_cursor` until `has_more` is false, so the inventory is complete. Cursors expire after 60 seconds and only a few are cached, so finish one graph before starting the next; on `CURSOR_EXPIRED` (or `INVALID_CURSOR`) restart that graph's inventory with a fresh `limit` call instead of continuing. Add `subgraph_path` to descend into a collapsed or macro subgraph. Optional filters (`node_class`, `function_name`, `display_name`) only narrow this inventory; they are never a substitute for it.
3. Full pin detail: `graph_cmd(command="get_subgraph", params={"asset_path": "...", "graph_name": "...", "node_ids": [...], "include_edges": true, "compact": false})` for the nodes that carry logic. **Pass `compact: false`**: the default compact output omits positions, `node_class`, `pin_count` and hidden pins with no connections or defaults. The Ground Truth Table depends on full fidelity — missing hidden pins means missing world-context arguments in generated C++, and missing `position`/`pin_count` breaks downstream completeness checks. A response over the 40,000-character ceiling is refused, not shortened: request fewer `node_ids` per call (batches of the logic nodes) until every node is read.
4. Logic budget: `blueprint_cmd(command="graph_metrics", ...)` (already run in Step 2) tells which entries are live and which nodes are unreachable. Do not translate unreachable nodes or ghost entries; list them as "dead logic, not migrated".

For each graph listed as "migrating" in the approved design:

1. Walk the inventory from `search_nodes`
2. For each node that is or inherits from `K2Node_CallFunction` (including `K2Node_CallParentFunction`, `K2Node_CallArrayFunction`):
   - Read it through `get_subgraph` with `compact: false` to get full pin details (including hidden class-reference and world-context pins)
   - Extract the target function name from `display_name`
   - IMPORTANT: The display name is human-readable (for example, "Launch Character"), not the C++ function name. The actual C++ function may have a `K2_` prefix (for example, `K2_SetActorLocation` not `SetActorLocation`). Cross-reference with UE documentation or `reflect.class_detail` to get the exact C++ function signature when in doubt.
   - Record: `{node_id, display_name, inferred_function_name, target_class, parameters}`. **Always use `display_name` for user-facing references** (e.g., "Launch Character", not "K2Node_CallFunction_19")
3. For each `K2Node_DynamicCast`:
   - Record the target class being cast to
4. For each `K2Node_VariableGet` or `K2Node_VariableSet`:
   - Record the variable name and whether it is a get or set
5. For each `K2Node_ComponentBoundEvent`:
   - Record the component name and event name (for example, OnComponentBeginOverlap)
   - These require `AddDynamic` delegate binding in C++ — do not confuse with direct function calls
6. For each `K2Node_CallDelegate` or `K2Node_AssignDelegate`:
   - Record the delegate name and binding pattern
7. For latent function calls (`K2Node_CallFunction` where the function is latent — look for "Latent" in display name or node class):
   - Flag as requiring special C++ treatment (FTimerHandle, async patterns, or UE5 subsystem async)

Build a "Ground Truth Table" and append to migration-plan.md after the Migration Scope section:

#### Unified Ground Truth Table Format

The Ground Truth Table uses a single format for all migrations. For standard (non-redesign) migrations, `Target Class` defaults to the single target class and `Automated` defaults to `Yes`.

**Node naming rule:** The `Display Name` column uses the human-readable name from `GetNodeTitle` (e.g., "Launch Character", "Set Actor Location"). The `Node ID` column stores the internal ID (e.g., "K2Node_CallFunction_19") for MCP tool calls only. When referencing nodes in user-facing output (chat, reports, tables), ALWAYS use `Display Name`, NEVER `Node ID`.

~~~markdown
## Ground Truth Table

| Node ID | Display Name | Type | Function/Property | Target | Parameters | Notes | Target Class | Automated |
|---------|-------------|------|-------------------|--------|------------|-------|-------------|-----------|
| K2Node_CallFunction_3 | Launch Character | CallFunction | LaunchCharacter | ACharacter | FVector, bool, bool | | AMyCharacterBase | Yes |
| K2Node_VariableGet_7 | Get Velocity | VariableGet | Velocity | Self | -- | | AMyCharacterBase | Yes |
| K2Node_DynamicCast_1 | Cast To ACharacter | Cast | ACharacter | OtherActor | -- | | AMyCharacterBase | Yes |
| K2Node_ComponentBoundEvent_0 | OnComponentBeginOverlap (CollisionComp) | ComponentBoundEvent | OnComponentBeginOverlap | CollisionComp | -- | Needs AddDynamic | UCollisionComponent | Yes |
| K2Node_CallDelegate_2 | Call OnJumpComplete | CallDelegate | OnJumpComplete | Self | -- | DECLARE_DYNAMIC_MULTICAST_DELEGATE | AMyCharacterBase | Yes |
~~~

For redesign migrations, `Target Class` is set per-row based on the responsibility map. For Tier 3, rows targeting secondary actor classes have `Automated: No`.

The executor phase acts on the `Automated` column: `Yes` = clean up automatically, `No` = leave with annotation.

Flag unmappable nodes as WARNING (use display name):
`WARNING: "ForEachLoop" (MacroInstance) has no direct C++ equivalent. Recommend: Replace with standard for-loop in C++ implementation.`

Feed this table into code generation. The generated C++ must use exactly the functions found in the graph — not assumed equivalents.

### Step 2: Generate C++ Code

Using the approved design, Ground Truth Table, and the C++ migration patterns (see `resources/cpp-migration.md` and `resources/cpp-migration-specialist.md`):

1. Generate complete C++ header file
2. Generate complete C++ source file
3. Generate Build.cs patch (if module dependencies needed)

Code generation rules (from cpp-migration.md resource):
- Read all defaults from pre-migration snapshot — never hallucinate values
- Component names must match SCS variable names exactly (for hierarchy walking)
- Always include `Super::BeginPlay()`, `Super::Tick()`, `Super::OnConstruction()` where applicable
- Construction script → `OnConstruction()` override (NOT constructor), unless only visual-sync nodes
- Timelines → `UTimelineComponent` + curve setup in BeginPlay
- Event dispatchers → `DECLARE_DYNAMIC_MULTICAST_DELEGATE`
- Follow the project's C++ coding standards (the consuming project's own `docs/unreal-coding-standards.md` or equivalent when it exists; otherwise Epic's Unreal coding standard)

#### Multi-File Code Generation (When Goal = "Redesign/restructure")

For redesign migrations, PLAN generates multiple `.h`/`.cpp` file pairs:

1. **Primary class** — inherits from BP's parent class. Constructor includes `CreateDefaultSubobject<>()` calls for Tier 1 components, plus `SetupAttachment(RootComponent)` for any `USceneComponent` subclasses. Holds cached `UPROPERTY()` pointers to each component.
2. **Component classes** (Tier 1) — one `.h`/`.cpp` pair per extracted component. Use `USceneComponent` for spatial responsibilities, `UActorComponent` for pure logic.
3. **Utility classes** (Tier 2) — one `.h`/`.cpp` pair per subsystem or function library.
4. **Secondary actor classes** (Tier 3) — one `.h`/`.cpp` pair per split-off actor. Include TODO comments for manual wiring.

**All generated classes must go in the same module** (same Build.cs). Cross-module generation is not supported.

**Forward declarations:** Component headers forward-declare the owner; owner header forward-declares components. Full includes in `.cpp` files only. UHT needs full type only for `TSubclassOf<>` and `meta=` specifiers — use raw pointers in cross-class `UPROPERTY()` declarations.

**Include ordering in `.cpp`:** matching header first, then engine headers, then project headers.

Single UBT build for all files at once. If build fails, parse compiler error output to identify which generated file contains the error, present the error with file context, and offer to fix.

**Build.cs dependency analysis:** During PLAN (not deferred), identify any new module dependencies required by extracted classes and list them explicitly in the migration plan.

Update `target_classes` in frontmatter and `files_created` for each generated file pair.

**Dynamic task numbering:** Generate one write-task per file pair. For a 3-class redesign, tasks become: "Write PrimaryClass .h/.cpp", "Write HealthComponent .h/.cpp", "Write InventoryComponent .h/.cpp", then "Build all C++."

### Step 2.5: Cross-Reference Generated Code Against Graph Nodes

After generating C++ code but before writing it to the plan document:

1. For each row in the Ground Truth Table, search the generated `.cpp` for the function/property name
   - If the function name appears in a method call context -> PASS
   - If the function name appears but with different parameters -> WARNING: `Parameter mismatch for {function}`
   - If the function name is not found anywhere in generated code -> ERROR: `Missing C++ equivalent for BP node {node_id}: {function}`
   - If you generate a function call that does NOT appear as a node in the Ground Truth Table -> IMPROVEMENT: `Node {node_id} ({original_function}) replaced with {new_function}. Moved to Optional Improvement section.`
2. **Mechanical test for faithful vs. improvement:** Every node read through `get_subgraph` must map 1:1 to a line of generated C++. If you are generating a function call that does NOT appear as a node in the Ground Truth Table, it is an improvement, not a translation. Move it to a separate "Optional Improvement" section in the generated code.
3. If any ERRORs found:
   - Do NOT proceed to the hard gate
   - Present the mismatches to the user
   - Revise the generated code to match the actual graph nodes
   - Re-run the cross-reference check
4. If any IMPROVEMENTs found:
   - Generate TWO code sections: "Generated C++ — Faithful Translation" (exact node-by-node) and "Optional: Suggested Improvement" (with the improved version and explanation)
   - Both sections go into the plan document
   - The faithful version is the default — improvements only apply on explicit user approval at the plan review gate
5. If only WARNINGs (no ERRORs, no IMPROVEMENTs):
   - Include them in the plan document as a "Code Generation Notes" subsection under Generated C++ Code
   - Proceed to the hard gate (user can review)

Append generated C++ code inline to `migration-plan.md` under a new section. Use the Edit tool to insert after the `## Ground Truth Table` section (or after `## Migration Scope` if Ground Truth Table was not created):

~~~markdown
## Generated C++ Code

### Header ({ClassName}.h)

```cpp
// Full generated header content here
```

### Source ({ClassName}.cpp)

```cpp
// Full generated source content here
```

### Build.cs Changes (if needed)

```csharp
// Module dependency additions
```
~~~

For standard migrations, do NOT create a `generated/` directory or separate `.h`/`.cpp` files. The code lives in the plan document until Tasks 5-6 copy it to the actual source paths. For redesign migrations generating 4+ files, generated code may be written to `docs/migration/blueprint-to-cpp/{BP_Name}/generated/` and referenced from `files_created`.

Note for Tasks 5-6 (PREPARE phase): When writing C++ files to disk, extract the code from the fenced code blocks in `migration-plan.md`. Identify the correct block by its heading name (`### Header ({ClassName}.h)` or `### Source ({ClassName}.cpp)`), not by searching for arbitrary `cpp` blocks.

#### Context Management for Redesign

For redesign migrations generating 4+ files, generated C++ code may be written to `docs/migration/blueprint-to-cpp/{BP_Name}/generated/` instead of inline in migration-plan.md. Reference file paths in migration-plan.md via `files_created` frontmatter. The executor phase reads files from disk.

**Guide scoping for redesign:** When running the executor phase for cleanup tasks, use only:
- Frontmatter (full)
- Responsibility Map section
- Ground Truth Table (only rows relevant to current task range)
- Primary class code (for cleanup decisions)

Do NOT load all generated source files into the executor phase. The executor needs the responsibility map and ground truth to know what to clean, not the full source of every component class.

**Cross-reference check scaling:** For multi-class redesign, cross-reference the ground truth table per-class: for each target class, validate only the rows assigned to that class against that class's `.cpp` file. Do not search all `.cpp` files for every row.

### Step 3: Generate Task List

Generate a numbered task list following this template. Adapt task count based on the Blueprint's complexity (more components = more sub-tasks in Task 14, etc.):

```
── PREPARE ──────────────────────────────────────────────
Task 1: Verify MCP connection
Task 2: Verify Blueprint staleness (current `asset_fingerprint` `package_saved_hash` equals `blueprint_hash`)
Task 3: Verify/update Build.cs dependencies
Task 4: Create backup snapshot (BP_Name_Backup), save it, verify it on disk, export the placed-instance baseline when level placements exist, and record the source-control checkpoint
Task 5: Write C++ header
Task 6: Write C++ source
Task 7: Build project (outside editor)
Task 8: Restart editor (automated via cortex-editor), verify class registered

── EXECUTE (in place, on BP_Name) ────────────────────────
Task 9: Validate component name collisions
Task 10: Reparent to C++ class
Task 11: Disconnect migrated event nodes (by GUID), then delete the orphaned nodes they leave (cleanup step 3b)
Task 12: Remove migrated functions (dependency order — one sub-task per function)
Task 13: Remove migrated variables (reverse-dependency order — one sub-task per variable)
Task 14: Remove migrated SCS components (one sub-task per component)

── MID-EXECUTION VERIFICATION ───────────────────────────
Task 15: Compile and smoke test the reparented Blueprint

── VERIFY ───────────────────────────────────────────────
Task 16: Structural verification
Task 17: Dependency impact check

── FINALIZE ─────────────────────────────────────────────
Task 18: Final orphan sweep and clean compile
Task 19: Save Blueprint to disk
Task 20: Recompile dependent Blueprints

── COMPLETE ─────────────────────────────────────────────
Task 21: Write final report
```

Each task must include:
- **Action** — exact MCP tools or file operations
- **Verify** — how to confirm success
- **Rollback** — what to undo on failure (file manifest for PREPARE; for EXECUTE the In-Place Migration Model rollback — restore each written package from its recorded baseline, `reload_asset` every resident package, then verify hashes and readback; nothing to undo for FINALIZE beyond the same rollback)

### Step 4: Update Plan Document

Append to the existing `migration-plan.md` (created in ANALYZE stage). Use the Edit tool to insert after the `## Generated C++ Code` section:

1. Update YAML frontmatter — set `total_tasks`, `status: planned`, `phase: plan`, populate `tasks` array, update `last_updated`
2. Append the task list section:

```markdown
## Task List

Each task includes Action, Verify, and Rollback:

### Task 1 -- Verify MCP connection
- **Action:** Call `get_status` via `cortex-editor`
- **Verify:** Response includes expected domains
- **Rollback:** N/A

### Task 2 -- ...
(etc.)
```

### Step 5: Hard Gate — User Approves Plan

Present the plan summary:
- Total task count
- Phase breakdown
- C++ code preview (show key sections of generated header/source)
- Any HIGH risk items

**If IMPROVEMENTs were flagged in Step 2.5:** Before the main approval gate, present the faithful vs. improvement choice as a **required binary decision** by asking the user:

```
The cross-reference found suggested improvements to the faithful translation.

## Generated C++ — Faithful Translation
[code preview: exact translation of Blueprint logic]

## Optional: Suggested Improvement
[description of why the improvement is better]
[code preview: improved version]
```

Options:
- [Keep faithful translation] — use exact BP logic translation (default)
- [Apply improvement instead] — use the improved version

This choice is required — do not proceed without an explicit selection. If the user selects "Keep faithful translation", discard the improvement section from the plan document before proceeding.

**Then present the main approval gate** by asking the user:
- [Approve and execute] — proceed to EXECUTE stage
- [Review code] — show full generated C++ code for review
- [Adjust] — user requests changes to the plan
- [Cancel] — abort

On approval: update frontmatter `status: approved`.

---

## Stage 3: EXECUTE

**Goal:** Mechanically execute the approved plan with visual progress tracking.

### TaskCreate: Per-Phase

Do NOT create all tasks upfront. Create per-phase:

1. **Start:** Create PREPARE phase TaskCreate entries (Tasks 1-8) + one summary entry: "Upcoming: EXECUTE ({N} tasks) → VERIFY (2 tasks) → FINALIZE (3 tasks) → COMPLETE (1 task)"
2. **After PREPARE:** Create EXECUTE phase TaskCreate entries (Tasks 9-15)
3. **After EXECUTE:** Create VERIFY phase TaskCreate entries (Tasks 16-17)
4. **After VERIFY:** Create FINALIZE + COMPLETE TaskCreate entries (Tasks 18-21)

Mark each task `in_progress` when starting, `completed` when done.

### PREPARE Phase (Tasks 1-8) — Orchestrator Handles Directly

**PREPARE tasks run directly in this conversation** — call MCP tools and file operations yourself. Tasks 1-8 are simple operations: status checks, file reads, build commands. They require no dedicated phase.

**CRITICAL: Frontmatter update after EVERY task, BEFORE proceeding to the next task.**

After completing each PREPARE task, immediately edit `migration-plan.md` frontmatter. Do not batch frontmatter updates — update after each individual task. Frontmatter is the durable store; TaskCreate is ephemeral session state. Update frontmatter BEFORE marking the TaskCreate entry as completed.

```yaml
# Update these fields after each task:
current_task: <N>           # The task just completed
last_updated: "<ISO-8601>"  # Current timestamp
tasks:
  - { id: <N>, status: completed }  # Mark the specific task
# Also update these when applicable:
files_created: [...]        # Append paths of new files (Tasks 5, 6)
files_modified: [...]       # Append paths of modified files (Task 3)
editor_restarts: <count>    # Increment after Task 8 restart
```

This is mandatory, not optional. The migration-plan.md is the single source of truth. If the session is interrupted during PREPARE and resumed later, `--resume` relies on these fields to know where to continue.

**Task sequence:**

| Task | Action | Frontmatter Update |
|------|--------|--------------------|
| 1 | Verify MCP connection via `cortex-editor` | `current_task: 1`, task 1 completed |
| 2 | Staleness check: compare the original's current `package_saved_hash` (`core_cmd` `asset_fingerprint`) with `blueprint_hash` | `current_task: 2`, task 2 completed |
| 3 | Check Build.cs for required modules | `current_task: 3`, task 3 completed, `files_modified` += Build.cs path (if changed) |
| 4 | Backup task, following "Backup task preconditions" in the In-Place Migration Model in order: (1) `core_cmd(command="asset_fingerprint", ...)` on `BP_Name` must show `is_dirty: false` (else stop and ask the user to save or discard) and its `package_saved_hash` is recorded as `blueprint_hash`; (2) record `vcs` and `git_commit_before`, copy the pristine `.uasset` to `Saved/Migration/{BP_Name}/BP_Name.uasset.orig` (`original_copy`, the pristine baseline) and record `restore_source` (`git` only when `git status --porcelain -- <uasset>` is empty, otherwise `copy`); (3) pick a free backup name if `BP_Name_Backup` exists; (4) `blueprint_cmd(command="duplicate", ...)`, then `blueprint_cmd(command="save", params={"asset_path": "<backup_path>"})`, then `core_cmd(command="asset_fingerprint", params={"paths": ["<backup_path>"]})`, with `backup_verified: true` only for a non-empty `package_saved_hash` and `is_dirty: false`; (5) if `reflect_cmd(command="get_referencers", params={...})` shows level placements, `level_cmd(command="export_class_instances", params={"class": "<BP asset path>", "maps": [...], "out_path": "<Saved>/Migration/{BP_Name}_placed_instances_baseline.json"})` (saved, non-World-Partition maps only; otherwise record "not comparable") | `current_task: 4`, task 4 completed, `backup_path`, `backup_verified`, `blueprint_hash`, `vcs`, `git_commit_before`, `original_copy`, `restore_source` and `placed_instances_baseline` set (or null) |
| 5 | Write C++ header to target path | `current_task: 5`, task 5 completed, `files_created` += header path |
| 6 | Write C++ source to target path | `current_task: 6`, task 6 completed, `files_created` += source path |
| 7 | Run UBT build, verify 0 errors/warnings | `current_task: 7`, task 7 completed |
| 8 | Load the cortex-editor skill with args "save=no build=no" — verify target C++ class is registered in editor | `current_task: 8`, task 8 completed, **`phase: execute`**, `editor_restarts` += 1 |

**Task 8 is the PREPARE-to-EXECUTE transition.** Update `phase: execute` in addition to `current_task: 8` (see Phase Writes for every other `phase` write). Before the restart, which runs with `save=no`, ask the user to save or discard unsaved work in other assets.

**Example frontmatter edit after Task 5:**

```yaml
current_task: 5
last_updated: "2026-02-27T14:30:00.000Z"
files_created:
  - "Source/CortexSandbox/Public/JumpPad/AJumpPad.h"
tasks:
  - { id: 1, status: completed }
  - { id: 2, status: completed }
  - { id: 3, status: completed }
  - { id: 4, status: completed }
  - { id: 5, status: completed }
  - { id: 6, status: pending }
  # ... rest unchanged
```

**On failure:** Set `status: failed`, `failed_task: <N>` BEFORE presenting recovery options. This ensures the failure point is persisted even if the session crashes.

### Phase Execution Strategy

Simple migrations -- 2 phases:

| Phase | Handler | Guide |
|-------|---------|-------|
| PREPARE (Tasks 1-8) | Inline | — |
| EXECUTE (Tasks 9-15) | Inline phase | `resources/bp-migration-executor.md` |
| VERIFY (Tasks 16-17) | Inline | compile check + component delta + orphan check |
| FINALIZE + COMPLETE (Tasks 18-21) | Inline phase | `resources/bp-migration-finalizer.md` |

Complex migrations -- 3 phases:

| Phase | Handler | Guide |
|-------|---------|-------|
| PREPARE (Tasks 1-8) | Inline | — |
| EXECUTE (Tasks 9-15) | Inline phase | `resources/bp-migration-executor.md` |
| VERIFY (Tasks 16-17) | Inline phase | `resources/bp-migration-verifier.md` |
| FINALIZE + COMPLETE (Tasks 18-21) | Inline phase | `resources/bp-migration-finalizer.md` |

### Inline Verification (Simple Migrations Only)

When `complexity: simple`, handle VERIFY directly instead of running a separate verifier phase:

Task 16 -- Simplified Structural Verification:
1. Call `blueprint_cmd(command="compile", params={"asset_path": "/Game/.../BP_Name"})` -> must compile clean
2. Call `blueprint_cmd(command="analyze_for_migration", params={"asset_path": "/Game/.../BP_Name", "sections": ["variables", "functions", "scs_components", "graphs"]})` on `BP_Name`:
   - Verify parent class is the target C++ class
   - Check that migrated variables are gone
   - Check that migrated functions are gone
   - Component count delta: post-migration SCS component count should equal `pre_migration_scs_count - migrated_component_count`. The migrated components now live in the C++ class (via `CreateDefaultSubobject`), so they should have been removed from the Blueprint's SCS.
3. Check for orphaned nodes: if any migrated graphs had events disconnected, verify node count decreased (orphans were deleted by executor step 3b)

Task 17 -- Simplified Dependency Check:
- Skip entirely if `referencers = 0` (already known from ANALYZE)
- If referencers > 0 (should not happen for simple migrations): fall back to the full verifier phase (see `resources/bp-migration-verifier.md`)

Verification gate:

```text
Verification (inline -- simple migration):
  Compile: clean
  Parent: {ClassName} [PASS]
  Components: {post_count}/{expected_count} [PASS]
  Migrated vars removed: [PASS]
  Migrated funcs removed: [PASS]
  Orphaned nodes: 0

Note: CDO property comparison was skipped (simple migration).
Verify runtime behavior after finalize.

[Finalize] -- proceed to save and recompile dependents
[Fix]  -- address issues first
[Stop] -- save progress
```

Fallback: If any inline check fails unexpectedly, run the full verifier phase instead of trying to diagnose inline. Report: "Inline verification found issues -- running full verifier for detailed analysis."

### EXECUTE Phase (Tasks 9-15) — Execute Executor Phase

**Pre-phase:** Run Pre-Phase Verification (see above).

**Persistence during EXECUTE:** every mutating call runs on the original `BP_Name` and must stage, not save. Pass `"save": false` to `cleanup_migration`, `set_class_defaults`, `remove_graph` and `apply_patch`. `rename_scs_component` and `remove_scs_component` always write the package. Set `asset_persisted: true` in the frontmatter BEFORE any call that can write the package, in the same edit that records the task. See In-Place Migration Model.

Follow `resources/bp-migration-executor.md`, using:
- Relevant sections of migration-plan.md (see Guide Scoping in Implementation Notes)
- Task range: 9-15

The executor phase appends execution results to `migration-plan.md`.

**Approved bounded graph operations:** entries the plan approves as a *bounded* graph change —
`replace_entry` on a stale inherited implementation, `copy_subgraph` / `move_subgraph` of one node
set, `prune_island` of one entry's uniquely owned island — run through the guarded workflow in
`resources/typed-blueprint-authoring.md`, not through the blunt disconnect/delete-orphans cleanup
order. Preview, apply with the preview token, report the phase statuses, and keep `save=false`
unless the plan carries explicit persistence authority. If the running editor does not expose the
operation, the operation is **blocked**: record the editor identity, leave the asset untouched, and
return the blocker. Never substitute raw disconnect/orphan deletion, a batch, or `run_python`.

The bounded complete-or-refuse MCP prune route is implemented; oversized apply is refused before
mutation. Preview delivery and prospective apply size are checked before the mutating call; follow
the exact partition → approved-set preview → apply-with-second-token workflow in
`resources/typed-blueprint-authoring.md`. `max_scanned_nodes` bounds native traversal, not response
capacity, and `graph.apply_patch` is not paginated for mutation approval.

Only lossless large-island inventory retrieval remains unsupported and is future scope; the bounded
response guard is tracked at
[CortexSandbox #102](https://github.com/etelyatn/CortexSandbox/issues/102). After an ambiguous
transport or post-apply result, **Stop and reconcile** by readback before any retry; never approve a
partial inventory or blindly resend the mutation.

**Tier 3 pause (When `goal: redesign` and `redesign_tier: 3`):** After the executor phase completes, present the `## Manual Migration Steps` checklist from migration-plan.md to the user. Pause and wait for user confirmation that manual steps are done before proceeding to VERIFY. Ask the user:
```
The automated portion of the Tier 3 migration is complete.
These manual steps remain before verification:
{list from Manual Migration Steps}

[Done — proceed to verify]
[Need help with a step]
[Pause — resume later]
```

### Crash Recovery (Orchestrator)

When a phase is interrupted by an editor crash:

1. Load the cortex-editor skill to diagnose the state
2. If editor is dead (status shows "Editor not running" or stale port):
   a. Load the cortex-editor skill with args "save=no build=no" (editor crashed, nothing to save)
      - The skill handles stale port file cleanup, process verification, and MCP reconnection
   b. Verify `reflect` and `blueprint` domains are registered in the restart response
   c. Verify class registration via `reflect.class_detail` (if post-build)
   d. Increment `editor_restarts` in frontmatter. If >= 3, hard stop (see Pipeline-Wide Restart Limit)
3. **Re-verify asset state before resuming** (critical for mid-EXECUTE/FINALIZE crashes). A crash drops every unsaved edit, so read the live asset back instead of trusting `current_task`:
   - If crash during EXECUTE or VERIFY: `blueprint_cmd(command="analyze_for_migration", params={"asset_path": "/Game/.../BP_Name", "sections": ["variables", "functions", "scs_components", "graphs"]})` — with `asset_persisted: false` the asset is the pristine original and the whole EXECUTE phase re-runs; with `asset_persisted: true` it holds the partial migration and the readback says which cleanup tasks remain. Also confirm the backup is still saved (`core_cmd` `asset_fingerprint` on `backup_path`: non-empty `package_saved_hash`). VERIFY only reads, but its input is the staged EXECUTE state, and a crash (for example a `compare_blueprints` crash) discards every unsaved EXECUTE edit, so retained task completion no longer describes the live asset. After a VERIFY crash reconcile the completion state from this readback: route to the first EXECUTE task whose postcondition is unsatisfied, re-run EXECUTE from there, and retry VERIFY from `failed_task` only when every EXECUTE postcondition holds.
   - If crash during FINALIZE: read the asset back the same way. If the save step did not complete, the package on disk is the previous persisted state; redo the final orphan sweep and clean compile (idempotent) and then the save step. Re-running the recompile-dependents step is always safe. (Full mode: Tasks 18, 19, 20; fast mode: all inside Fast-14, so re-run Fast-14.)
   - The frontmatter `failed_task` indicates where to resume, but the orchestrator must confirm preconditions of that task still hold
4. Resume from `failed_task` by re-running the phase with the updated task range
5. Update frontmatter: refresh `last_updated`, keep `status: executing`
6. If restart fails after 2 attempts, ask the user:
   ```
   Editor crashed and could not be restarted. Options:
   [1] Retry restart
   [2] Manual — I'll restart the editor myself, tell me when ready
   [3] Stop — save progress, resume later with --resume
   ```
   If user picks [2] Manual: wait for user confirmation, then run `cortex-editor` to verify before proceeding.

### VERIFY Phase (Tasks 16-17)

**Pre-phase:** Run Pre-Phase Verification (see above).

If `complexity: simple`:
Run Inline Verification (see above). No separate phase.

If `complexity: complex`:
Follow `resources/bp-migration-verifier.md`, using:
- Relevant sections of migration-plan.md (see Guide Scoping in Implementation Notes)
- Task range: 16-17

The verifier phase appends results to `migration-plan.md`.

### Hard Gate — User Reviews Verification

Present verification summary. Ask for approval:
- [Finalize] — proceed to save, recompile dependents and report
- [Fix] — address issues first (loop back to executor)
- [Pause] — save state, resume later
- [Abort] — roll back in place (see In-Place Migration Model Rollback: restore each written package from its recorded baseline, reload every resident package, verify hash and readback), delete the files in `files_created`, delete `BP_Name_Backup`, update frontmatter `status: failed`. The original asset path never changed, so no referencer needs repair.

### FINALIZE + COMPLETE Phase (Tasks 18-21) — Execute Finalizer Phase

**Pre-phase:** Run Pre-Phase Verification (see above).

Follow `resources/bp-migration-finalizer.md`, using:
- Relevant sections of migration-plan.md (see Guide Scoping in Implementation Notes)
- Task range: 18-21

The finalizer phase returns:
- Finalize status (success or failure with details)
- `rollback.json` written to disk and Final Report appended to `migration-plan.md`

### Failure Handling

On any task failure during any phase:

1. Update frontmatter: `status: failed`, `failed_task: {N}`
2. Present to user:
   ```
   Task {N} failed: {task title}
   Error: {error message}

   [fix]  — Investigate and fix the issue, then retry
   [skip] — Skip this task and continue (only if independent)
   [stop] — Save progress, resume later with --resume
   ```
3. On **[fix]**: analyze error, propose fix, apply to file AND update plan document, retry task
4. On **[skip]**: mark task as skipped in frontmatter, continue
5. On **[stop]**: save frontmatter, exit

To undo a migration after a failure, use the Rollback procedure in the In-Place Migration Model; never rename the backup over the original.

---

## Stage 4: COMPLETE (Post-Finalize)

After the finalizer succeeds:

### Step 1: Present Migration Results

Display a summary (not a menu -- just information):

```text
Migration Complete: {BP_Name} -> {ClassName}

  C++ class: {ClassName} ({header_path})
  Blueprint: /Game/.../{BP_Name} (reparented to {ClassName})
  Plan: docs/migration/blueprint-to-cpp/{BP_Name}/migration-plan.md
```

### Step 2: Handle Backup

Read `backup_verified` from the finalizer response (or from `rollback.json`).

If `backup_verified: false`:
- Report: `No backup snapshot exists -- the original Blueprint can only be recovered from source control.`
- Skip the backup menu entirely.

If `backup_verified: true`:
- Ask the user:

```text
What would you like to do with the backup?
[1] Keep -- the backup (backup_path) stays in place as a read-only snapshot
[2] Archive -- move to /Game/Migration/Backups/<leaf of backup_path>
[3] Delete -- remove the backup (migration confirmed clean)
```

- On [1] Keep: no action needed
- On [2] Archive: call `blueprint_cmd(command="rename", params={"source_path": "<backup_path>", "dest_path": "/Game/Migration/Backups/<leaf of backup_path>"})`. This is safe because the backup has no referencers (see "Why there is no rename swap"). It leaves one harmless redirector at the old backup path; do NOT run `fixup_redirectors`. If the user wants it removed, list candidates first with `core_cmd(command="list_redirectors", params={"path": "<old backup folder>", "recursive": false})`, show the list, and only on explicit confirmation fix up that single redirector path, never a project folder.
- On [3] Delete: call `blueprint_cmd(command="delete", params={"asset_path": "<backup_path>"})`. If delete fails because the asset is not found, report a warning but do not treat it as an error. If it fails because something references the backup, report the referencer — nothing in this flow should.

### Step 3: Update Plan Document

The finalizer already appended the Final Report section. Update frontmatter: `status: completed`, `phase: complete`.

### Step 4: Show Deferred Groups (Multi-Pass Only)

For partial migrations (`total_planned_passes > 1`), show:
- Which groups were migrated this pass
- Which groups are deferred to future passes
- Note: next pass requires editor restart (class layout changes)

### Step 5: Note for User (Simple Migrations)

If `complexity: simple`, add:

```text
Note: CDO (Class Default Object) property comparison was skipped for
this simple migration. Verify runtime behavior matches expectations
(component properties, default values, collision settings).
```

---

## Supported Blueprint Types

- **Actor Blueprints** — migrated to C++ base class (AActor or existing C++ parent subclass)
- **Widget Blueprints** — migrated to C++ UUserWidget subclass with BindWidget
- **Component Blueprints** — migrated to C++ UActorComponent/USceneComponent subclass
- **FunctionLibrary Blueprints** — migrated to C++ UBlueprintFunctionLibrary with static functions
- **Interface Blueprints** — migrated to C++ UInterface + IInterface pair
- **Animation Blueprints** — members and functions migrated to a native `UAnimInstance` base (`adopt_native_member`, `rebind_function`, `remove_graph`); `AnimNotify_*` handlers are mapped and reported for readiness only (guarded removal of ordinary notify entries is unavailable today); logic is ported by hand using the `get_animbp_info` reports
- **StateTree task/condition Blueprints** — replaced in the StateTree asset by native nodes with `replace_node` (bindings preserved)

## References

- Phase guides: `resources/bp-migration-executor.md`, `resources/bp-migration-verifier.md`, `resources/bp-migration-finalizer.md`, `resources/cpp-migration-specialist.md`
- Patterns: `resources/cpp-migration.md`; StateTree and AnimBP sequence: `resources/cpp-migration.md` ("StateTree Task and AnimBP Binding Migration"), `resources/statetree-development.md`
- Guarded graph operations (`replace_entry`, `copy_subgraph`, `move_subgraph`, `prune_island`): `resources/typed-blueprint-authoring.md`
- C++ standards: the consuming project's own coding-standards document when it has one (for example `docs/unreal-coding-standards.md` in that project); otherwise Epic's Unreal coding standard
