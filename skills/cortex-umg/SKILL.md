---
name: cortex-umg
description: Use when creating or reviewing UMG widgets, screens, or UI components
---

# UMG

Creates, modifies, and reviews UMG widget screens following the `resources/ui-development.md` guide.

## Mode Detection

| Request | Mode |
|---------|------|
| "Create a new screen", "Build WBP_X", "Add a dialog", spec or mockup provided | Create/Modify |
| "Review", "Audit", "Check", "Analyse", hierarchy/layout/naming questions | Review/Analyze |
| Ambiguous | Default to **Review** |

---

## Create / Modify Mode

### 1. Execute the Workflow

Read the `resources/ui-development.md` guide, then execute its workflow directly in this conversation.

Pass the full specification including:
- Screen type and name
- Complete widget hierarchy (panels, text blocks, buttons, images)
- Inline styling (text, fonts, colors, anchors, padding, brushes)
- Animations (fade in/out, transitions)

### 2. Workflow

Follow this workflow:
1. Read `.cortex/domains/umg.md` for widget conventions and styling shorthand
2. Plan the widget hierarchy top-down
3. **Use `widget_compose` composite tool** — single call builds the entire screen. For a large or
   uncertain spec, call it with `dry_run: true` first: the static plan returns `planned`
   (create/widgets/animations) and `validation` without touching the editor. It does not verify
   class or asset existence and returns no `verification` block.
4. Review warnings from compilation
5. Report final result with widget tree and stats

**IMPORTANT:**
- For NEW widget screens: MUST use `widget_compose`. Individual tools (`add_widget`, `set_text`, `set_color`, `set_font`, `set_brush`, `set_padding`, `set_anchor`, `set_alignment`, `set_size`, `set_visibility`, `create_animation`) are PROHIBITED. A successful compose is one undo entry named `Cortex: Compose Widget "<name>"`; `core_cmd(undo, {steps:1})` reverts the tree without the UI, while the created asset survives.
- For EXISTING widgets with 2+ **hierarchy/style** changes: MUST use `core_cmd(batch_query)` with `stop_on_error: true` and `$ref` wiring. Never make N sequential individual tool calls — use the batch pipeline (see `resources/batch-pipeline-guide.md`).
- For **Widget Blueprint graph** work — event graphs, functions, typed adapters, bounded graph migration — the stop-on-error batch is NOT the route. Use the guarded `graph.apply_patch` workflow in `resources/typed-blueprint-authoring.md`: live context, `graph.describe_node` for canonical selectors and pins, preview, apply with the preview token, canonical readback, persistence only under explicit authority. A batch cannot undo the patch's compile or save boundary, so never nest the patch inside one, and never fall back to raw add/connect calls or `run_python` if the command is unavailable.
- For **UMG animation content** — binding a Designer widget and authoring opacity/color tracks — use the guarded `umg_cmd` sequence, never a hierarchy/style batch and never a `widget_compose` animation entry. `create_animation` creates an **empty** animation only.
  1. `umg_cmd(command="list_animation_bindings", params={...})` → retain the version-2 content-guard `fingerprint`. Omit `animation_name` for a compact all-animations index when you need to see what any edit could break.
  2. `umg_cmd(command="ensure_animation_binding", params={"asset_path":..., "animation_name":..., "widget_name":..., "expected_fingerprint":...})` → preview (`dry_run` defaults true), then apply to get `matched_selector`.
  3. `umg_cmd(command="set_animation_property_track", params={"asset_path":..., "animation_name":..., "selector": <matched_selector>, "property_path": "RenderOpacity", "track": {...}, "expected_fingerprint":...})` → preview then apply. `track: null` clears exactly one property track and keeps the binding.
  4. Compile and save explicitly (`blueprint_cmd(command="compile")` then `blueprint_cmd(command="save")`) — authoring never compiles or saves implicitly.
- Animation authoring is limited to ordinary named Designer widgets (`is_root_widget: false`, empty `slot_widget_name`) with `float`/`FLinearColor`/`FSlateColor` tracks, `linear`/`constant` keys, at most 8 sections and 64 logical keys per track. Both color properties use `type: "color"` with linear RGBA keys. Each section optionally accepts `completion_mode: "RestoreState"` (default) or `"KeepState"` to retain its final evaluated value. `is_root_widget=true` user-widget bindings, slot/dynamic bindings, object/bool/custom tracks, double and cubic interpolation are out of scope. See `resources/umg-patterns.md` for the concrete workflow.
- After `widget_compose` or any hierarchy/style batch, take a **fresh** `list_animation_bindings` fingerprint before the first guarded animation write, and never nest animation writes inside `core_cmd(batch_query)`.
- For animation binding removal: inspect with `umg_cmd(list_animation_bindings)` to acquire a valid fingerprint, then call `umg_cmd(remove_animation_binding)` before deleting target widgets. Animation-binding repair remains its own operation and is never folded into a graph patch.
- Individual tools are only acceptable for a single isolated change on an existing widget. For swapping a child in place use `umg_cmd(replace_widget, widget_name=..., widget_class=...)`: it keeps the existing panel slot (index, padding, alignment, size, anchors, z-order) and the old name, so never use add+remove for a replacement. Rename afterwards with `rename_widget` (it rewrites graph/property/animation references). `add_widget` accepts the same `slot` layout map, and `remove_widget` returns `slot_properties` for restore.
- Designer-widget repair is a separate, isolated operation: inspect the current tree/fingerprint, then call `umg_cmd(command="set_widget_variable", ...)` and pass `expected_fingerprint`. Afterwards refresh the authoring context and take a **fresh** fingerprint — a graph patch that reads or writes that widget must never reuse the pre-repair fingerprint, and the repair is never part of the patch transaction. New screens still use `widget_compose`.
- **Widget migration (reparent to a native base, rename, preserve values/text):** read-only checks first — `umg_cmd(check_native_bindings)` (statuses `matched`/`type_mismatch`/`missing`/`optional_missing`/`not_transient`; `has_errors`, which also covers a member graphs read that is not Blueprint visible — `referenced_by_graphs`/`blueprint_visible`), `umg_cmd(get_embedded_widget_values)` and `blueprint_cmd(export_text_inventory)` (40000-char inline limit; pass `out_path` for larger). Rename with `umg_cmd(rename_widget, scope="dependents")` is dry-run-first: review the plan (`assets`, `conflicts`), then apply with the owner `expected_fingerprint` plus `expected_dependent_fingerprints` keyed by asset path (exactly the plan's modified dependents); conflicts (a child already declaring `new_name`, including a function graph or timeline) refuse the plan, and a failed apply is really undone and verified (`rollback_status`, `blocked[]`). It never compiles or saves — do that explicitly, then re-check. `get_commonui_info` reports `commonui_available: false` when CommonUI is not loaded. `get_tree` nodes now include `is_variable`/`slot` and are larger: use `depth`/`max_nodes`/`names_only` on big screens. See `resources/umg-patterns.md`.
- **Stale embedded widget templates:** after changing a class default (`blueprint_cmd set_class_defaults`) or reparenting a Widget Blueprint that other Widget Blueprints embed, read `umg_cmd(get_embedded_widget_diff, asset_path=<outer>)` — templates whose value still equals the old default are reported by those commands as `embedded_instances`, and `resync_embedded: true` copies the new default into exactly those properties (intentional overrides are never touched). A stale/null report adds `embedded_stale_owners` and an `embedded_instruction`: do not compile or save those owners until they are resynced or a fresh Editor process. `umg_cmd(get_tree)` and the embedded readers list a null panel child with `null: true` (embedded readers add `null_count`). A `reparent` apply also lists `dropped_overrides` (instance overrides whose property no longer exists). `rename_widget` replaces a custom Designer display label (`display_label_before`/`display_label_after`/`display_label_changed`).
- **Data-driven screens (MVVM):** when a screen should follow viewmodel data instead of Blueprint event pushes, use `mvvm_cmd` (see `resources/mcp-tool-reference.md`, MVVM): `create_viewmodel` + `add_property`, `attach` with `creation_type="create_instance"`, then `bind_property` (a type mismatch is refused with candidate conversions), `bind_event`, `add_list_extension`. Mutators compile and report the result; run `list_bindings` after structural edits and `repair` after deleting a bound widget (it reports orphaned bindings instead of deleting them).
- **Runtime parity after a migration:** in PIE, `umg_cmd(snapshot_live_widgets, widget_class=..., label=...)` before the change and `umg_cmd(diff_live_widgets, label=...)` after it, with the same inputs (drive gameplay events with `qa_cmd(broadcast_delegate)`). Parity holds only for `identical: true` with `complete: true`. See `resources/ui-development.md`. For sequences (timed texts, colors, visibility, switcher index) record instead of snapshotting once: `umg_cmd(record_live_widgets, widget_class=..., duration=..., paths=[...], until=...)` returns timestamped transitions to diff between revisions, and `qa_cmd(start_sound_recording)` / `qa_cmd(stop_sound_recording)` records the sound starts.
- **Live screen checks (PIE):** for "constructed/visible/geometry/focused/enabled/text" questions use `umg_cmd(get_live_tree)` (bounded with `depth`/`max_nodes`; `include_hidden` for hidden-state debugging; `out_path` for a complete tree when the response budget would refuse it) or `umg_cmd(find_live, name=/class=/text=/visible_only=)`; both return stable `ref` handles and direct children only. To click/type/scroll/focus, use `umg_cmd(act, action=..., ref=...)`: it checks hidden/disabled ancestors and then hit-tests, returning `refused: true` with `refused_reason` and a blocking `refused_by` instead of clicking something else; replies name the actionable widgets in `target`/`handler`/`refused_by` and omit the diagnostic `hit_path` unless `include_hit_path: true` (then the complete Slate path, window root to leaf); pointer actions answer deferred after a next-tick release and a second overlapping act is `INVALID_OPERATION` (`release_held` is the escape); `dry_run` runs the same validation; `type` accepts only EditableText/EditableTextBox; stale refs return `WIDGET_REF_STALE` (re-query, never reuse). Popups in separate Slate windows are not covered. See `resources/ui-development.md`.

### 3. Verify Results

The workflow produces:
- Created widget path
- Widget count, styling count, animation count
- Compilation status
- Any warnings from post-batch steps

---

## Review / Analyze Mode

### 1. Execute the Workflow

Read the `resources/ui-development.md` guide, then execute its workflow directly in this conversation.

Pass the review scope and focus:
- Specific widgets to review (if targeted)
- "Review all widgets in /Game/UI/" (if full project review)
- Specific concerns (naming, layout, anchors, animations, nesting)

Example prompts:
- "Review WBP_YourMainMenu for layout and naming issues"
- "Check all HUD widgets for proper anchor usage"
- "Review widget hierarchy depth in WBP_YourInventoryScreen"
- "Verify all UI screens follow project conventions"

### 2. Workflow

Follow this workflow:
1. Read `.cortex/domains/umg.md` for project widget conventions and screen inventory
2. Discover relevant Widget Blueprints
3. Inspect widget trees (hierarchy, nesting depth, panel usage)
4. Check properties (anchors, padding, fonts, visibility)
5. Verify naming conventions (descriptive names, no defaults)
6. Review animations (screen transitions, feedback, and authored property tracks via `list_animation_bindings` with `include_track_content: true`)
7. Cross-reference against project style guide

### 3. Verify Results

Report findings grouped by widget and severity:
- **Errors:** Broken bindings, missing required widgets, invalid properties
- **Warnings:** Naming violations, deep nesting (>5 levels), missing anchors, inconsistent padding
- **Info:** Animation suggestions, layout optimizations, accessibility improvements

Each finding includes:
- Widget Blueprint path
- Widget element name
- Issue description
- Recommendation for fix
- Context from project conventions

---

## Handling Results

Report results to the user with a completion status:
- **completed** — present results to the user. For Create mode, optionally verify key assets exist with a single `search_assets` call.
- **blocked** / **partial** — surface what was done, what remains, and what blocked it. For Create mode, warn the user that assets may be incomplete.

If the work is interrupted mid-execution, treat it as **partial** — summarize what was produced and note the review or creation may be incomplete.
