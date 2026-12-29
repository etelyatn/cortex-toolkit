# MCP Tool Reference

Flat catalog of all UnrealCortex MCP tools organized by domain.

## Tool Architecture

Tools fall into three categories:
- **Routers (23):** `core_cmd`, `object_cmd`, `data_cmd`, `blueprint_cmd`, `graph_cmd`, `level_cmd`, `material_cmd`, `umg_cmd`, `qa_cmd`, `reflect_cmd`, `editor_cmd`, `statetree_cmd`, `anim_cmd`, `replay_cmd`, `sequencer_cmd`, `niagara_cmd`, `metasound_cmd`, `mvvm_cmd`, `customizable_object_cmd`, `automation_cmd`, `nav_cmd`, `ai_cmd`, `gen_cmd` — dispatch named commands to existing assets. `gen_cmd`, `anim_cmd` and `replay_cmd` are optional: they exist only when live capabilities prove the editor exposes those domains.
- **Composites (7):** `blueprint_compose`, `material_compose`, `material_instance_compose`, `widget_compose`, `level_compose`, `scenario_compose`, `statetree_compose` — declarative creation workflows; `blueprint_compose(mode="update")` is a facade over one guarded `graph.apply_patch` envelope
- **Standalone (4):** `editor_start`, `editor_restart`, `schema_generate`, `qa_test_step`

Rule: New asset creation → composite. Isolated edits to existing assets → router. Existing-asset graph edits → the guarded `graph.apply_patch` workflow (`resources/typed-blueprint-authoring.md`): context → describe → preview → apply → readback, persistence only on explicit authority. Whole function/macro/extra-event-graph or custom-event removal → `blueprint_cmd(command="remove_graph")` preview → apply instead, never a patch or compose workflow. The removed legacy update batch is never a fallback.

## Naming Convention

Most domain commands are accessed through **router tools** (`{domain}_cmd`). A few domains also have standalone MCP tools with typed parameters.

| Access Path | Pattern | Example |
|-------------|---------|---------|
| **Router tool** | `{domain}_cmd(command="name", params={...})` | `blueprint_cmd(command="get_info", params={"asset_path": "/Game/BP"})` |
| **Composite tool** | `{domain}_compose(spec)` | `blueprint_compose(...)` for new asset creation |
| **Standalone tool** (Reflect, some Editor/QA) | Direct function call | `query_class_context("AActor")` (removed Reflect wrappers use `reflect_cmd(command="class_hierarchy", params={"root": "AActor"})`) |

Router commands use **bare names** — e.g., `get_info`, `create`, `list`. Never prefix them with the domain or the old wrapper style.

**When in doubt:** Use the router tool `{domain}_cmd` with the bare command name from the lists below.

> Non-core router descriptions are fixed summaries with a `More: core_cmd capabilities
> {domain:"<name>"}` pointer; command names and required params come from that domain scope, and
> parameter signatures from `core.get_operation_schema`. On parameter errors, re-read — never guess.

### Standalone tools vs the router passthrough

A standalone tool and the router route to the same native command but do **not** expose the same
parameters. The router passes parameters through verbatim, so any declared native parameter is reachable there
even when the standalone tool omits it. Two exceptions are the Python-owned pagination controls:
`limit`/`cursor` are consumed by the commands that page in Python, and a `limit` outside 1–200 is
refused before dispatch with `INVALID_LIMIT` for any command — so an out-of-range `limit` returns that
rather than the native `INVALID_FIELD` a command gives an in-range undeclared `limit`. Known divergences:

| Command | Standalone tool exposes | Native-only (router only) |
|---------|------------------------|---------------------------|
| `blueprint.get_class_defaults` | `asset_path`, `properties`, `blueprint_path`, `include_values`, `include_members`, `discovery_offset`, `discovery_limit` | `changed_only` |
| `blueprint.set_class_defaults` | `asset_path`, `properties`, `compile`, `save`, `expected_fingerprint`, `items`, `blueprint_path` | `echo` |
| `editor.get_recent_logs` | `severity`, `since_seconds`, `since_cursor`, `category` | `until_cursor`, `limit`, `count_only`, `contains` |
| `get_capabilities` | — | Python-only `detail` (`names` default / `full`) and `domain` |

`get_capabilities` also differs the other way: the Python router adds **Python-only** `detail`
(`names|full`, default `names`) and `domain` parameters that are validated and stripped before the
native call — the native command receives neither. The default `detail=names` view lists each domain's
commands as bare name strings; `domain=<name>` narrows either view to one registered domain (an unknown
domain refuses with `INVALID_FIELD` listing the registered ones). Use `detail=full, domain=<name>` (or
`get_operation_schema` / `profile_operation_schema` for one operation) when you need descriptions and
parameter signatures. Native `get_capabilities` itself declares no params and is not self-listed in the
`core` domain's command array.

`core_cmd capabilities` is the compact command index: every registered command with its required
params, optional `domain` scope, and `format` (`json` default, `text` for one line per command).
It is the one-call answer to "what is possible here"; optional params and exact contracts stay in
`core.get_operation_schema`. With `domain`, JSON adds static `notes` and text embeds them under
`# notes`; notes carry workflow guidance and composite specs for that domain and work from live,
cache or fallback. Full-index text command lines are unindented and include a domain-notes pointer
header. With no editor it serves the Saved capabilities cache or the generated fallback and
reports `source` / `editor_available:false`; every command still carries the manifest-level
`requires_editor:true`. The text form is the `cortex://capabilities` MCP resource (registered for
the default `all` toolset only).

---

## Asset Path Forms

Every `asset_path`-style parameter accepts the same three forms of one asset:

| Form | Example |
|---|---|
| Package path | `/Game/Dir/BP_A` |
| Asset object path | `/Game/Dir/BP_A.BP_A` |
| Generated class path | `/Game/Dir/BP_A.BP_A_C` |

Use the form a command returned: `data.search_assets` rows, `blueprint.list` entries, `graph` context
`asset_path`, `anim.get_animbp_info.asset_path` and `reflect` class paths all round-trip into the next
command. A real asset whose own name ends in `_C` keeps priority over the generated-class convention,
and a wrong object name is refused instead of falling back to another asset in the package. `umg_cmd`'s
`widget_class` also accepts a Widget Blueprint generated class path, and `editor_cmd` asset actions
(`capture_editor_panel`, `wait_editor_ready.reopen_assets`) open the asset a class path names.
Subobject paths (`Pkg.Outer.Inner`) are not asset inputs.

## Response Handling

### Large Responses — Auto-Truncation

When a generic MCP response exceeds 40,000 characters, the response formatter finds the largest list with 10+ items, binary-searches for the max item count that fits, and returns `_truncated` metadata:

```json
{
  "rows": [...],
  "_truncated": {
    "original_count": 500,
    "returned_count": 42,
    "suggestion": "Pass 'limit' parameter to paginate through results."
  }
}
```

If no truncatable list exists, the response is replaced with `{"success": false, "_error": "RESPONSE_TOO_LARGE"}`.

This budget bounds generic response delivery. `graph.apply_patch` prune uses a dedicated
complete-or-refuse boundary at `mcp_limits.max_response_chars=40000`: an incomplete or oversized
preview is refused rather than truncated, and an oversized apply is refused before mutation. Only
lossless large-island inventory retrieval remains unsupported future scope; the bounded response
guard is tracked at [CortexSandbox #102](https://github.com/etelyatn/CortexSandbox/issues/102).
See [`resources/typed-blueprint-authoring.md`](resources/typed-blueprint-authoring.md). **Stop and reconcile**
after any ambiguous or lost outcome; never approve a partial inventory, retry blindly, or treat a
response read as a pre-mutation gate.

### Complete-or-refuse reads

Reads that own an explicit selector never silently shorten a payload. When the condensed JSON would
exceed the 40,000-character ceiling they return a refusal envelope instead of a partial page, and the
generic `_truncated` marker is never used for them:

```json
{
  "success": false,
  "_error": "RESPONSE_TOO_LARGE",
  "_message": "data.get_data_asset response exceeds 40000 characters; the complete read was refused.",
  "reader_complete": false,
  "_suggestion": "Select the needed members with 'fields' instead of reading the whole DataAsset."
}
```

`reader_complete=false` is the authoritative signal — never treat the absence of `_truncated` as proof
that a read was complete. Refusing reads narrow the request instead of retrying unchanged:
`data.get_data_asset` (`fields`), `material.get_material` (`properties`/`include_input_state`),
`material.list_connections` (`include_input_state`), `material.get_node` (`properties`), `umg.get_tree`
(`out_path`/`depth`/`max_nodes`/`names_only`), `graph.get_subgraph`
(`out_path`/`node_ids`/`detail=summary`/`include_edges`), `blueprint.export_migration_analysis` (`out_path`),
`blueprint.get_class_defaults` / `list_settable_defaults` / `list_inherited_properties`
(`properties`/`include_values`/`discovery_limit`), `data.get_data_catalog` (`sections`,
`include_asset_paths=false`), `get_capabilities` (`detail=names`, `domain`), and
`reflect.class_detail`/`query_class_context` (`detail=summary`).

### Pagination

Pagination is **owned by the command**, not the transport. Two mechanisms exist and are not
interchangeable:

**Python cursor pages** — for list commands the Python layer caches, pass a Python-only `limit`
(integer 1–200) for a first page with `_pagination` metadata, then pass `cursor` (opaque token from
`_pagination.next_cursor`) to fetch the next page without re-calling C++:

```json
{
  "rows": [...],
  "_pagination": {
    "returned": 20,
    "total": 347,
    "has_more": true,
    "next_cursor": "eyJrZXkiOiAiYWJjMTIzIn0="
  }
}
```

The cache keeps 16 snapshots for 10 minutes. Every stored result gets a monotonically increasing `snapshot_id`, carried inside the cursor and reported in `_pagination`, so two identical requests keep independent cursors instead of replacing each other. On expiry, re-send the original command with `limit` to restart (never for `core_cmd` `batch_query`, see below).

**Native-owned windows** — `data.query_datatable`, `data.search_datatable_content`,
`data.search_assets`, `level.list_actors`, `reflect.find_overrides`, `reflect.find_usages`,
`reflect.get_dependencies`, `reflect.get_referencers`, `reflect.search`, `statetree.list_assets`,
`editor.list_cvars`, `editor.get_recent_logs`, `anim.list_assets`, `gen.list_jobs`. Their
`limit`/`offset` (or the command's own cursor fields) are forwarded to the owner unchanged and the
native window is authoritative: no Python `cursor` is accepted (it is refused with `INVALID_CURSOR`),
the native `limit=0` "unlimited" sentinel keeps its owner meaning, and an oversized page refuses
rather than being shortened. Read the command's own completeness field — `is_complete`, `has_more`,
`truncated`, `tree_complete`, `next_offset`, `next_cursor` — instead of assuming a fixed page size or
a uniform `_pagination` envelope.

### Projection, filtering, and paging are different parameters

Do not conflate them:

- **Projection** (`fields`) is a whitelist of response keys or property paths. It never changes
  *which* objects are returned; omitting a key means "not requested", not "not present".
- **Filtering** (`class_names`, `path_prefixes`, `query`, `class_name`) selects the population.
- **Paging** (`offset`/`limit`, `since_cursor`/`until_cursor`, `discovery_offset`/`discovery_limit`)
  selects a slice of an already-filtered, already-ordered population. If your filter has no effect,
  check the parameter *name* against the command's schema before assuming the data is absent.

### Error Codes

| Code | Meaning | Recovery |
|------|---------|----------|
| `RESPONSE_TOO_LARGE` | Nothing truncatable, or a complete-or-refuse read refused an oversized page | Narrow the request: selectors/`fields`/`detail`/`sections`/`depth`/`limit` (see the refusal's `_suggestion`) |
| `INVALID_FIELD` | A declared-required parameter is missing (every domain), a parameter is outside a command's declared set on the enforcement-opted commands above, or a request names no settable field | Pass only declared parameter names (the refusal lists the accepted set) and supply the declared-required ones |
| `INVALID_PROPERTY_VALUE` | Value is not a token the command accepts (for example an unknown anchor `preset`, alignment or `size_rule`) | Use one of the values named in the refusal |
| `INVALID_LIMIT` | Python `limit` not an integer in [1, 200] | Pass an integer in range, or use the command's native window |
| `INVALID_CURSOR` | Cursor token malformed, **or** a Python `cursor` was sent to a native-owned window | Restart Python pagination with `limit`; for a native window use its own `offset`/`since_cursor` |
| `CURSOR_EXPIRED` | Cached results expired (10-minute TTL, 16 snapshots) | Re-send original read with `limit`; for `batch_query` do NOT re-run the batch, its steps may mutate: the executed results were not recoverable, so verify state by readback |
| `CONNECTION_ERROR` | The MCP server could not reach the editor or the connection dropped mid-request | Check `get_status`/editor PID; never retry a mutating call blindly — read state back first |

---

## Core (`core_cmd`)

- `get_status` — connection health, registered domains, engine/plugin versions
- `get_data_catalog` — unified project data overview (cached 10 min)
- `refresh_cache` — clear all cached MCP responses
- `schema_status` — check if `.cortex/schema/` exists, per-domain freshness and version (no editor required)
- `get_operation_schema` — live editor construction contract for one command (`domain`, `command`) or a batch (`operations: [{domain, command}, ...]`, max 200; per-entry `error{code,message,details}`). `operations` is mutually exclusive with `domain`/`command` (`INVALID_FIELD`); more than 200 entries is `BATCH_LIMIT_EXCEEDED`, and a malformed entry refuses the whole call (`INVALID_FIELD`) instead of returning a per-entry error. `source`, `editor_instance_id` and `plugin_build_id` are top-level; the batch reply adds `count` and `operations[]`, and every error entry repeats `domain`/`command`. A single lookup returns `source`, `editor_instance_id`, `plugin_build_id`, `router`, `domain`, `command`, and `params`. A capabilities cache never proves a command is executable.
- `batch_query` — the MCP-facing batch: run multiple commands in one round-trip with `$ref` resolution (see `resources/batch-pipeline-guide.md`); the router forwards it to the editor's native `batch` command, which `core_cmd` does not expose under that name. Requires exactly one non-empty `commands` or `steps` array and accepts `label`, `stop_on_error`, `rollback_on_error`, and `verify_rollback`. `label` titles the batch's single undo entry. The latter two publish graph-rollback metadata only; actual rollback behavior depends on the editor implementation.
- `run_steps` — run a playtest chain in one call: `steps` (1 to 200, each `{command, params}` or `{wait: {type, ...}}` with the `qa.wait_for` params directly under `wait`, `$steps[N].data.x` refs allowed), `stop_on_error` (default `true`), `timeout_seconds` (default 60, max 600). Steps run one after another across editor frames, so deferred commands (input sequences, `umg.act`, `qa` waits, screenshots, PIE start/stop) work, unlike `batch_query`. No shared transaction and no rollback. A step also fails when its reply says `condition_met: false`, `passed: false`, `arrived: false` or `refused: true`. Reply: `results[]` (`index`, `command`, `success`, `data`, `error_code`, `error_message`), `succeeded`, `failed_index`, `timed_out`, `count`, `total_steps`. Check `succeeded`, because the envelope succeeds when a step fails. It is sent once: after `UNKNOWN_OUTCOME` verify state by readback instead of re-sending. Accepts `limit`/`cursor` like `batch_query`. Refused as steps: `batch`, `batch_query`, `run_steps`, `automation.run_tests`, `replay.start_replay`, a real `validate_assets` fix, and `graph.apply_patch`/`apply_text`.
- `undo` — undo the most recent editor transaction(s) without the UI. `steps` (integer, default 1, minimum 1) undoes newest first; when fewer entries exist it undoes what exists and reports `complete: false` with `stopped_reason: "undo_history_exhausted"`. `dry_run: true` lists the affected `transactions[].title` and `available_steps` without changing anything. Reply: `requested_steps`, `undone`, `complete`, `dry_run`, `transactions`, `available_steps`, `can_undo`, `can_redo`. Refused with `INVALID_OPERATION` while a transaction is active (including inside a batch) or when real undo has nothing to undo. It reverts recorded edits only; asset creation and files already saved to disk are not rolled back.
- `switch_editor` — select target editor by PID or index when multiple editors are running
- `shutdown` — graceful editor shutdown. `force` (strict boolean, default `false`): with unsaved packages and no `force` the command is refused with `UNSAVED_CHANGES` (`details.dirty_packages` = `[{package, file}]`, `details.count`) and arms nothing, so the editor keeps running and a repeat is refused the same way; `force: true` discards the dirty flags, exits and reports `discarded_count`/`discarded_packages`.
- `list_dirty_packages` — read-only, no params: `count` and `packages` (`[{package, file}]`, sorted; `file` is empty for a never-saved package; transient, script and PIE packages are excluded). Call it before a restart or shutdown to see what would be discarded.

`batch_query` accepts `rollback_on_error` and `verify_rollback`. Rollback is capability-gated and applies only to supported graph node/link operations; it does not undo pin-value, UMG, material, or other domain mutations.

`batch_query` also accepts the Python-owned `limit` and `cursor`. The batch executes exactly once; its `results` are stored as a snapshot and pages are served from that snapshot, never by re-executing. Without `limit`, a response that fits is returned whole. An oversized response never discards the executed results and never advises re-running: the first page that fits comes back with `_pagination` (`next_cursor`, `snapshot_id`) and a `_note` saying the batch already executed and the remaining step results are available by `cursor`.

### Profile-aware live schema contract

- `profile_operation_schema(profile, domain, command)` — returns a live-editor-backed contract with policy gating (`policy_allowed`), execution shape (`router`/`batch`), retry budget (`budget_remaining`), and restart guidance. Structured editor failures remain nested as `unreal_error: {code, message, details}`, including after retry-budget exhaustion. The default `UMGAuthoring` profile permits `umg`, `graph`, and `core` domains only. That gating is schema discovery, not call interception: a direct router call is not blocked by the profile, so the effective restriction is whatever filtering the external host applies — report a `policy_allowed: false` response as a stop signal, not as proof that a direct call would fail.

### Strict router envelope

**Unknown params are refused.** Every routed domain command enforces its declared parameter set: an undeclared top-level param (a typo, a removed name, a stale alias) is refused with `INVALID_FIELD` (`Unknown param 'x'. Accepted params: ...`), and the error lists the accepted params, so read it instead of guessing. Keys starting with `_` pass this router check, but commands with their own closed key sets (`graph.apply_patch`, `blueprint.remove_interface`, `replay_cmd`) still refuse them. A missing required param is refused only by commands that declare `.StrictParams()`; others report it from the handler. Before sending an unfamiliar command, fetch its declared params with `core.get_operation_schema`.

All `{domain}_cmd` tools enforce the canonical shape `{command: string, params: object}`. Extra top-level operation fields or non-object `params` are rejected with `INVALID_INVOCATION_SHAPE`. `core.batch_query` rejects empty/missing/non-array `commands` locally before contacting the editor.

### Error preservation

Every public tool reports a failure as one object and the MCP result sets `isError: true` whenever the
decoded object carries a non-empty `_error`:

```json
{"success": false, "_error": "INVALID_VALUE", "_message": "location must be a 3-number array", "...": "non-reserved details"}
```

Details are never flattened into the message, and the editor's own code is the `_error`: a raised
`UECommandError` is published with the editor's `code`, `message` and details (for example
`query_class_context` returns the editor's `suggestions`), a lost connection becomes
`_error: "CONNECTION_ERROR"`, and a request refused locally (router shape, composite spec,
pagination) returns `INVALID_FIELD` or `INVALID_OPERATION`. A composite whose batch step failed
reports the first failed step's native `error_code` as `_error`, or `INVALID_OPERATION` when that step
reported none. A response-size or limit refusal (`RESPONSE_TOO_LARGE`, `LIMIT_EXCEEDED`) is a failure
too, so it also carries `success: false`. There is no `{error}`/`{error, message}` object and no
`Error: ...` text for a tool failure. Do not override reserved fields `success`, `_error`, `_message`,
or `_command`.

**Native codes.** A missing required parameter is `INVALID_FIELD` in every domain. A Blueprint asset
path that does not resolve is `BLUEPRINT_NOT_FOUND` — the Blueprint and UMG commands, the `graph.*`
commands, `editor.focus_node`, `blueprint.export_snapshot`/`export_text_inventory`, and
`anim.get_animbp_info`/`rebind_function` — while a missing map, macro or other non-Blueprint asset stays
`ASSET_NOT_FOUND`. A package or map save that fails is `SAVE_FAILED`; `SERIALIZATION_ERROR` remains for
JSON/text serialization and non-save failures such as a refused deletion.

### Asset Editor Commands (`core.*`)

Manage asset lifecycle. All commands accept a single path, a list of paths, or glob patterns (e.g., `/Game/Data/DT_*`).

- `save_asset` — persist in-memory changes to disk (`asset_path`, `force`, `dry_run`)
- `open_asset` — open asset editor tab(s) (`asset_path`, `dry_run`)
- `close_asset` — close asset editor tab(s) (`asset_path`, `save`, `dry_run`)
- `reload_asset` — discard in-memory changes and reload from disk; closes open tabs before reloading (`asset_path`, `dry_run`). A domain-bound observer can add per-entry `embedded_owners` (`asset_path`, `widget_name`, `null`) and an `embedded_instruction` when the reload left a loaded dependent's embedded widget null: do not compile, save, or runtime-check those owners; a fresh Editor process is required
- `list_redirectors` — read-only inventory of the redirectors under a content folder (`path`, `recursive` default `true`): `redirector_path`, `destination`, `referencer_count`, `referencers`; fixes up, deletes and saves nothing
- `validate_assets` — run the editor Data Validation subsystem plus enabled project validators over explicit `assets` or a content folder `path` (`recursive` default `true`; exactly one of `assets`/`path`); native `limit`/`offset` page the sorted asset list before validation (default 50, max 200). Each asset row reports `asset_path`, `class`, `valid`, `result` (`valid`/`invalid`/`not_validated`/`skipped`), `errors`/`warnings` with `severity`, `message`, `fixable` (external actor rows carry `owner_asset_path`, and their owner-level tokens are non-fixable and never applied through the actor row). `fix: true` previews (`dry_run: true`) or applies validator fix tokens on the returned page, reports `fixed`/`applied_fixes` or `planned_fixes`, and returns observed `changed_packages`/`saved_packages`; a real fix is one-shot, refused inside `batch_query`, and returns a bounded outcome (labels and per-asset applied-fix lists capped, asset rows trimmed before package truncation with metadata) that never advises retrying the fix (reconcile with `list_dirty_packages` and `validate_assets(fix=false)`).
- `get_asset_metadata` — read Asset Registry stored tags for one asset (`asset_path`): `asset_path`, `package_path`, `asset_class`, sorted `tags` (e.g. DataTable `RowStructure`, Blueprint `GeneratedClass`/`ParentClass`, searchable properties). This is Asset Registry metadata, not actor `Tags`.
- `set_asset_metadata` — set writable registry-backed tag properties (`asset_path`, non-empty `tags` object, optional `dry_run`): `CPF_AssetRegistrySearchable` properties and Blueprint `BlueprintDescription`/`BlueprintCategory`/`BlueprintDisplayName`. Returns `changed` (`{tag, old, new}`), `applied`, `unsaved`; transactional/undoable and unsaved until `save_asset`. Refuses derived/read-only tags (`PROPERTY_NOT_EDITABLE`), unknown tags (`INVALID_FIELD`), and instanced sub-object properties (`UNSUPPORTED_OPERATION`) with a reason; all tags are staged before mutation.
- `diff_asset` — deterministic structured diff between two assets (`asset_a`, `asset_b`, optional `detail` `full` (default) or `summary`): returns `same`, `class_match`, `mode` (`structured`/`datatable`/`export_text`), `class_a`/`class_b`, `counts`, and `changes` `{path, kind, old?, new?}`. Same-class assets walk reflected property paths (including nested structs, arrays, fixed `ArrayDim`, canonical sorted sets/maps, DataTable rows); class mismatch compares top-level export text. Identical assets return `same: true` with `changes: []`.
- `fixup_redirectors` — neutral redirector fixup under a writable mounted content folder (`path`, `recursive` default `true`, `dry_run` default `false`): reports `redirectors_found`, `redirectors_fixed`, `unreferenced_redirectors`, `referenced_redirectors`, `referencer_packages`, `deleted_packages`, `saved_packages`, `retained_packages`. Both dry-run and real calls refuse `EDITOR_NOT_READY` while the Asset Registry is still gathering. `dry_run: true` reports classification and referencer packages without loading or dirtying; real runs refuse referenced redirectors before mutation with `UNSUPPORTED_OPERATION` (Unreal's fixup opens its interactive report dialog), refuse read-only files in the expanded delete set (`details.read_only_packages`), and refuse editor `OnAssetsCanDelete` vetoes (`details.vetoed_packages`, preflighted on the expanded delete set), otherwise force-delete unreferenced redirectors. `deleted_packages` lists only packages whose object is gone and file is absent; `retained_packages` lists incomplete removals and `redirectors_fixed` counts redirectors with both object gone and file absent. `blueprint.fixup_redirectors` is the compatibility alias.

Deletion takes one path (not a list or glob) and is permanent; it cannot be undone:

- `delete_asset` — delete one asset in memory, then its package file (`asset_path`, `force`). Refuses non-writable content mounts (`INVALID_FIELD`) and, without `force`, any asset other packages reference (`HAS_REFERENCES`; `details.referencers` lists them). With `force`, loaded references become null. When the editor refuses the delete, the asset and its file stay and the error is `SERIALIZATION_ERROR`.
- `delete_folder` — delete every asset in a folder in one batch (`folder_path`, `recursive` default `true`, `force`). Refuses non-writable mounts and bare content roots such as `/Game`. Without `force`, a reference from outside the folder refuses the whole call; references between the folder's own assets never block. Per-asset failures are listed in `failed`.

### Standalone

- `schema_generate` — generate LLM-readable `.cortex/schema/` files from live editor data (requires running editor) *(top-level MCP tool, not routed through core_cmd)*

---

## Object (`object_cmd`)

Generic reflected-property access for any loaded UObject — the long tail that has no domain setter
(DataAsset fields, plugin settings, anim-sequence settings, arbitrary component defaults,
world-settings fields, material-instance static switches, Niagara user parameters). Prefer a
domain setter or `*_compose` where one exists; use `object_cmd` instead of `editor_cmd(run_python)`
when there is no structured route.

- `describe` — property tree for one object: `object_path`, optional `depth` (1–4, default 1),
  `max_properties` (1–2000, default 200) and case-insensitive `filter`. Rows carry `path`, `type`,
  engine-text `value`, `editable` (writable: no EditConst/Transient/Deprecated; CPF_Edit is not required), `category`
  and `reason` when not editable. Depth descends into struct members and array elements; object
  references are not descended (describe the referenced object by its own path). A capped walk
  returns `truncated: true`.
- `get` — read one `property_path` (dotted, with optional `[index]` array access) as engine text.
- `set` — write one `property_path` with `value` (engine text when the value is a JSON string;
  structured JSON for structs, arrays, enums, object references and FText), optional `dry_run`
  and `force`. Returns `old`, `new`, `applied`, `dry_run`, `forced`. Non-script-package writes are one
  `FScopedTransaction` undo step; script-package CDOs (native settings) apply without a transaction
  and are runtime-only, while content-package CDOs (Blueprint class defaults) dirty the package and
  can be saved. `EditConst`/`Transient`/`Deprecated` properties refuse with
  `PROPERTY_NOT_EDITABLE` unless `force: true`, which reports a warning. JSON that only partially
  applies (unknown fields) is refused rather than reported as applied.

Object paths accept asset, actor, component, sub-object and CDO paths, for example asset
`/Game/Data/DA_Balance.DA_Balance`, map actor
`/Game/Maps/Demo.Demo:PersistentLevel.PointLight_0`, component
`/Game/Maps/Demo.Demo:PersistentLevel.PointLight_0.LightComponent0`, or Blueprint CDO
`/Game/Blueprints/BP_Lift.Default__BP_Lift_C`. Level replies return an `object_path` usable here
directly (`list_actors`, `find_actors`, `select_actors`, `get_selection`, `get_actor`,
`set_transform`, `spawn_actor`; `get_actor`/`set_transform` components and `list_components`
entries also carry their own path). Sub-object paths require the owner to be loaded; open the
asset or world first. A bare asset path is normalized to its object path. Struct fields that are
not reflected (for example `FVector` components) have no member path; read and write the whole
value as engine text (`(X=1,Y=2,Z=3)`).

---

## Data (`data_cmd`)

- **DataTables:** `list_datatables`, `get_datatable_schema`, `query_datatable`, `get_datatable_row`, `add_datatable_row`, `update_datatable_row`, `delete_datatable_row`, `search_datatable_content`, `import_datatable_json`, `get_struct_schema`
- **Raw/schema file exports:** `export_datatable_json`, `export_string_table_json`, `export_data_assets_json`, `export_schema_json`, `export_bulk_json`
- **Snapshot diff:** `compare_data_json`
- **File-backed imports:** `apply_import_ops_json`
- **Type replacement (UDS/UDE → native):** `plan_type_replacement`, `verify_type_replacement`
- **GameplayTags:** `list_gameplay_tags`, `validate_gameplay_tag`, `register_gameplay_tag`, `register_gameplay_tags`, `resolve_tags`, `list_gameplay_tag_sources`, `get_gameplay_tag`, `add_gameplay_tag`, `rename_gameplay_tag`, `remove_gameplay_tag`, `set_gameplay_tag_comment`
- **DataAssets:** `list_data_assets`, `list_data_asset_classes`, `get_data_asset`, `update_data_asset`
- **User-defined types:** `list_user_types`, `create_user_struct`, `get_user_struct`, `update_user_struct`, `create_user_enum`, `get_user_enum`, `update_user_enum`
- **CurveTables:** `list_curve_tables`, `get_curve_table`, `update_curve_table_row`
- **StringTables:** `list_string_tables`, `create_string_table`, `get_translations`, `set_translation`, `update_string_table`
- **Search:** `search_assets`

`get_struct_schema` accepts a struct short name, the `F`-toggled name, or an object path under any mounted package root (`/Script/Module.FMyStruct`, a `/Game/...` user struct asset, plugin or engine content). An object path is loaded only when it exists and the Asset Registry says it is a struct; a non-struct asset is refused without loading.

User-defined structs (`UUserDefinedStruct`) and enums (`UUserDefinedEnum`) are created and edited inside the domain: `list_user_types {kind?, path_filter?}`, `create_user_struct {asset_path, fields?, dry_run?}`, `get_user_struct {asset_path}`, `update_user_struct {asset_path, add?, remove?, rename?, change_type?, dry_run?, save?, out_path?}`, `create_user_enum {asset_path, values, dry_run?}`, `get_user_enum {asset_path}`, and `update_user_enum {asset_path, add?, rename?, remove?, force?, dry_run?, save?, out_path?}`. Struct field entries are `{name, type, default?, tooltip?}`; `type` accepts `bool`, `int`, `int64`, `float`, `double`, `string`, `text`, `name`, referenced struct/enum names or asset paths (`/Game/.../E_Rarity.E_Rarity`), `Class*` object references, `TSubclassOf<Class>` class references and `TArray<T>` (no nested containers). Enum `values` are `{name, display_name?}` with 1–254 entries. `get_user_struct` returns each field's `name`, `property_name` (the GUID-suffixed FProperty name DataTable row JSON uses), `type`, `guid`, `default`, `tooltip` and `editable`; engine-normalized defaults may differ in float formatting (for example `1.500000`). Updates run in one transaction; `remove`/`rename`/`change_type` keys refer to fields present before the call; results report `operations`, `affected_assets`, `dependents` and `stale_dependents`. `dry_run=true` validates in a transient package without creating or mutating anything and runs the same DataTable row/container preflight as apply; `save` defaults to `true` for updates (`save=false` leaves the edited package dirty without saving). Declared string/boolean parameters and nested descriptors require exact JSON types (numbers are not coerced). Enum `rename` changes display names only (token and value stay) and cannot use the generated `_MAX` display name; `remove` renumbers surviving values sequentially and refuses `HAS_REFERENCES` unless `force=true`, which remaps reflected DataTable row values (set elements/map keys that would change are refused before mutation) and reports any value it could not write in `warnings`. Adding a value moves old `_MAX` sentinels to the new `_MAX`. Removing every value in one call or exceeding the 254-value intermediate add limit is refused. `create_datatable` accepts a saved `UUserDefinedStruct` as `row_struct` as well as a C++ `FTableRowBase` struct.

Enum value keys in `update_user_enum` resolve stable tokens before display labels. `update_user_struct` and `update_user_enum` cap embedded referencer lists at 100 entries (`referencer_count`/`referencers_truncated`, top-level `referencers_truncated`); pass `out_path` as a `.json` file under `Saved` to write the complete preview/apply report. Oversized applied responses automatically retain a complete report under `Saved/CortexUserTypes/` and return `report_path`, and the MCP response boundary preserves the applied/saved outcome (or refused `_error`/`_message` with list counts) while reducing oversized detail.

`create_string_table` starts a localization workflow without leaving the data domain: `{string_table_path, namespace?}` creates and saves the asset, the namespace defaults to the asset name, and the returned `string_table_path` is ready for `set_translation` / `update_string_table`. Duplicate paths refuse with `ASSET_ALREADY_EXISTS` and an invalid or non-writable path refuses with `INVALID_FIELD`.

`create_data_asset` refuses an abstract class with `INVALID_OPERATION`. To recover, call `list_data_asset_classes`: it lists the loaded `UDataAsset` subclasses the create command can resolve, concrete only by default (`include_abstract=true` adds the abstract bases with `abstract: true`), with optional `path_filter`. Each entry carries `class_name`, `class_path`, `abstract`, and `is_blueprint`; pass either name form to `create_data_asset`. The abstract refusal also names up to five concrete candidates.

For large or repeatable data migrations, use raw export commands for large reads, `export_schema_json` for offline validation inputs, `compare_data_json` for exported-snapshot review, and `apply_import_ops_json` for the guarded write phase. Small targeted edits should still use direct mutation commands.

File-backed Data command responses use a compact summary envelope: `success`, `partial`, `warnings`, `errors`, `files_written`, `targets_touched`, and nested `counts`. Raw export payload files and durable import reports on disk remain the detailed sources of truth. For `apply_import_ops_json`, queue counts are exposed under normalized nested keys such as `operations`, `validated`, `previewed`, `attempted`, `applied`, `failed`, and `save_failed` instead of legacy summary aliases.

Use `export_schema_json` when the job is offline schema validation rather than raw payload review. It writes DataTable row schemas, transitive struct closure, DataAsset class property schemas, and StringTable metadata to disk while keeping the MCP response compact.

`get_data_asset` returns a deep reflected property payload. Inspect additive `partial` and `issues` fields before assuming every nested field serialized cleanly.

`export_data_assets_json(include_properties=true)` performs deep property export. In partial mode it can report `partial`, `issue_count`, and `omitted_assets`; in strict mode (`allow_partial=false`) blocking serialization issues fail the export instead of writing an incomplete asset set.

### Data Localization Migration Examples

Generic router dry-run prefix migration:

```json
{
  "tool": "data_cmd",
  "command": "update_string_table",
  "params": {
    "string_table_path": "/Game/Data/ST_CodexEntries.ST_CodexEntries",
    "dry_run": true,
    "verbose": false,
    "operations": [
      {"type": "replace_all", "old_prefix": "entry.", "new_prefix": ""}
    ]
  }
}
```

Dry-run `operation_results` are preview-only: successful operations report `applied=false`, `would_apply=true`, and `status="would_apply"`. Apply with `dry_run=false` only after the preview is clean or after intentionally setting `allow_partial=true`.

Routed form:

```text
data_cmd(command="update_string_table", params={
  "string_table_path": "/Game/Data/ST_CodexEntries.ST_CodexEntries",
  "operations": [{"type": "replace_all", "old_prefix": "entry.", "new_prefix": ""}],
  "dry_run": true,
  "verbose": false
})
```

Scan DataTable `FText` references:

```json
{
  "tool": "data_cmd",
  "command": "search_datatable_content",
  "params": {
    "table_path": "/Game/Data/DT_CodexEntries.DT_CodexEntries",
    "search_mode": "string_table_refs",
    "string_table_path": "/Game/Data/ST_CodexEntries.ST_CodexEntries",
    "key_pattern": "entry.*",
    "limit": 100
  }
}
```

For `search_mode="string_table_refs"`, the generic `data_cmd` router forwards `limit` to C++ so scans can return more than the normal default batch size. Use `limit` as the scan cap; cursor pagination is not used for this mode.

Update nested `TArray<UStruct>` table-backed `FText` fields:

```json
{
  "tool": "data_cmd",
  "command": "update_datatable_row",
  "params": {
    "table_path": "/Game/Data/DT_CodexEntries.DT_CodexEntries",
    "row_name": "fireball",
    "row_data": {
      "Steps": [
        {
          "Description": {
            "value": "Charge flame.",
            "string_table": {
              "table_id": "/Game/Data/ST_CodexEntries.ST_CodexEntries",
              "key": "fireball.step_0"
            }
          }
        }
      ]
    },
    "dry_run": true
  }
}
```

### Snapshot Diff Example

Compare two exported snapshots and write the canonical diff report to disk:

```json
{
  "tool": "data_cmd",
  "command": "compare_data_json",
  "params": {
    "left_path": "Saved/CortexExports/baseline/quests.json",
    "right_path": "Saved/CortexExports/proposed/quests.json",
    "report_path": "Saved/CortexExports/diff/quests_diff.json",
    "mode": "datatable_rows",
    "ignore_fields": ["LastModified"],
    "include_equal": false
  }
}
```

Use `mode="auto"` only for canonical Cortex export wrappers. Use explicit modes for top-level arrays or custom wrappers, and inspect the report file on disk for the full added/removed/changed summary.

### File-Backed Import Queue Example

Preview a migration queue:

```json
{
  "tool": "data_cmd",
  "command": "apply_import_ops_json",
  "params": {
    "ops_path": "Saved/CortexImports/quest_cortex_ops.json",
    "report_path": "Saved/CortexImports/quest_import_report.json",
    "dry_run": true,
    "apply": false,
    "query_back": true,
    "stop_on_error": true,
    "allow_partial": false
  }
}
```

Real apply requires `dry_run=false` and `apply=true`. The MCP response is intentionally compact; inspect the JSON report on disk for per-operation results, warnings, failures, and query-back payloads.

### Read contracts

`search_assets` — `query` is a case-insensitive substring over asset name *or* object path;
`class_names` is an **exact** class-name filter (subclasses excluded); `path_prefixes` are canonical
mounted package folders (`/Game/X`, recursive on folder boundaries). Rows are projected over the
caller's `fields` whitelist (default `[path, name, class_name]`; allowed
`path|name|class_name|package_path`). It is **natively paged** by `offset`/`limit` (defaults `0`/`50`)
over a deterministic canonical object-path order applied *before* paging, so pages are stable:
`total_matches` is the exact filtered population independent of the page, and the next page is
`offset = next_offset` while `is_complete == false`. `count_only=true` returns before ordering with
`assets=[]`, `count=total_matches`, `next_offset=total_matches`, `is_complete=true`. Malformed arrays/prefixes/fields
refuse `INVALID_FIELD` before any registry fetch. The former scalar `class_filter`/`path_filter` reads
and the `total_before_limit` field are gone.

`list_gameplay_tag_sources` / `get_gameplay_tag` — source-aware tag inspection: sources report `kind` (`ini|data_table|native`), `path`, `writable`/`reason`, `restricted` and `tag_count`/`exact_count`; a tag node reports `comment`, `explicit`, `restricted`, `allow_non_restricted_children`, `parent_tags`, `child_tags` (capped with `child_tags_truncated`) and `sources`. `add_gameplay_tag` (`tag`, `comment?`, `source?`, `restricted?`, `dry_run?`), `rename_gameplay_tag` (`from`, `to`, `source?`, `dry_run?`, `force?`), `remove_gameplay_tag` (`tag`, `source?`, `dry_run?`, `force?`) and `set_gameplay_tag_comment` (`tag`, `comment`, `source?`) edit only writable sources and refresh the tag manager without restarting the editor. Duplicates refuse `TAG_EXISTS` naming the owner; read-only/native sources refuse `TAG_SOURCE_READ_ONLY`; `remove_gameplay_tag` refuses referenced tags with `HAS_REFERENCES` unless `force=true`; rename reports `references` (`references_rewritten: false`) and adds engine redirects where supported (`force=true` renames explicit children or proceeds without a redirect). The MCP boundary bounds oversized authoring outcomes while preserving applied/error fields and listing omitted detail arrays under `_outcome_detail_omitted`/`_outcome_detail_counts`. `resolve_tags` canonicalizes through the tag manager and redirects: `matched_tags` are canonical names and `unresolved_tags` echo the caller's strings. Legacy `register_gameplay_tag`/`register_gameplay_tags` are unchanged.

`list_data_assets` — the filter parameter is `class_name` (optional, subclass-aware via `IsChildOf`);
`path_filter` is unchanged. The retired `class_filter` is refused with `INVALID_FIELD` naming the
accepted parameters, because `list_data_assets` enforces its declared parameter set rather than
silently ignoring an undeclared filter.

`get_data_asset` — `fields` (optional array of non-empty paths) turns the read into a path-keyed
selected read; omitted/empty keeps the previous full deep reflected read. An unresolvable path refuses
`PropertyNotFound`. `partial`/`issues` are always present (`issues` may be empty); `warnings` appears
only when package capture produced warnings.

`get_data_catalog` — `sections` (allowed `datatables|gameplay_tags|data_assets|string_tables|curve_tables`;
omitted/empty builds every section; an unknown name refuses `INVALID_FIELD`). A section key absent from
the response means that section was not requested. `include_asset_paths` (default `false`) controls the
per-class `asset_paths` inventory inside `data_asset_classes[]`; the default response no longer carries
it. Reachable from both `data_cmd` and `core_cmd`.

### User-defined struct/enum replacement (`plan_type_replacement`, `verify_type_replacement`)

A user-defined struct (UDS) or enum (UDE) is replaced by a native `USTRUCT`/`UENUM` through `[CoreRedirects]` in `Config/DefaultEngine.ini` plus an editor restart. **Cortex never writes an ini, never adds a redirect at runtime, never restarts the editor and never deletes the user type.** The operator does those steps; the two commands plan and prove the change. Both are synchronous with a 1800 s MCP router wait.

- **`data_cmd` `plan_type_replacement`**: params `user_type` (required, asset path `/Game/Folder/UDS_Name`), `native_type` (required, `/Script/Module.Name` or the type name; must be a `BlueprintType`), optional `member_map` (struct only: `{"<user member friendly name>": "<native property>"}`, the key may also be the GUID-suffixed member name), `value_map` (enum only: `{"<user value token or display name>": "<native enumerator>"}`), `baseline_dir` (a directory under `Saved`, `Content` or `Config`: every affected DataTable and DataAsset is exported there with the existing exporters **before any redirect exists**) and `out_path` (plan file, default `Saved/CortexTypeReplacement/<name>.plan.json`, written atomically). It returns the plan, `affected_counts`, the first 50 `affected_assets` (`affected_truncated`), `plan_path`, and the exact redirect lines to paste. Struct: one `+ObjectRedirects=(OldName="<uds>",NewName="<native>",OverrideClassName="/Script/CoreUObject.ScriptStruct")`, one `+StructRedirects=(...)` and one `+PropertyRedirects=(OldName="<native>.<GUID member>",NewName="<native member>")` per member. Enum: one `+EnumRedirects=(OldName,NewName,OverrideClassName="/Script/CoreUObject.Enum",ValueChanges=(("NewEnumerator0","A"),...))`. **`StructRedirects` alone does not redirect a UDS import**; the `ObjectRedirects` + `OverrideClassName` line is what swaps the class, so paste all emitted lines.
  - Matching: friendly name exact, then `member_map`; types are compared on the compiled UDS pin type against the native property (containers and terminals included; `float` vs `int` is refused). A UDS/UDE-typed member is accepted only when that inner type is already redirected to the native member's type (replace leaf types first).
  - Refusals are `INVALID_OPERATION` with `details.problems[{code, subject, message}]` listing **every** problem: `unmatched_member`, `type_incompatible`, `duplicate_target`, `unknown_member_map_entry`, `nested_user_type`, `native_not_table_row` (a DataTable uses the user struct but the native struct is not an `FTableRowBase`), `user_type_not_compiled`, `unmatched_value`, `value_mismatch` (enumerator numeric values must be equal), `unknown_value_map_entry`, `no_values`, `redirect_present` / `redirect_conflict` (a redirect for the user type is already registered; remove the lines and re-plan, or run verify), `native_not_blueprint_type`. `INVALID_FIELD`: missing native type, wrong kind, `member_map` on an enum. `ASSET_NOT_FOUND`: the user type is missing.
  - `affected_assets` are the Asset Registry hard referencers of the user type's package, classified without loading: `blueprint`, `datatable` (+`row_struct`), `data_asset`, `struct`, `enum`, `world`, `other`. No ini is touched (`Config/DefaultEngine.ini` is byte-identical afterwards). The plan carries a `plan_hash`.
- **`data_cmd` `verify_type_replacement`**: params `plan_path` (required, the plan file), `save` (required strict boolean) and optional `out_path` (full per-asset result to a file; the response stays bounded). Order: the plan hash is recomputed (an edited plan → `STALE_PRECONDITION`); the native type is resolved; the plan's redirects are **probed** in this editor (Object incl. `OverrideClassName`, Struct, one Property per member; enum: Enum incl. `OverrideClassName` and every `ValueChanges` entry). A missing probe is **`REDIRECTS_NOT_ACTIVE`** with `missing_redirects` (the exact lines), `reasons` and the restart `instruction`; nothing was loaded or saved. With the redirects active it loads every affected Blueprint, DataTable and DataAsset, compiles Blueprints, checks each was `converted` (a variable still typed with the user type, or a DataTable whose RowStruct is not the native struct, means it loaded before the redirects), diffs each baseline export (normalised through the member/value maps so a real difference is never masked) against a fresh export with `compare_data_json` (`rows_added/removed/changed`, up to 10 `changed` samples with `key` and `fields`, `equal`), optionally resaves, and re-queries `still_referenced`. Top-level `equal` is `true` only with a baseline, zero differences and no problems, `null` with a note when there is no baseline. `save:true` is explicit: an affected package with unsaved changes → `DIRTY_EDITOR_STATE`, and a blocked path is refused before anything is touched; `save:false` restores the dirty flag it found. Nested structs/enums, worlds and other classes are listed under `skipped` (their references still show in `still_referenced`).
- **Order of operations:** `reflect_cmd find_type_usages` (inventory) → `plan_type_replacement` with `baseline_dir` → paste the lines into `Config/DefaultEngine.ini` `[CoreRedirects]` → **restart the editor** → `verify_type_replacement save:false` → fix differences → `verify_type_replacement save:true` → `find_type_usages` against the native type → when `still_referenced` is empty, `core.delete_asset` the user type and then remove the redirect lines. `verify` does not delete.

---

## Blueprint (`blueprint_cmd`)

- **Assets:** `create`, `list`, `get_info`, `delete`, `duplicate`, `compile`, `save`, `rename`, `reparent`

`compile` returns `compile_status`, `error_count`, `warning_count` and `diagnostics` for the compiler result, plus `ensure_count` and `ensures` (`{expression, message}`) for synchronous engine ensures raised on the compiling thread while the compiler ran. Ensures never change the status or counts; treat `ensure_count > 0` as a flag for inspection. Successful batch `items[]` entries carry the same fields in `data`; a failed entry reports `error_code`/`error_message` without the embedded details payload. Plain `ensure` sites fire once per editor session, so only `ensureAlways*` sites report on every compile. The MCP transport may shorten an oversized `ensures` array and marks it with `_truncated`; `ensure_count` keeps the native count.

`list` takes `path`, `type` and `exclude_types`. `type` selects one family and `exclude_types` (array) removes families; they combine and are case-insensitive. Vocabulary, in classifier precedence: `Interface`, `FunctionLibrary`, `MacroLibrary`, `AnimBlueprint`, `EditorUtility`, `Widget`, `Component`, `Actor`, `Object` (any other resolved UObject parent), `Unknown` (parent unresolvable). An unknown value is refused with `INVALID_FIELD` listing the vocabulary. Rows carry `type`, `asset_class`, `parent_class` (the immediate parent; for a Blueprint parent, its asset name without `_C`), `parent_class_path`, and `native_parent_class`. The `blueprints` array pages through the Python `limit`/`cursor` mechanism below. `get_info` and `analyze_for_migration` report the same `type` vocabulary.

Every Blueprint and graph read command that follows an `ObjectRedirector` adds `resolved_from_redirector` (the destination object path); `compare_blueprints` adds `source_resolved_from_redirector` / `target_resolved_from_redirector`. When the field is present the payload describes the destination asset, so use that path for further work.

`get_info` accepts `include_inherited` (**default `false`**) and an optional `compact` boolean (**default `true`**). By default only the Blueprint's own functions are listed. Pass `include_inherited: true` to also list inherited C++ callables; when they are listed, every function entry carries `source` (`"blueprint"`/`"inherited"`) even in compact mode, so the two stay distinguishable. Compact still omits empty `inputs`/`outputs` arrays; pass `compact: false` when you need full parameter signatures (e.g., during BP→C++ migration analysis). The response also carries `interfaces: [{name, path, is_blueprint, implementation_graphs: [names]}]`: the interfaces this Blueprint itself implements (interfaces inherited from the parent are not listed). Widget Blueprints also carry the UMG compiler's tick prediction: `tick_frequency` (`Auto`/`Never`), `tick_prediction` (`WontTick`/`OnDemand`/`WillTick`) and `tick_prediction_reason` (empty or `Script|Native|Anim|Latent`); other Blueprint types omit all three.
- **Structure:** `add_variable`, `remove_variable` (guarded: see Native member adoption), `change_variable_type` (guarded: see Native member adoption), `add_function`, `get_class_defaults`, `set_class_defaults`, `configure_timeline`, `set_component_defaults`, `add_scs_component`, `remove_scs_component`, `rename_scs_component`
- **Class Settings:** `add_interface`, `remove_interface` (guarded: `preserve_implementations` required, `dry_run` first, apply with the dry run's `expected_validation_hash`), `replace_interface` (guarded, one asset, same hash-only apply), `set_tick_settings`, `set_replication_settings`
- **Migration:** `analyze_for_migration`, `cleanup_migration`, `remove_scs_component`, `rename_scs_component`, `recompile_dependents`, `fixup_redirectors`, `compare_blueprints`. `fixup_redirectors` (`blueprint.fixup_redirectors` alias of `core.fixup_redirectors`) is folder-wide and recursive by default, force-deletes unreferenced redirectors, and refuses referenced redirectors before mutation because Unreal's fixup requires its interactive dialog; `dry_run` reports classification/referencer packages without changes. The migration pipeline never calls it (see `resources/cpp-migration.md`). `remove_scs_component` and `rename_scs_component` always write the package; `rename_scs_component` also saves the dependents it touches. `recompile_dependents` compiles with `SkipSave` and publishes `dirty_packages` (package names that became dirty during the run, excluding packages already dirty) in both the success data and the failure details.
- **Native member adoption (guarded, strict params, `dry_run` first):** `reparent`, `rename_member`, `adopt_native_member`, `adopt_scs_into_native`, `swap_scs_component_class`, plus guarded `remove_variable`, `change_variable_type` and `cleanup_migration`. All take `dry_run`, an optional `expected_fingerprint` object (returned by a dry run), `compile` and `save` (`save` requires `compile`), and report `apply_status`, `compile_status`, `readback_status`, `rollback_status`, `save_status`. The `adopt_native_member` apply also publishes `dirty_packages` (package names that became dirty during the run, excluding packages already dirty), including when every carried value was unchanged. Params: `reparent` {`asset_path`, `new_parent`; `dry_run`, `expected_fingerprint`, `compile`, `save`, `acknowledged_collisions`, `report_path`, `resync_embedded`}; `rename_member` {`asset_path`, `kind` (`variable`/`function`/`dispatcher`/`local`), `old`, `new`; `function`, `dry_run`, `expected_fingerprint`, `compile`, `save`, `persist_embedded`, `acknowledged_losses`}; `adopt_native_member` {`asset_path`, `mappings` [`{bp_variable, native_property, default?}`]; `transfer_default`, `retarget_nodes`, `dry_run`, `expected_fingerprint`, `compile`, `save`, `acknowledged_losses`}; `adopt_scs_into_native` {`asset_path`, `mappings` [`{scs_node, native_component}`]; `copy`, `remove_scs`, `dry_run`, `expected_fingerprint`, `compile`, `save`, `acknowledged_losses`}; `swap_scs_component_class` {`asset_path`, `component_name`, `new_class`; `dry_run`, `expected_fingerprint`, `compile`, `save`, `acknowledged_losses`}; `remove_variable` {`asset_path`, `name`; `dry_run`, `expected_fingerprint`, `compile` (default false), `save` (default false), `remove_referencing_nodes`, `acknowledged_losses`}; `change_variable_type` {`asset_path`, `variable`, `type`; `dry_run`, `expected_fingerprint`, `compile`, `save`, `acknowledged_losses`}; `cleanup_migration` {`asset_path`; `new_parent_class`, `remove_variables`, `remove_functions`, `dry_run`, `expected_fingerprint`, `remove_referencing_nodes`, `acknowledged_collisions`, `acknowledged_losses`, `expected_cdo_values`, `compile`, `save`}. Error codes: `AMBIGUOUS_CLASS`, `INVALID_PARENT_CLASS`, `NAME_COLLISION`, `POTENTIAL_DATA_LOSS` (with `required_acknowledgment`), `MEMBER_REFERENCED`, `MISSING_PROPERTY_REDIRECT` (returns the `[CoreRedirects]` line), `READBACK_MISMATCH`, `STALE_PRECONDITION`. To move a variable into a native parent use `adopt_native_member`, not `remove_variable`/`cleanup_migration` (removal destroys the referencing nodes). Workflow and rules: `resources/cpp-migration.md`, "Guarded native member adoption".
- **`clear_recovery_block`:** params `asset_path` (required) and optional `dry_run` (default `false`; verifies and reports `would_clear`, clears nothing). Clears a failed-recovery block without reloading only when the failed guarded run's recorded checks are exclusively compiled-state (`generated_state`/`recovery_compile`) and the current snapshot (same sections), migration fingerprint and graph authoring hash still equal the recorded pre-call values; it reports `fingerprint_matches`, `snapshot_matches`, `graph_hash_matches`, `compiled_state_matches_before`, `blueprint_status`, `package_dirty` and `next_actions`. A mismatch refuses `STALE_PRECONDITION`; a proof-less or content-failed block refuses `INVALID_OPERATION` and needs `core_cmd` `reload_asset`. The command never recompiles the class or changes the dirty flag.
- **Graph maintenance and search:** `delete_orphaned_nodes`, `remove_graph`, `search`, `find_variable_references`. `search` takes `search_in` areas `pins` (pin defaults), `nodes` (node names/titles), `cdo` and `widgets`, default all four, and every response carries `searched` in that order. `nodes` matches a variable get/set member name (`variable_get`/`variable_set`), a call function (`call_function`), a macro graph (`macro_instance`), a composite graph (`composite`), or the full displayed node title (`node_title`; context lines such as `Target is <Interface>` are part of the match) when no member matches; one match per node, `location` = `<graph>/<node>`, with `node_id`, `graph_name` and (nested graphs) `graph_guid`. Variable node names are no longer in `pins`. `find_variable_references {asset_path, variable}` (read-only; `variable_name` is an accepted alias, exactly one of the two) lists every get and set node of one Blueprint variable or inherited native property, matched by resolved member owner rather than by name (a function-local variable of the same name is not this member): `variable`, `declared_in`, `is_native`, `get_count`, `set_count` and `references: [{kind (get|set), node_id, node_guid, graph_name, graph_guid, subgraph_path, entries: [{name, node_guid}], consumers: [{node_guid, node_class, title, pin}]}]`. `entries` are the live entries that reach the node (the `graph_metrics` reachability, carried through collapsed graphs), `consumers` the distinct nodes on its output links (through reroutes). An unknown variable is `INVALID_FIELD`.
- **Text inventory and migration verification:** `export_text_inventory`, `export_snapshot`, `compare_snapshots`, `compile_all`
- **Project-wide analysis export:** `export_migration_analysis`

`export_snapshot(asset_path, out_path, sections?)` writes a deterministic migration snapshot to a file and returns only `asset_path`, `out_path`, `format_version` and `counts` (`variables[].default` is read from the CDO; `components` records this Blueprint's own overrides of inherited components; own SCS nodes carry `attached_to_inherited`); `compare_snapshots(before, after, report_path?)` diffs two snapshot files into `added`/`removed`/`changed`/`moved` per section (a CDO property whose declaring class changed with an equal value is `moved`, decided on the value alone with a `type_change` marker and float/double compared at float precision; an empty compared set and duplicate record keys are refused) and limits the inline report to 40000 characters (`RESPONSE_TOO_LARGE` — pass `report_path`). `compile_all(out_path, path_prefix | paths, types?)` compiles a folder or an explicit list through the single-asset compile (assets blocked after a failed recovery are skipped with a reason; one garbage collection at the end; synchronous, router window 1800 s), writes the per-asset report and returns `out_path`, `totals` and `first_failures`. All file paths must resolve under the project `Saved`, `Content` or `Config`. FText values in class defaults, `cdo_delta` and snapshots carry the localization identity: literals report `namespace` (empty is valid) and `key`, string-table texts keep `string_table.{table_id,key}`, and `compare_snapshots`/`TextDescriptorsEqual` compare identities and the display `value` case-sensitively, so a case-only key change is a reported change and a complete identity no longer marks the record `incomplete`. A plain literal pin write (a caller that supplied no identity) accepts an engine-assigned namespace/key on readback; a readback literal without identity still carries `PARTIAL_TEXT_METADATA`. On write, `namespace` and `key` must be supplied together (strings; namespace may be empty, key must be non-empty).

`graph_metrics` (read-only; exactly one of `asset_path` or `asset_paths`, optional `thresholds` `{max_nodes_per_entry: 10, max_nodes_per_blueprint: 30}`) measures only logic that can run. Scope: every ubergraph and function graph plus every interface-implementation graph, limited to K2-schema graphs (Widget Blueprint graphs included). AnimGraphs and state-machine graphs are skipped, producing no entries and no `unreachable` rows; macro graphs are never measured alone, only through their instances. An **entry** is a node with an exec output and no exec input (events, custom/bound/input events, Enhanced Input and debug-key nodes, function entries). A function entry is always live; other entries are live only when an exec output is linked. A **functional node** is reachable from a live entry by exec flow plus the backward data closure (for a function entry also seeded from its `FunctionResult` nodes), excluding the entry, `FunctionResult`, comments and reroutes; macro instances and collapsed nodes count as the functional nodes of their inner graph (a recursive instance contributes nothing; a body node reached by two instances counts twice; an unresolved instance with no inner graph counts as one functional node). Each entry and `totals` also carry `direct_functional_nodes` (functional nodes counted in the entry's own graph), `macro_instances` (expanded macro/collapsed instances, recursive ones and instances inside another asset's macro graph included) and `macro_expansion_nodes` (functional nodes counted inside their bodies), with `functional_nodes = direct_functional_nodes + macro_expansion_nodes`. `all_nodes` is the authored unit; it equals `direct_functional_nodes + entry_nodes + result_nodes + unreachable_nodes + disabled_nodes + macro_instances` only when every counted instance is an authored node of the Blueprint's own measured graphs and there are no collapsed bodies or local macro graphs. A Blueprint's own macro/collapsed body nodes are counted once in `all_nodes` and per reached instance in `macro_expansion_nodes`; an instance inside another asset's macro graph is not in `all_nodes` at all. Unreachable/disabled findings cover the Blueprint's own graphs and its own macro/collapsed bodies, never a foreign macro graph's nodes. The response has `has_tick` (true only for a live Tick), `totals` (`functional_nodes`, `direct_functional_nodes`, `macro_instances`, `macro_expansion_nodes`, `entry_nodes` (enabled entry nodes), `result_nodes` (reached function result nodes), `all_nodes` (the unique authored nodes of the Blueprint's own graphs, collapsed bodies and tunnels included, comments and reroute knots excluded; each counted once), `unreachable_nodes`, `disabled_nodes`, `ghost_entries`, `entries`), `entries` (`graph`, `name`, `kind`, `node_id`, `live`, `functional_nodes`, `direct_functional_nodes`, `macro_instances`, `macro_expansion_nodes`, `conditionals`, `variable_gets`, `max_getter_fanout`), `unreachable` (per graph, up to 50 node ids), `ghost_entries`, `thresholds`, and `violations` (`scope` entry or blueprint, with `limit`). Non-live entries report `functional_nodes: 0`. `asset_paths` (array, exclusive with `asset_path`) measures several Blueprints in one call: `{assets: [per-asset payload identical to the single-asset response | {asset_path, error: {code, message}}], count}` in request order. An entry whose `max_getter_fanout` is above 1 has a getter feeding several consumers; split it with `graph_cmd` `split_getter`. An oversized response is refused; use `analyze_for_migration` with `sections: ["complexity_metrics"]` for a bounded summary. When the requested path is an `ObjectRedirector`, the payload keeps the requested `asset_path` and adds `resolved_from_redirector` with the destination object path (single and each `asset_paths` row).

`analyze_for_migration` takes an optional `sections` array; omitted or empty means all. The identity fields (`name`, `asset_path`, `type`, `parent_class`, `native_parent_class`, `parent_class_path`) are always present. Valid sections: `is_compiled`, `variables`, `functions`, `scs_components`, `scs_collisions`, `dynamic_components`, `graphs`, `per_graph_elements`, `latent_nodes`, `timelines`, `event_dispatchers`, `interfaces_implemented`, `input_bindings`, `construction_script`, `widgets`, `named_slots`, `widget_animations`, `widget_bindings`, `referenced_user_types`, `cdo_overrides`, `instanced_subobjects`, `widget_dependencies`, `entity_summary`, `complexity_metrics`. An unknown name is refused with `INVALID_FIELD` before any output, and an oversized unselected analysis is refused with a suggestion to pass `sections`. `compare_blueprints` takes `sections` from `variables`, `functions`, `components`, `cdo`. On plugin builds that predate the #119 fix a Widget Blueprint can report an empty `widgets` array; read the tree with `umg_cmd(command="get_tree")` instead.

For a Widget Blueprint, `widgets` lists the full widget tree in pre-order, each row with `is_variable` and `bound_events_in_graph`; `entity_summary` keeps only the variable or event-bound widgets. Only `is_variable: true` widgets are BindWidget candidates.

`remove_graph` deletes a whole function, macro, extra event graph, custom event, or overridden parent event through `blueprint_cmd(command="remove_graph")`; it is not `graph.apply_patch` or `blueprint_compose`. It takes exactly one of `name` (one graph, custom event, or overridden event) or `names` (a non-empty array of unique graph/custom-event/overridden-event names; both or neither is `INVALID_FIELD`). It requires strict boolean `dry_run`, `compile`, and `save`; optional strict `cascade_exec_chain` defaults to `false`. Preview (`dry_run=true`, `save=false`) returns `fingerprint_before` and `validation_hash`; apply requires `expected_validation_hash` (the preview's `validation_hash`, which already commits to the live fingerprint). `expected_fingerprint` (= `fingerprint_before`) is optional and still checked when supplied; a missing hash is `STALE_PRECONDITION`. A `names` request is one unit: the preview lists every graph (`removed_graphs`, `targets`, `deletions`, `removed_count`) with **one** fingerprint and **one** validation hash over the set, and apply removes all of them or none (one transaction, one compile, one rollback). An unknown name refuses the whole set (`GRAPH_NOT_FOUND`, `STALE_PRECONDITION` on apply), as do a protected graph and a custom event listed with the graph that contains it (`INVALID_OPERATION`). `compile=false` never saves, and `save=true` requires `compile=true` and a clean starting package; EventGraph and ConstructionScript are protected. Full semantics: [CortexBlueprint system reference](https://github.com/etelyatn/CortexSandbox/blob/main/docs/systems/cortex-blueprint.md#guarded-graph-removal).

`export_text_inventory(asset_path, out_path?)` is a read-only inventory of every `FText` in a Blueprint: class defaults (recursing through structs/arrays/sets/maps), Widget Blueprint widgets, and every text pin default in every graph. Each entry carries `location` (`class_default`|`widget`|`pin`), `owner`, `path`, `value` and `source_kind` (`string_table`|`literal`|`culture_invariant`|`empty`, plus `table_id`/`key` for String Table entries); entries are sorted so before/after inventories diff line-by-line, and `counts` gives the total and per-`source_kind` numbers. The inline response is limited to 40000 characters. Larger inventories return `_error="RESPONSE_TOO_LARGE"`, `reader_complete=false`, `counts`, `max_response_chars` and a hint — nothing is trimmed silently. Pass `out_path` (a file under the project `Saved`, `Content` or `Config`) to write the full inventory JSON there; the response then contains only `asset_path`, `out_path` and `counts`. An unusable `out_path` (outside those roots, or otherwise unsafe) is refused before any asset work with the safe-file contract's own `INVALID_FILE_PATH`, the same code the Data file commands return.

`export_migration_analysis` analyzes many Blueprints in one call and either writes the result to files or returns it inline: params `path_prefix` (a mounted content folder) **or** `paths` (array of asset paths) — exactly one —, optional `types` (the `blueprint_cmd` `list` vocabulary, case-insensitive), optional `sections` (the `analyze_for_migration` vocabulary plus `graph_metrics`; default is a migration-planning subset), and optional `out_path` (a file under the project `Saved`, `Content` or `Config`; anything else is refused with `INVALID_FILE_PATH` before any work). With `out_path` it writes JSONL, one `{asset_path, analysis, graph_metrics?}` per line (a failed asset is a row `{asset_path, error_code, error_message}`), atomically, plus `<out_path minus extension>.index.json` whose rows carry `name`, `asset_path`, `type`, `parent_class`, `native_parent_class`, `parent_chain` (Blueprint ancestors), `metrics` (`functional_nodes`, `has_tick`, `unreachable_nodes`, `conditionals`), `violations`, `migration_confidence`, `unsupported_node_types` and `blockers`. With `out_path` the response is a compact summary; without it the response carries `assets` (the same JSONL rows), `index`, `totals`, `by_type` and `first_failures` inline, refused with `RESPONSE_TOO_LARGE` above 40000 characters (the envelope names `out_path`, `enumerated`, `analyzed` and registry-tag `by_type`, and stops before analyzing the whole prefix). A `path_prefix` request reports `totals.matched_assets` (Blueprints found before the `types` filter) and a `warnings` entry when the folder matched nothing. Index violations always use the default `graph_metrics` thresholds (10 nodes per entry, 30 per Blueprint) because the command has no `thresholds` parameter. Enumeration mirrors `compile_all`: exactly one of `path_prefix`/`paths`, level script Blueprints excluded, missing paths reported as rows, assets blocked by the mutation guard skipped with a reason. It reads and writes no asset state (it writes the export files in file mode and nothing in inline mode), is synchronous, and the MCP router waits up to 1800 s.

- **Level Blueprint:** No tool builds its path. Use the synthetic asset path `__level_bp__:<map_path>` (for example `__level_bp__:/Game/Maps/TestMap`) with `graph_cmd` commands. Save with `level_cmd(command="save_level")`, not `blueprint_cmd(command="save")`.

### Class default reads and writes

`get_class_defaults`, `list_settable_defaults` and `list_inherited_properties` share one read contract.
`properties` is a **selector**: non-empty ⇒ an effective-value read of those paths (unpaged, `value`
present by default). Empty/absent ⇒ **metadata discovery** over the whole admitted population, paged by
`discovery_offset`/`discovery_limit` (defaults `0`/`100`, limit 1–200) and **without values** unless
`include_values=true`. Omission is a verdict, not a missing field: no `value` ⇒ not requested (or
`include_members`/`changed_only` semantics below); no `discovery_pagination` ⇒ the read was not a paged
metadata read; no `total_properties` ⇒ the read had a `properties` selector. Follow
`discovery_pagination.next_offset` while `is_complete == false`.

Every metadata entry carries `editable_on_template`. A property marked `DisableEditOnTemplate` is
still a class default: `get_class_defaults` and `list_inherited_properties` list it with
`editable_on_template=false`, while `list_settable_defaults` omits it because `set_class_defaults`
refuses to write it.

`include_members=true` expands one level of struct-member metadata (member *values* only with
`include_values=true`). `changed_only=true` (only on `get_class_defaults`) switches to an
**inherited-delta read**: it requires `include_values=true` (explicit `false` refuses), excludes
`include_members` (refuses), and reports `value_mode="inherited_delta"`, `baseline_class`,
`effective_values_complete=false`, `echo_complete`, and `omitted_equal_properties` — a root listed there
provably equals its baseline; an incomplete comparison is flagged, never reported as equal.
`list_settable_defaults`/`list_inherited_properties` refuse `changed_only`. Bad `properties`/control types
refuse `INVALID_FIELD` before any asset load.

`set_class_defaults` gained a per-property `echo` selector (string, default `"diff"`; one of
`diff|full|none`, anything else refuses `INVALID_FIELD`); it affects only the echo, never what is applied,
compiled or saved. Every property record carries `changed` in every mode. `echo=full` returns the
`previous_value`/`new_value` pair; `echo=diff` (default) omits the echo entirely when unchanged, returns
a `changes` map of relative leaf paths for a struct root (plus `value_encodings` for a wide int64 leaf),
and the `previous_value`/`new_value` pair for a scalar/collection root; `echo=none` returns only
`changed`. `FSoftObjectPath`, `FGameplayTag`, `FGameplayTagContainer` and `FInstancedStruct` roots are
always echoed atomically, never as leaf paths. Object and class references accept `"None"` (the
Editor's text-export form) as a null value, alongside `""` and JSON `null`; this covers hard, soft and
instanced references.

`set_class_defaults` saves the package only with `save: true` (default `false`: the change stays in
memory and the package dirty; `compile` still defaults to `true`). Every response reports `saved`: the
success data, each batch `per_item` entry, and the error `details` of a refusal. A refused request rolls
back every applied value, leaves the package as clean or dirty as it was (it stays dirty if a value cannot
be restored), and never saves.

**Reparent safety and embedded widget templates.** A failed `reparent` (compile error or readback mismatch) restores the Blueprint, including its generated-class CDO values (`rollback_cdo_restored`), and lists `reload_packages` (`[{package, file, was_dirty_before}]`) plus a `reload_instruction`: other loaded packages the failed run marked dirty. The rollback restores only the target, so reload those packages from disk before saving them (`was_dirty_before: true` means the reload also discards earlier unsaved edits). The reparent plan (dry run and apply) reports `type_changing_call_sites` and `type_changing_call_site_count`: graph nodes that call through a Blueprint variable or widget binding whose type becomes a base class under the new parent, with `resolves_on_new_type: false` where the compile would break the link, and a non-blocking `warnings` entry. On a Widget Blueprint, `set_class_defaults` and `reparent` report `embedded_instances` (`[{asset_path, widget_name, properties, resynced}]`): templates of that class in other loaded Widget Blueprints whose value still equals the old default of a changed property, so the outer Blueprints would save the stale value as an override. `resync_embedded: true` (default `false`, accepted by both commands) copies the new default into exactly those properties, never over an intentional override, marks the outer Blueprints modified, and with `save: true` saves them (`embedded_saved_assets`). After a `reparent` apply, `dropped_overrides` (`[{asset_path, widget_name, property, instance_value}]`) lists instance overrides whose property no longer exists on the class; with `compile: false` the report is deferred (`embedded_report_pending_compile: true`). `umg.get_embedded_widget_diff` is the stale-template check. When a template stays stale or was captured before the mutation and no longer resolves, the response adds `embedded_stale_owners` (`[{asset_path, widget_names, null_widget_names}]`) and an `embedded_instruction` (also in `warnings`); a null template cannot be repaired by a resync, so do not compile, save, or runtime-check the owner until a fresh Editor process. `umg.get_tree` and the embedded readers also list a null panel child with a `null: true` marker (and count it).

`adopt_native_member` plans `engine_already_adopted` for a same-named native property that is not Blueprint visible once the Blueprint variable no longer exists (the plan warns that no node can resolve to it). While the variable still exists the "not Blueprint visible" refusal remains, and a rename mapping against a missing variable still returns `VARIABLE_NOT_FOUND`.

### Interface migration (`remove_interface`, `replace_interface`)

- **`remove_interface`**: params `asset_path`, `interface_path` and **`preserve_implementations` (required strict boolean)**; optional `dry_run` (default `false`), `compile` (default `true`), `expected_validation_hash` (apply-required: the dry run's `validation_hash`, which commits to the plan and the live fingerprint) and `expected_fingerprint` (optional: the dry run's `fingerprint_before`, checked when supplied). `interface_path` accepts a Blueprint interface package path (`/Game/Dir/BPI_Foo`), its Blueprint object path, its generated class path (`..._C`), or a native interface name/`/Script` path; a wrong object name is `CLASS_NOT_FOUND` and a resolved non-interface Blueprint is `INVALID_OPERATION`. `preserve_implementations:true` keeps interface function graphs as ordinary function graphs and turns interface events into same-named custom events with their pin links (engine `bPreserveFunctions`); `false` deletes the graphs and removes each interface event's **island** with it in the same guarded run: the exec chain the event drives plus the pure/data nodes that only feed it. Removal is conservative: a node another live entry also reaches, or that a kept node still drives or consumes, is kept (`shared`); timelines, macro instances, collapsed-graph nodes and Add Component nodes are never deleted (`timeline`, `macro_instance`, `collapsed_graph`, `component_template`) and nothing behind them is deleted; an interface event inside a collapsed graph deletes nothing (`collapsed_graph`). **`dry_run:true`** changes nothing and returns per function `{function, implementation (function_graph|event|none), node_count, disposition (promoted_to_function|converted_to_custom_event|deleted|removed_with_body), in_asset_callers}`; for an event removed with `preserve_implementations:false` it also lists `removed_node_guids` and `retained_node_guids: [{node_guid, reason}]` (exactly what apply deletes and keeps; `disposition` is `deleted` when nothing is removed with the event), plus `validation_hash` and `fingerprint_before`. **Apply** (`dry_run:false`) needs `expected_validation_hash`, otherwise `STALE_PRECONDITION`; it verifies the predicted disposition on the live graphs **before** compiling and restores the verified pre-state explicitly on a mismatch (`READBACK_MISMATCH`) or a compile error (`COMPILE_FAILED`). One editor undo restores the removed nodes and their links. A missing or non-boolean `preserve_implementations`, or an unknown field, is `INVALID_FIELD`; a non-implemented interface is `INVALID_OPERATION`; an asset blocked after a failed recovery is refused `INVALID_OPERATION`.
- **`replace_interface`**: params `asset_path`, `old_interface` (implemented interface: asset or class path), `new_interface` (class path: native `/Script/Module.Name` or a Blueprint interface class), `function_map` (array, one entry per implemented old function: `{from, to (default = from), pin_map: [{entry: "input"|"output", from_pin, to_pin}]}`; every replacement pin is mapped exactly once) and **`dry_run` (required strict boolean)**; optional `compile` (default `true`; required for `save`), `save` (default `false`; needs `compile` and a clean starting package → `DIRTY_EDITOR_STATE`), `expected_validation_hash` (apply-required: the preview's `validation_hash`, which commits to the live graph state), `expected_fingerprint` (optional: `fingerprint_before`, checked when supplied) and `patch_id` (UUID; derived from the canonical request when omitted, so replaying an identical request is an unchanged no-op). It is a thin entry over the `graph.apply_patch` `replace_interface` migration (same outcome for the same request): the graphs of the mapped function-style functions are **adopted** by a new description of the new interface so every body node keeps its GUID, each stale entry/terminator is replaced through the `replace_entry` path (`pin_map` is fail-closed), the old description and its unimplemented stubs are removed, and the Blueprint is compiled once with journaled recovery (exactly one recovery compile). Preview returns `functions`, `dropped_stubs`, `new_stubs`, the compact `preservation[]` contract, `validation_hash` and `fingerprint_before`. Refusals (`INVALID_OPERATION`, nothing mutated): old interface not implemented; new interface already implemented; an implemented old function missing from `function_map`; a `to` that is not a function of the new interface or crosses function/event style; an incomplete `pin_map`; a name collision; **an in-asset caller of the old interface (retarget it first)**; a derived Blueprint that overrides a mapped function (migrate it in the same wave); `LIMIT_EXCEEDED` past `max_scanned_nodes`. `STALE_PRECONDITION` for a missing/stale hash or a stale supplied fingerprint; `READBACK_MISMATCH`/`COMPILE_FAILED` after a verified restore; `rollback_status:"unverified"` blocks the asset against further mutation.

### Composite

- `blueprint_compose` — atomic creation of a new Blueprint with variables, functions, and initial graph nodes; success includes the `undo` block described in `resources/batch-pipeline-guide.md` (one titled entry, asset creation not covered)
- `blueprint_compose(mode="update", asset_path=..., patch={...})` — forwards exactly one reviewed
  `graph.apply_patch` envelope (the facade owns `asset_path` and refuses a conflicting
  `patch.asset_path`); a legacy `nodes`/`connections` update arrives without a `patch` and is refused
  with `MIGRATION_REQUIRED`

---

## Graph (`graph_cmd`)

- `list_graphs`, `get_subgraph`, `search_nodes`, `trace_exec`, `trace_dataflow`, `list_event_handlers`, `find_event_handler`, `find_function_calls`, `describe_node`, `add_node`, `remove_node`, `remove_nodes`, `split_getter`, `connect`, `disconnect`, `set_pin_value`, `get_node_settings`, `set_node_settings`, `auto_layout`, `get_authoring_context`, `apply_patch`, `export_text`, `diff_text`, `apply_text`
- `set_pin_value`: use `value` for non-text pins and literal-only simple values; use structured `text` for `FText` pins, especially StringTable-backed text. `value` and `text` are mutually exclusive. The new default is validated against the pin's engine schema before it is written: an unacceptable value (including an object/class path that does not resolve) is refused with `INVALID_VALUE` and no pin changes.
- `disconnect`: `node_id` + `pin_name` breaks every link on that pin; the `connect` shape (`source_node`, `source_pin`, `target_node`, `target_pin`) breaks only that one link and leaves the pins' other links intact. A link that does not exist is refused with `INVALID_OPERATION`; mixing the two shapes is `INVALID_FIELD`.
- `connect` / `disconnect` node identifiers accept a node object name (`node_id`) or a node GUID (`node_guid`), the same contract as `remove_nodes`, `split_getter` and `auto_layout`, so the GUIDs `apply_patch` returns in `node_mappings` can be used directly; an identifier that resolves to neither is `NODE_NOT_FOUND`.
- `apply_patch` `connections`: an exec input keeps its existing links and accepts several sources, except the implementation parent-call terminal, which stays single-link (splice it by disconnecting its entry link first); a data input is exclusive, and a planned second link or a link conflicting with a planned default is refused with the competing connection/default error.
- `get_node_settings` / `set_node_settings` (Animation Blueprint graph nodes only): read and write the node's settings struct by property path relative to it (`BoneToModify.BoneName`, `AlphaBoolBlend.BlendInTime`, `LayerSetup[0].BranchFilters`). `set_node_settings` takes `values` (path -> JSON value; write each value once, overlapping paths are refused with `INVALID_FIELD`), `dry_run` and `expected_fingerprint` (from `get_node_settings`, which also digests the node settings so unsaved edits are detected). Every path is validated before anything changes: unknown or read-only members (`INVALID_PROPERTY_PATH`), members whose value comes from a pin or binding, maps, sets and instanced objects (`INVALID_OPERATION`; use `set_pin_value` for pins), unconvertible values, numbers outside `ClampMin`/`ClampMax`, fixed-size array resizes and bones missing from the target skeleton (`INVALID_VALUE`). The apply is one undo step that runs the node's own edit reactions and reconstructs it, reporting `pins_added`/`pins_removed`; compile and save stay explicit.
- Property Access nodes (Animation Blueprints only): `add_node` / `apply_patch` family `PropertyAccess` with `params.path` (array of segments from the Anim Blueprint class: properties, `Name[N]` array elements, getter functions); the path is validated before mutation and a failing segment is named (`INVALID_FIELD`); non-Anim or child Anim Blueprints and macro graphs are refused (`INVALID_OPERATION`). `get_subgraph`, `search_nodes`, traces and the `add_node` response carry `property_access: {path, text_path, resolved, thread_safe}` on these nodes (`thread_safe` describes the path, not the compiled call site).

Use `describe_node` before raw `add_node` authoring to inspect the accepted class, parameters, and pins. Correct an invalid request before attempting the mutation. Invoke it as `graph.describe_node` through `graph_cmd`.

`get_authoring_context` publishes candidate graphs, canonical GUIDs, mutability, subgraph paths,
fingerprint and native limits; `apply_patch` previews and applies one guarded graph patch. Read the
live schema before building requests. The bounded complete-or-refuse MCP prune route is implemented;
oversized apply is refused before mutation. Only lossless large-island inventory retrieval remains
unsupported future scope; the bounded response guard is tracked at
[CortexSandbox #102](https://github.com/etelyatn/CortexSandbox/issues/102).
See [`resources/typed-blueprint-authoring.md`](resources/typed-blueprint-authoring.md) for the exact
preflight and refusal fields. Every `core_cmd(batch_query)` rejects nested `graph.apply_patch` before
any subcommand, regardless of rollback settings; mutation approval is not paginated.

`export_text`, `diff_text` and `apply_text` expose the round-trippable graph text format v1:
`export_text` returns canonical text plus `revision`/fingerprint/counts and reads (RollbackSafe);
`diff_text` reports structured node/default/edge changes and bounded refusal reasons without
mutating; `apply_text` applies edited text through the same patch coordinator with the required
`expected_revision` guard. `dry_run=true` and `compile=true` are the defaults, so a default
`apply_text` compiles the would-be state and restores the asset (`compile=false` is the pure
preflight diff); `save=true` requires `dry_run=false` and `compile=true`. The fatal round-trip
verifier re-exports the applied state and requires the fresh export to match desired nodes, edges
and explicit defaults and re-apply as unchanged. `export_text`/`diff_text` accept `out_path` to
write complete results to a file (`diff_text` then returns only a bounded summary with counts,
`refusal_count`, `out_path` and `bytes`, without `diff`/`refusals` arrays); `diff_text`/`apply_text`
accept `text_path` instead of inline `text`; a real apply returns only `diff_counts` and never
diff lists. A preview compile readback or round-trip failure returns a `VERIFICATION_FAILED`
command error after rollback and blocks only an unverified rollback. Every real `apply_text` uses
the MCP one-shot boundary (post-dispatch loss reports `UNKNOWN_OUTCOME` with reconciliation
guidance), pagination fields are refused, and `core_cmd(batch/batch_query)` rejects nested
`graph.apply_text` alongside `graph.apply_patch`. Limits: 4 MiB text/65,536 lines/64 KiB per line,
2048 document nodes, 64 added/removed nodes and pin updates, 256 connections/disconnects, 64 KiB
normalized patch request. `disconnect` in `apply_patch` runs before both `pin_updates` and
`connections`, allowing a disconnected input to take a default in the same patch.

Reviewed `retire_entries` additionally accepts an explicit closed `orphan_component_node_guids`
inventory of exact supported ordinary nodes. `entry_node_guids` may be omitted only for a nonempty
closed orphan inventory; an explicitly empty entry array is invalid, and `additional_node_guids`
still requires entries. VariableGet/Set require resolved class-owned properties; BreakStruct requires
a resolved reflected struct; exact ExecutionSequence and Select are admitted. External consumers,
subclasses and graph owners still refuse. Preview, exact approval, fingerprints, validation hash,
required compile/readback and explicit save remain mandatory; this is not arbitrary node deletion.

`list_graphs` returns user-visible Blueprint graphs. Every entry carries `graph_guid`, `path` (root graph name, then
`/`-joined names; a repeated path gets `~N`) and `graph_guid_unique`. Top-level entries include `kind`
(`ubergraph`, `function`, `macro`, `delegate`, or `interface_impl`); `interface_impl`
entries also include `owning_interface`, and an `AnimationGraph` root adds `graph_class_kind:"anim_graph"`. Delegate graphs are readable but not mutable
through generic graph commands.

`list_graphs` accepts `include_subgraphs`: collapsed/macro subgraphs and nested graphs (Animation Blueprint state machine, state, transition rule, custom transition, conduit and blend space graphs) then appear with `kind` (`composite`, `anim_state_machine`, `anim_state`, `anim_transition_rule`, `anim_custom_transition`, `anim_conduit`, `anim_blend_space`, `anim_blend_space_sample`, `nested`), `parent_graph_guid`, `owner_node_guid`, `path` and, for composites, `subgraph_path`. The `kind` and `parent_graph_guid` filters narrow the list and imply `include_subgraphs`. A tree deeper than 8 levels reports `truncated: true` plus `truncated_parent_graph_guids`; never treat a missing nested graph as absent when `truncated` is set.

`search_nodes` filters are all optional: `node_class`, `function_name`, `display_name` (title substring; `query` is an alias, both together are `INVALID_FIELD`), `graph_name`, `subgraph_path`, `compact`. With no filter it returns every node (compact rows) in the selected scope, which is the paged node inventory. `graph_name` restricts to one graph (with `subgraph_path` for a subgraph); without it every graph is searched. `node_class` is case-insensitive and matches the node's class or any superclass name (a leading `U` is optional), so `K2Node` returns every K2 node; a trailing `*` is a prefix match on the runtime class name. Rows are in `results`, paged by the Python `limit` (1–200) and `cursor` mechanism.

`get_subgraph` takes `graph_name`, `graph_guid`, `graph_path`, `subgraph_path`, `node_ids`, `expand`, `expand_depth`, `include_edges`, `detail`, `out_path`. `detail` selects the node representation: `full` (default) serializes every pin; `summary` omits pin arrays, keeps node identity and metadata, and defaults `include_edges` to true (pass `include_edges:false` for identities alone). Container responses echo `detail`; an unknown value is refused naming the accepted values. Use `summary` for a mid-size graph that would otherwise exceed the inline response budget. `expand` grows a `node_id`/`node_ids` selection along links: `exec` adds the downstream exec chain, `data` adds the pure nodes feeding the included nodes' inputs (transitively, never an impure source), `all` does both — one call on an event or function entry returns the whole routine (entry, calls, getters, result nodes). Object and class pins publish their selected reference in `default_value`, matching `default_descriptor.path`; a null reference stays `None`. Expanded nodes carry `included_by` (`selected`/`exec`/`data`), `via_node` and `depth`; `expand_depth` caps the hops (default unlimited) and the response reports `expand_truncated`. `expand` without a selection, an unknown mode, or `expand_depth` without `expand` is `INVALID_FIELD`. A response over the 40,000-character ceiling is refused instead of shortened: pass `out_path` (a safe-file path; the complete response is written there and the reply is a summary: `out_path`, `node_count`, `bytes`, and `edge_count` with `include_edges=true`), select fewer `node_ids`, or pass `include_edges: false`.

`remove_nodes` removes several nodes in one transaction and one undo step: exactly one of `node_ids` (`node_id` or `node_guid` entries) or `keep_node_ids` (remove everything else in the graph), plus `graph_name`/`subgraph_path`, `dry_run` and the same guards as `remove_node`. `keep_node_ids` naming a function's entry and result clears its body in one call, including macro instances and pure nodes shared with other removed nodes. Every id must resolve (`NODE_NOT_FOUND` removes nothing). Function entry, function result and non-deletable nodes are never removed; they are reported in `kept`. Reply: `removed_node_ids`, `removed_count`, `kept`, `remaining_node_count`, `disconnected_pins`, `dry_run`. With `cascade_exec_chain: true` (strict boolean, `node_ids` only; issue 283) each selected node's exclusively owned downstream exec chain is added: a node is removed only when every exec input that reaches it comes from the removal set, so a node driven from outside (a shared event) stays; the walk follows exec outputs and unresolved (wildcard) reroute knots; a typed data reroute stops it, and pure data nodes are not followed. The reply adds `cascade_exec_chain` and `cascade_node_ids` (the cascade additions, graph order; explicit ids are not repeated). Use it to remove one `EventGraph` event (for example an inherited `ReceiveBeginPlay` override) together with the chain it owns in one call.

`get_authoring_context` also accepts `graph_name` (top level, or `target.graph_name` when `target` has no `graph_ref`; `graph_ref` keeps precedence), resolved like the other graph reads: a name carried by several graphs is `INVALID_FIELD` with `details.candidates: [{graph_guid, graph_name, graph_kind, subgraph_path}]`, a name carried only by nested graphs fails with the resolver's `nested_candidates`. `get_subgraph` returns each node's `position` with `compact: false` (compact omits positions).

`add_node` takes either `position` (absolute coordinates) or `placement: {relative_to: node_id|node_guid, side: left|right|above|below, gap?: pixels (default 80), offset?: {x,y}}` (exclusive with `position`): the node lands beside the anchor's body (estimated size, as `auto_layout` measures it), top-aligned for left/right and left-aligned for above/below, then shifted by `offset`. The response reports the final `position`. An unknown anchor is `NODE_NOT_FOUND`, a coordinate outside int32 range is `INVALID_FIELD`; nothing is added on either refusal.

`graph.apply_patch` authoring nodes accept the same `position`/`placement` pair. `placement.relative_to` may name a `client_id` of the same patch (including a later one), an existing node id or GUID, or the reserved `entry`/`result`/`parent_call` locator; placements resolve in dependency order and a cycle is refused. A created node with neither is auto-placed from its planned links (exec insertion between its neighbours, pure source left of its consumer, otherwise beside its single neighbour) and collision-checked against measured established bodies; explicit `position` stays exact. `layout: {make_room: true}` opts in to shifting the established downstream exec closure when an insertion does not fit. The preview and apply results publish `node_positions` for every planned identity and `layout.shifted_nodes`; a created node that cannot be anchored gets an `UNPLACED_NODE` diagnostic and stays at `(0,0)`. Resolved positions and shifts are part of the preview `validation_hash`.

`remove_nodes` (preview and apply) also reports `override_events`, one row per `K2Node_Event` with `bOverrideFunction` in the removal set: `node_id`, `node_guid`, `function`, `declaration_resolved`, `declared_in`, `native_declaration`, `has_native_default` (removing the override falls back to a reachable native `_Implementation`), `blueprint_callers` (loaded call nodes that resolve to the function, removed nodes excluded: `asset_path`, `graph_name`, `node_guid`, `node_id`), `blueprint_callers_complete` (true only when every registry referencer in the class chain up to the declaring class is loaded and the declaration resolved), `unloaded_referencers` (sorted, capped at 50) with `unloaded_referencer_count`, and `native_callers: "not_enumerable"` (C++ call sites are not discoverable from the editor). Informational: it never blocks the removal, so read it on the `dry_run` before removing an override event. `unloaded_referencers` excludes packages whose assets are all redirectors: a redirector cannot call the removed override.

`split_getter {asset_path, node_id, graph_name?, subgraph_path?, dry_run?}` cleans up getter fan-out (`graph_metrics` `max_getter_fanout` above 1) on a pure `K2Node_VariableGet` whose output feeds several distinct consumer nodes: the first consumer (by link order) keeps the original node and every other consumer gets its own get node (same variable reference and self/target wiring) placed left of that consumer, in one transaction. Response: `original_node_id`, `original_node_guid`, `created: [{node_id, node_guid, consumer_node_id, consumer_node_guid}]`, `consumer_count`, `changed`. A getter with fewer than two consumers succeeds with `created: []`, `changed: false`. Refused with `INVALID_OPERATION`: impure variations (`branch`, `validated_object`), a split struct output pin (recombine first), a reference whose fresh getter cannot reproduce the output pin, and a blocked asset.

Node reads and authoring: a `CallFunction` node with `params.call_kind: "interface_message"` (in `add_node` and in an `apply_patch` node) creates a `K2Node_Message` for an interface function; the `Message` family (`K2Node_Message`) takes `function_name` plus an optional `owner_class` directly, and a non-interface function with `interface_message` is refused. The `ComponentBoundEvent` family (`K2Node_ComponentBoundEvent`) takes `component_name` plus `delegate_name` and is created configured by the engine initializer; the component must be a Blueprint-visible object property and the delegate `BlueprintAssignable`, a second binding for the same pair and a non-ubergraph target are refused, and `K2Node_ActorBoundEvent` is refused because it needs a live level actor. A combined `function_name`/`variable_name`/`delegate_name` selector may be passed together with `owner_class` when both resolve to the same class (short name, object path and `_C` path are equivalent); only a disagreement is refused, naming both fields, and an unresolvable class keeps its own not-found/ambiguity error. Serialized `K2Node_CreateDelegate` nodes report `function_name` and `scope_class`; serialized `K2Node_VariableGet` nodes report `variation` (`pure`, `branch`, `validated_object`), and `blueprint.graph_metrics` counts the `branch` and `validated_object` variations as conditionals.

`apply_patch` endpoints (`connections`, and the `disconnect` array of `{from, to}` pairs, output pin to input pin) accept `{"result": true, "pin": ...}` for the single function result node and `{"parent_call": true, "pin": ...}` for the single parent-call node of a function `target.implementation`, next to `entry`; both are refused for non-implementation, event or ambiguous targets (`INVALID_OPERATION`) and are reserved `client_id`s there. `disconnect` runs before both `pin_updates` and `connect`, so the default entry -> result link (or entry -> parent_call link of a BlueprintCallable override) can be replaced and a disconnected input can take a default in one apply; a link that does not exist is refused at preview. `prune_island` also removes reroute knots whose links all stay inside the removed set, and takes `migration.include_result_producers` (strict boolean, default `false`) to additionally remove pure data nodes whose only consumers are removed nodes or a retained function result node; the severed result pins keep their stored default and each severed link is journaled.

**Nested graph addressing.** `get_subgraph`, `search_nodes`, `trace_exec`, `trace_dataflow`, `list_event_handlers`, `find_event_handler` and `find_function_calls` accept `graph_guid` (any graph in the tree, copied from `list_graphs`) or `graph_path` (the exact `path` from `list_graphs`). Scoped searches cover that graph plus the graphs nested below it; node results carry `graph_guid`. Nested graphs are read-only (`get_authoring_context` resolves them with `is_mutable:false`; `apply_patch` still refuses them; `graph.add_node` refuses a `graph_guid`). Errors: unknown `graph_guid` -> `GRAPH_NOT_FOUND`; malformed or `graph_name`/`subgraph_path`/`graph_guid`/`graph_path` that disagree -> `INVALID_FIELD`; a GUID shared by several graphs (copy-pasted Animation Blueprint states) -> `INVALID_FIELD` with `ErrorDetails.colliding_graphs` — re-send with `graph_path`; a `graph_name` that matches only nested graphs -> `GRAPH_NOT_FOUND` with `ErrorDetails.nested_candidates[{graph_guid, graph_path, kind}]`. `search_nodes`, `list_event_handlers`, `find_event_handler`, `find_function_calls` and `blueprint_cmd graph_metrics` report a cut tree as `truncated: true` + `truncated_parent_graph_guids`; `blueprint_cmd search` reports it as `graph_tree_truncated: true` (its `truncated` is the `max_results` cap). `blueprint_cmd search` and `graph_metrics` include nested graphs; `editor.focus_node` accepts `graph_guid`.

Name-addressed generic reads (`graph_name` only) resolve root graphs: if names collide across categories they resolve the
first match, so prefer `graph_guid`/`graph_path`. Authoring does not rely on that resolution — a patch target is a
`graph_ref` carrying a canonical `graph_guid` (plus an optional `subgraph_path`) taken from
`graph.get_authoring_context`.

`auto_layout` — repositions node bodies using execution-first left-to-right layout with parameter grouping. `mode`: `"full"` repositions eligible non-comment nodes; `"incremental"` only repositions nodes at `(0,0)`, or exactly the `node_ids` targets when that set is given, while reserving established bodies without moving them. `node_ids` is incremental-only: a non-empty array of node ids/node_guids; targets with established neighbours are anchored beside them (predecessor right edge, or left of an established consumer toward its input pin) instead of a fresh full-graph position, and every non-target node is reserved even at a legitimate `(0,0)`. Unknown or ambiguous ids are `NODE_NOT_FOUND`/`INVALID_FIELD`. Optional `graph_name`, `horizontal_spacing`, `vertical_spacing`. To target a composite child, supply both the root `graph_name` and its dot-separated `subgraph_path`; a child path without a root is refused.

The response reports eligible `node_count`, `graphs_processed`, actual `changed_node_count`, and `unchanged`. A repeated unchanged layout does not dirty the asset. Layout never saves implicitly: use explicit asset persistence after inspection. Read graph/node data with `compact: false` to verify positions, and inspect the actual Blueprint Editor surface; a success response alone is not visual or save/reload proof.

### Interface migration ops (`replace_interface`, `retarget_calls`)

Both are `graph.apply_patch` migration-shell operations: standalone (never inside a batch), `target` absent, `nodes`/`connections`/`pin_updates` empty, one asset per call, `expected_fingerprint` and (for apply) `expected_validation_hash` from the preview, `dry_run` default `true`.

- **`replace_interface`**: `migration:{"op":"replace_interface","old_interface":"<BPI asset path or class path>","new_interface":"<interface class path>","function_map":[{"from":"<old function>","to":"<new function, default = from>","pin_map":[{"entry":"input"|"output","from_pin":"<stale pin>","to_pin":"<replacement pin>"}]}]}`. Same contract and refusals as `blueprint_cmd replace_interface` (see Blueprint). The preview inventory publishes `functions`, `dropped_stubs`, `new_stubs`, `in_asset_callers`, `derived_overrides`, `preserved_graphs` and `preservation[]` = per graph `{label, graph_guid, excluded_guids, surviving_nodes, capture_chars, capture_digest}`: the excluded node GUIDs (replaced terminators, dropped stubs), the number of surviving nodes that must come back byte-identical, and the length and digest of the canonical capture. The bulky capture itself stays in the durable plan that the apply is bound to and the native readback compares. The apply is idempotent: replaying the identical request reports `apply_status: "unchanged"` and does not compile.
- **`retarget_calls`**: `migration:{"op":"retarget_calls","from":{"owner":"<old owner: BPI asset path or class path>","function":"<old function>"},"to":{"owner":"<new owner class path>","function":"<new function>","mode":"message"|"call"},"pin_map":[{"from_pin":"<old pin>","to_pin":"<new pin>"}],"sites":[<the exact echo of the preview sites>]}`. Sites are discovered in every graph of the asset (composite children at any depth) and matched by **resolved owner, never by name**: `message` (`UK2Node_Message`), `typed_call` (call with the old owner as member parent) and `interface_cast` (cast to the old owner; its `As<Class>` result pin maps automatically). `mode` defaults to `message` when `to.owner` is an interface and `call` otherwise and only changes message sites (a message becomes a direct typed call; its target pin must connect directly or the site is `blocked: target_incompatible`). **Preview** (omit `sites`) returns `sites[]` = `{graph_guid, subgraph_path, node_guid, node_class_path, kind, pins:[{name, direction, signature, maps_to?, links:[{node_guid, pin}]}], blocked?, replacement_guid?}`, `site_count`, `blocked_count`, `complete`, `awaiting_approval:true` and `validation_hash`. **Apply** requires `sites` exactly as published: a missing, extra or re-linked site, a blocked site, or a stale hash refuses before anything mutates (`INVALID_OPERATION` naming the difference; `STALE_PRECONDITION` for a stale hash or fingerprint; `INVALID_FIELD` for no `sites`). Links are re-made through the schema and never with `BREAK_OTHERS`; the apply verifies the exact node set and links natively and restores every touched node on failure (one recovery compile). Literals of renamed pins are carried when the type is identical; an input with a user value and no counterpart is blocked `default_lost`. Blocked reasons: `unsupported_node_class`, `target_incompatible`, `link_incompatible`, `pin_unmapped`, `default_lost`, `pin_collision`, `split_pin`, `graph_not_mutable`. **There is no replay:** after a successful apply the sites are gone and the fingerprint moved, so re-sending the request is refused (`STALE_PRECONDITION`, or `INVALID_OPERATION` when no site remains); preview again. `LIMIT_EXCEEDED` past `max_scanned_nodes` (2048) or more than 512 sites.

### Compact Serialization (default for node reads)

`search_nodes` and `get_subgraph` serialize nodes compactly by default. `search_nodes` declares an optional `compact` boolean; `get_subgraph` reads the same `compact` flag in the native handler although it is not listed among its declared params. Compact mode strips fields AI agents rarely need, reducing response size on typical graphs.

| Command | `compact=true` strips |
|---------|----------------------|
| `search_nodes` | `node_class` (duplicate of `class`) — no positions in search results to begin with |
| `get_subgraph` | `position`, `node_class`, `pin_count`, hidden pins with no connections/defaults; surviving pins drop pin `category` (duplicate of `type`), empty `subcategory`/`sub_category_object`, `container_type: none`, `is_connected`/`is_reference`/`is_const`/`is_advanced`/`is_hidden: false`, and empty `default_value` |

**Pin skip predicate** (`get_subgraph` only): a pin is excluded only when ALL of `bHidden`, no `LinkedTo`, empty `DefaultValue`, empty `DefaultTextValue`, AND `DefaultObject == nullptr`. Hidden class-reference pins with meaningful defaults are preserved.

**Pass `compact: false` on `get_subgraph` when:**
- Debugging visual layout (need `position` x/y)
- Inspecting every hidden pin (e.g., tunnel boundaries, world-context pins)
- Generating C++ from a BP graph (migration correctness — Ground Truth Table needs full fidelity)
- Running asserts against field presence in tests

See `blueprint-patterns.md` for node class short names and full node type table.

---

## Material (`material_cmd`)

- **Asset:** `list_materials`, `get_material`, `create_material`, `delete_material`, `set_material_property`, `get_statistics`, `compile`
- **Material functions:** `create_material_function`, `list_material_functions`, `get_material_function`, `update_material_function`, `publish_material_function`, `delete_material_function`
- **Root inputs:** `set_material_input`
- **Instances:** `list_instances`, `get_instance`, `create_instance`, `delete_instance`
- **Parameters:** `list_parameters`, `get_parameter`, `set_parameter`, `set_parameters`, `reset_parameter`
  On an instance, each `list_parameters` entry carries `is_overridden` (this instance's own override only), `current_value` (own override), `parent_value` (immediate parent's effective value), `effective_value` (own override or inherited value) and `default_value` (chain-resolved default). `get_instance` lists the instance's own scalar, vector, texture and static-switch overrides.
  `set_parameter` / `set_parameters` validate names and types against the parent's declared global scalar/vector/texture parameters. Unknown names and type mismatches refuse `PARAMETER_NOT_FOUND` naming the parameter and listing available parameters (`Parameter 'NoSuchParam' not found in parent material. Available: ['Alpha', 'Roughness']`); a stale override on a parent instance does not authorize a name. Direct `set_parameters` callers keep partial-success reporting with per-entry `errors`; `material_instance_compose` and `material_compose` with `instances` treat any entry error as a failed step and remove the partial assets.
- **Graph:** `list_nodes`, `get_node`, `add_node`, `remove_node`, `list_connections`, `connect`, `disconnect`, `auto_layout`, `set_node_property`, `get_node_pins`
- **Collections:** `list_collections`, `get_collection`, `create_collection`, `delete_collection`, `add_collection_parameter`, `remove_collection_parameter`, `set_collection_parameter`
  `create_collection` accepts an optional `parameters` array (`[{name, type: scalar|vector, default_value}]`); entries are validated before the package exists and seeding builds the collection's uniform-buffer layout and world instances.
  `delete_collection` deletes the collection and its package file; it refuses non-writable mounts and, without `force`, a collection other packages reference (`HAS_REFERENCES`).
- **Dynamic Instances (PIE):** `list_dynamic_instances`, `get_dynamic_instance`, `create_dynamic_instance`, `destroy_dynamic_instance`, `set_dynamic_parameter`, `get_dynamic_parameter`, `list_dynamic_parameters`, `set_dynamic_parameters`, `reset_dynamic_parameter`

`get_node` accepts an optional `properties` selector (array of non-empty property names). Omitted/empty
keeps the previous full editable read. A selected read keys `properties` by the requested selector and
validates the root segment against the same editable admission as the full read (a dotted path cannot
cross a non-editable root); an unknown or non-editable name refuses `PropertyNotFound`.

`get_statistics` reads compiled shader cost for a material or material instance:

```python
material_cmd(command="get_statistics", params={
    "asset_path": "/Game/Materials/M_Simple",
    "platform": "PCD3D_SM6",   # optional EShaderPlatform name; defaults to the current max platform
    "quality": "high",         # optional low|medium|high|epic or 0..3
    "compile": True,           # optional; synchronously compiles a preview resource first
})
# -> {"compiled": true, "platform": "PCD3D_SM6", "quality": "High",
#     "instruction_count": 123,
#     "representative_shaders": [{"shader_type_index": 0, "description": "Base pass shader", "instructions": 123}],
#     "texture_samples": {"vs": 0, "ps": 1}, "sampler_count": {"used": 1, "max": 16},
#     "interpolator_scalars": {"uv": 0, "custom": 0, "total": 0},
#     "virtual_texture_samples": 0, "virtual_texture_stacks": 0,
#     "shader_errors": [], "offline_compiler_available": true,
#     "statistics_basis": "Material Editor Stats panel sources: ..."}
```

`compile=false` (the default) never compiles: it reports `compiled: false` and any compile errors
when the requested platform/quality has no game-thread shader map. `compile=true` blocks on real
shader work and gets a long MCP receive window. `instruction_count` is the maximum representative
instruction count (worst representative pass); use `representative_shaders` to see each pass. There is
no fabricated `estimated_cost` field — instruction counts, texture samples, samplers and interpolator
scalars are the cost inputs. `FMaterialStatsUtils::GetRepresentativeInstructionCounts` is not exported,
so Cortex reproduces the panel loop with `GetRepresentativeShaderTypesAndDescriptions` and
`FMaterialShaderMap`/`FShaderMapContent` accessors. Refusals: unknown platform/quality
(`INVALID_FIELD`), a material function asset (`INVALID_FIELD` from the material resolver).

`compile` compiles the material or instance for the renderer's active platform and scalability
quality and blocks until the shader compiler answers:

```python
material_cmd(command="compile", params={"asset_path": "/Game/Materials/M_Simple"})
# -> {"asset_path": "/Game/Materials/M_Simple", "asset_kind": "material",
#     "platform": "PCD3D_SM6", "quality": "High",
#     "compile_status": "compiled",        # or "failed"
#     "shader_errors": [], "timing_ms": 1294.2}
```

`compile_status: "compiled"` requires a published, complete shader map for that platform/quality
with no compiler errors; `"failed"` carries the translator/compiler messages in `shader_errors`
(a synthesized message when the map is absent without diagnostics). A shader failure is data, not
a command error. The command does not modify, dirty or save the asset and is not an undo entry. It
refuses to run inside a batch (`INVALID_OPERATION`): batch graph edits defer `PostEditChange`, so
an in-batch compile could validate a stale shader map — call it after the batch. A material
function refuses `INVALID_FIELD`; an instance chain with no base material refuses `INVALID_FIELD`.
This is the readiness check; `get_statistics` remains the cost read.

For a composed asset, `material_compose` / `material_instance_compose` accept `compile: false` by
default and always report `compile_status` on applied success (`deferred` without a compile,
`compiled`/`failed` with one). A failed compile keeps the compose success fields (asset,
verification, undo) and reports `shader_errors` for compiler diagnostics or `compile_error` when the
compile could not be confirmed (native refusal, connection loss, timeout). Static `dry_run`
responses are unchanged and send no compile.

Material function lifecycle:

```python
material_cmd(command="create_material_function", params={"asset_path": "/Game/Functions", "name": "MF_Fresnel"})
# author the function with the normal graph commands using its asset path
material_cmd(command="add_node", params={"asset_path": "/Game/Functions/MF_Fresnel", "expression_class": "MaterialExpressionFunctionOutput"})
material_cmd(command="publish_material_function", params={"asset_path": "/Game/Functions/MF_Fresnel"})

# call it from a material
material_cmd(command="add_node", params={"asset_path": "/Game/Materials/M_Foo", "expression_class": "MaterialFunctionCall"})
material_cmd(command="set_node_property", params={"asset_path": "/Game/Materials/M_Foo", "node_id": "<call node>",
                                                   "property_name": "MaterialFunction", "value": "/Game/Functions/MF_Fresnel"})
```

`get_material_function` returns `description`, `user_exposed_caption`, `expose_to_library`,
`library_categories`, `node_count` and the `inputs`/`outputs` signature. `update_material_function`
accepts those metadata fields and does not save implicitly. `publish_material_function` runs
`UpdateMaterialFunction` and saves the package; `delete_material_function` refuses referenced
functions unless `force=true`.

Graph commands also accept a material function asset path. Reads return `asset_kind` (`material`,
`material_function`, `material_function_instance`). A material function has no virtual `MaterialResult`
node: its `FunctionInput` and `FunctionOutput` expressions are the real pins, and a function output's
input is named `A`. `auto_layout` treats function outputs as sinks. Graph writes run
`UpdateMaterialFunction`, recompiling loaded dependents once per batch; layout alone does not recompile.
A `UMaterialFunctionInstance` is read-only: reads resolve its base function, and `get_node` adds
`parameter_override` = `{name, type, value}` when the instance overrides that parameter. Writes to an
instance refuse `INVALID_OPERATION`; `set_material_input` and `include_input_state` remain material-only.

### Root input state

A root input (the `MaterialResult` pins) stores more than its connection: an output index, a channel
mask, and — for constant-capable types — an inline `use_constant`/`constant` pair. `get_material` and
`list_connections` expose that serialized state and `set_material_input` writes it. Do not inspect or
edit it through expression-node commands: root inputs live on the material, not on a node.

> Availability: these fields and `set_material_input` belong to the material input-state contract
> ([UnrealCortex #184](https://github.com/etelyatn/UnrealCortex/issues/184)) and require a plugin build
> that declares them. `core.get_operation_schema` against the connected editor is authoritative; an
> older build answers `UNKNOWN_COMMAND` for the command and omits the read fields rather than silently
> ignoring a patch.

`get_material` keeps `asset_path` and adds optional `include_input_state` (boolean, default `false`)
and `properties` (array of dotted reflected property paths). It always returns, beside the existing
fields: `effective_blend_mode` (same complete enum naming as `blend_mode`), the serialized
`can_masked_be_assumed_opaque` flag, and `warnings`. `sm6_warnings` remains its own established field.

`include_input_state=true` adds `root_inputs`, one record per available serialized root input —
including disconnected inputs — with these fields:

| Field | Meaning |
|---|---|
| `input` | Canonical property-derived name (`BaseColor`, `OpacityMask`, `CustomizedUVs0`, …) |
| `connected`, `source_node` | Current connection; `source_node` is `null` when disconnected |
| `output_index`, `mask`, `mask_r`, `mask_g`, `mask_b`, `mask_a` | Native stored output index and channel flags |
| `supports_constant` | The input type has an inline constant at all |
| `inline_constant_allowed` | Material Editor authoring policy for that input |
| `use_constant`, `constant` | Stored inline state; `null` when the type has no inline constant |

`use_constant: null` / `constant: null` is a capability statement, not a missing or unreadable field.
`supports_constant` is a type fact and `inline_constant_allowed` an editor authoring policy; neither is
a compiler-precedence claim. `constant` is never reinterpreted: scalar is a number, color is
`{r,g,b,a}`, vector3 is `{x,y,z}`, vector2 is `{x,y}`. Unsupported root inputs are absent, not invented.

`list_connections` accepts the same `include_input_state` flag and returns the identical `root_inputs`
projection beside `connections` and `count`. Edge enumeration stays connected-only: a disconnected
input appears in `root_inputs`, never as an edge.

Both extended reads are complete-or-refuse. An oversized projection returns `RESPONSE_TOO_LARGE` with
`reader_complete: false` and supported narrowing guidance (select fewer `properties`, omit
`include_input_state`, or read root state separately through `get_material`). These reads have no
`limit`/`offset` paging, and a partial `root_inputs`/`connections` array is never presented as complete.

### Writing root input state

`set_material_input` requires `asset_path` and `input`; the patch may contain any of `use_constant`,
`constant`, `output_index`, `mask`, `mask_r`, `mask_g`, `mask_b`, `mask_a`.

- At least one patch field is required. Omitted fields preserve current state; empty, `null`, or
  malformed values are refused, never treated as deletion.
- `input` matches the canonical `EMaterialProperty` names a read returns (`ShadingModel`,
  `CustomData0`, `CustomizedUVs0`, …); case, underscore and space differences are ignored
  (`custom_data_0`, `CustomizedUV0`). Accepted aliases are `ClearCoat` for canonical `CustomData0` and
  `ClearCoatRoughness` for canonical `CustomData1`; reads always report the canonical name. Any
  available serialized root input is addressable even when the material domain or blend mode leaves it
  inactive.
- The whole patch is validated and staged before any transaction or edit notification. Unknown/absent
  inputs, unknown fields, wrong types, non-finite or out-of-storage-range numbers, and invalid output
  indices refuse without changing values, other inputs, or dirty state.
- `constant`/`use_constant` require a constant-capable input; `use_constant: true` additionally
  requires `inline_constant_allowed`. Setting `use_constant: false` on a capable disabled-inline input
  is allowed.
- `output_index` requires a connected expression and a valid output on it. Changing it initializes the
  masks from that output; explicit mask fields in the same patch then override those defaults. Masks
  accept integer `0` or `1` only — other numbers are refused, not truncated.
- `use_constant: true` on a connected, allowed input is intentional state authoring, not an implicit
  disconnect. The connection stays, the read reports the resulting condition, and `warnings` may
  explain it.
- Color and vector constants are replaced as complete objects; scalar constants are plain numbers.
  There is no partial color/vector merge and no expression-object editing through this command.

The response is `asset_path`, `updated: true`, `input_state` (the read projection for that input), and
`warnings` using the same diagnostics as a read. No other input, node, or legacy blend override changes.
Root-input, property and rewire writes never save implicitly; persist with
`core_cmd(command="save_asset", ...)`.

```python
# scalar constant on a disconnected input (abridged response; no warning applies here)
material_cmd(command="set_material_input", params={
    "asset_path": "/Game/Materials/M_Simple",
    "input": "Metallic",
    "constant": 0.8,
    "use_constant": True,
})
# -> {"asset_path": "/Game/Materials/M_Simple", "updated": true,
#     "input_state": {"input": "Metallic", "connected": false,
#                     "use_constant": true, "constant": 0.8},
#     "warnings": []}

# typed constants
{"constant": {"r": 0.2, "g": 0.4, "b": 0.8, "a": 1.0}}   # color
{"constant": {"x": 0.0, "y": 1.0, "z": 0.5}}              # vector3
{"constant": {"x": 0.0, "y": 1.0}}                        # vector2
{"constant": 0.75}                                        # scalar

# select the second output of the connected texture and keep its mask
material_cmd(command="set_material_input", params={
    "asset_path": "/Game/Materials/M_Cutout",
    "input": "OpacityMask",
    "output_index": 1,
})
```

### Effective blend mode and warnings

`warnings` is response data (never UE warning logs) and never mutates the asset:

- `BLEND_MODE_MISMATCH` — authored `blend_mode` and `effective_blend_mode` disagree. The usual case is
  `bCanMaskedBeAssumedOpaque: true` on an authored Masked material: it is effectively Opaque.
- `CONNECTED_EXPRESSION_IGNORED` — a connected constant-capable input has `use_constant: true`, the
  legacy translator allows its inline constant, and the material is not using the new HLSL generator.
  The message names that legacy-translator condition instead of claiming universal precedence. The new
  translator prioritizes a valid connection, so the condition is not reported there. Root-input
  warnings include the `input` field.

Neither condition is repaired automatically on read or on an unrelated edit. Diagnose, repair
explicitly, then read again and save explicitly:

```python
# 1. diagnose the opaque override
material_cmd(command="get_material", params={"asset_path": "/Game/Materials/M_Cutout"})
# -> {"blend_mode": "Masked", "effective_blend_mode": "Opaque",
#     "can_masked_be_assumed_opaque": true,
#     "warnings": [{"code": "BLEND_MODE_MISMATCH", "message": "..."}]}

# 2. clear the override (top-level non-editable UPROPERTY authoring is preserved)
material_cmd(command="set_material_property", params={
    "asset_path": "/Game/Materials/M_Cutout",
    "property_name": "bCanMaskedBeAssumedOpaque",
    "value": False,
})

# 3. clear a legacy ignored connected constant instead, when that is the reported condition
material_cmd(command="set_material_input", params={
    "asset_path": "/Game/Materials/M_Cutout",
    "input": "OpacityMask",
    "use_constant": False,
})

# 4. confirm the warning cleared, then persist — input/property/rewire writes never save implicitly
material_cmd(command="get_material", params={"asset_path": "/Game/Materials/M_Cutout"})
core_cmd(command="save_asset", params={"asset_path": "/Game/Materials/M_Cutout"})
```

### Nested reflected properties

`set_material_property` keeps `asset_path`, `property_name`, `value`; `property_name` may now be a
dotted reflected path such as `EditorOnlyData.OpacityMask.UseConstant` or
`EditorOnlyData.OpacityMask.Constant`.

- The explicit `EditorOnlyData` prefix resolves through the material's editor-only data. The remaining
  struct/object hops must stay inside objects owned by this material through their Outer chain;
  referenced external assets refuse, and missing objects or null hops are neither created nor followed.
- Root-input leaf paths use the same validation and policy as `set_material_input`. Whole-input or
  `Expression` replacement through a generic path is refused — use `connect`/`disconnect`.
- Array indexing is not part of the path grammar. Use `set_material_input` for `CustomizedUVs0`..
  `CustomizedUVs7`; a path like `CustomizedUVs[0]` is not supported.
- Unknown or unsupported paths and failed conversions return `INVALID_FIELD` with the requested path
  and reason; any failed write preserves previous values and dirty state.

```python
material_cmd(command="get_material", params={
    "asset_path": "/Game/Materials/M_Cutout",
    "properties": ["EditorOnlyData.OpacityMask.UseConstant",
                   "EditorOnlyData.OpacityMask.Constant"],
})
# -> {"properties": {"EditorOnlyData.OpacityMask.UseConstant": false,
#                    "EditorOnlyData.OpacityMask.Constant": 1.0}, ...}

material_cmd(command="set_material_property", params={
    "asset_path": "/Game/Materials/M_Cutout",
    "property_name": "EditorOnlyData.OpacityMask.UseConstant",
    "value": False,
})
```

Selected reads key their projection under `properties` by the requested path and validate the whole
selector before returning anything — an invalid selector yields no partial projection. There is no
separate `get_material_property` command.

### Root connect and disconnect semantics

`connect` validates before the transaction, connects through the native expression input so the masks
match the selected output instead of retaining stale channels, and clears `use_constant` on that root
input. `disconnect` removes the expression, keeps `output_index: 0` and the stored constant, and
applies the Material Editor constant policy: inline constants are enabled for permitted
constant-capable inputs, `use_constant` is forced `false` for `WorldPositionOffset`, `Anisotropy`,
`PixelDepthOffset`, and `Displacement`, and nonconstant types are left without invented fields.
`Material` and `MaterialResult` are both accepted root aliases. Expression-to-expression disconnect is
not supported.

### Composites

- `material_compose` — atomic creation of a new Material with nodes and connections; success includes the `undo` block (one titled entry, asset creation not covered) and `compile_status` (`deferred` unless `compile: true`). `instances` overrides are validated by the native `set_parameters` step; entry errors fail the compose and clean up.
- `material_instance_compose` — atomic creation of a new Material Instance with parameter overrides; success includes the `undo` block (one titled entry, asset creation not covered) and `compile_status` (`deferred` unless `compile: true`). Unknown parent parameters fail the call and remove the partial instance. `verification.verified` is true only when every requested override is stored and resolves as overridden on the parent via `list_parameters`; otherwise check `warning` and `verification.unresolved`.
- `material_compose`, `material_instance_compose`, `widget_compose` and `level_compose` accept
  `dry_run: true`: a static plan (`planned`, `validation`) with no editor call, no mutation and no
  `verification` block; editor-side asset/class existence is not checked

---

## UMG (`umg_cmd`)

- **Tree:** `add_widget`, `replace_widget`, `remove_widget`, `reparent`, `get_tree`, `get_widget`, `list_widget_classes`, `duplicate_widget`, `set_widget_variable`, `rename_widget`
- **Properties:** `set_color`, `set_text`, `set_font`, `set_brush`, `set_padding`, `set_anchor`, `set_alignment`, `set_size`, `set_visibility`, `set_property`, `get_property`, `get_schema`
- **Animations:** `create_animation`, `list_animations`, `remove_animation`, `list_animation_bindings`, `ensure_animation_binding`, `set_animation_property_track`, `remove_animation_binding`
- **Migration reads (read-only):** `check_native_bindings`, `get_embedded_widget_values`, `get_embedded_widget_diff`, `get_commonui_info`
- **Live PIE widgets (read-only):** `get_live_widgets(widget_class, widgets?, include_properties?, max_instances?, wait_for_transitions?, transition_timeout?)`, `snapshot_live_widgets(…, label)`, `diff_live_widgets(label)`. Readback per instance and per named child carries `geometry` (`slate_built`, `absolute_position`/`absolute_size` in Slate screen space, `local_size` in Slate units, `render_scale` excluding layout DPI scale, `viewport_position` in PIE viewport pixels — null without a scene viewport). Per instance: `visibility`, `properties` (declared below `UUserWidget`), `transition_active`, `active_transitions`, and per named child `visibility`, `is_enabled`, `render_opacity`, `text` with `text_source` (`slate` effective / `property`), stored `style` (text color/font, image brush resource/size/tint, button state brushes, border brush; a material-instance image brush or border background also reports `brush_parameters` with its overridden scalar and vector values), `bindings`; absent names in `missing`. Active CommonUI `CommonAnimatedSwitcher` / `CommonActivatableWidgetContainerBase` transitions set `transition_active: true`; pass `wait_for_transitions: true` (`transition_timeout`, default 5s) to poll until settled or return `CONDITION_TIMEOUT`. Children are found by name, so non-variable bound widgets are included. Snapshots are `format_version` 2 and include the geometry; the diff compares it (ignoring `transition_active` / `active_transitions` for v2 compatibility). The diff re-reads with the snapshot's selectors and returns `summary` (`"<d> of <n> entries differ"`), `differences[{key, before, after}]`, `added_instances`/`removed_instances` and `complete` (false when truncated; `identical` requires it). Snapshots live in `Saved/Cortex/WidgetSnapshots/<label>.json`.
- **Timed live widget recording (PIE, deferred):** `record_live_widgets(widget_class, duration, widgets?, include_properties?, max_instances?, paths?, until?, max_transitions?)` samples the `get_live_widgets` readback every frame for `duration` seconds (`(0, 60]`) and answers once with `stopped_by` (`duration`, `condition`, `max_transitions`, `pie_ended`), `elapsed_seconds`, `sample_count`, `initial` (flattened path to value, e.g. `[0].widgets.Title.text`) and `transitions` (`time` real seconds since start, `world_time`, `frame`, `path`, `from` absent when the leaf appeared, `to` absent when it vanished). `paths` keeps only leaves under the given path prefixes (geometry changes constantly otherwise); `until={path, value}` stops on the first sample where that leaf equals the value (that sample is included; with `paths` it must fall under a prefix); `max_transitions` (default 2000) stops with `truncated=true`. The call blocks for the window and cannot run inside a batch; trigger the sequence from the game or another client while it runs. Diff two runs by path.
- **Live screen inspection and act (PIE):** `get_live_tree(player?, include_hidden?, depth?, max_nodes?, out_path?)` returns the viewport-rooted tree (root `z_order`/`layer`; per node `name`, `class`, `visibility`, effective `enabled` (a disabled ancestor disables the subtree), `focusable`, `focused`, `geometry` with `absolute_position`/`absolute_size` in Slate screen space and `viewport_position` in PIE pixels, `text` for text widgets, `ref`, `child_count` (direct children only)/`children`, `incomplete`; envelope `root_count`/`returned_roots`/`total_widgets`/`returned_widgets`/`tree_complete`/`reasons`). `out_path` writes the complete tree (up to the 5000-node cap) to a JSON file and returns the envelope without inline `roots`, plus `out_path`/`bytes`. `find_live(player?, name?, class?, text?, visible_only?, limit?)` returns `{ref, name, class, path, visibility, effective enabled, focused, geometry}` in tree order with `count`/`total`/`truncated`; `visible_only` uses effective visibility (an ancestor hides the subtree). `act(action, ref?, text?, amount?, dry_run?, player?, include_hit_path?)` supports `click`, `double_click`, `right_click`, `type`, `scroll`, `focus`, `release_held`; it refuses before input with `refused: true`/`refused_reason` (`hidden`, `not_built`, `not_hit_test_visible`, `disabled`, `zero_size`, `offscreen`, `not_in_viewport`, `occluded`, `not_focusable`, `focus_failed`, `not_text_entry`, `text_not_consumed`), naming the blocking ancestor or occluder in `refused_by`/`refused_detail`; hidden/disabled ancestors are classified before the hit test, not reported as occlusion. Pointer actions answer deferred and are not allowed in `core.batch_query` unless the target is refused first; only one may await release, so a second is `INVALID_OPERATION` (`release_held` is the escape). `dry_run` runs the same refusal and type/focusability validation without sending; `release_held` with `dry_run` reports `held_count` and releases nothing. `hit_path` is omitted by default; `include_hit_path: true` returns the complete Slate hit path (window root to leaf) whenever the hit test ran. `handler` is the deepest UWidget on the hit path; `refused_by` names the blocker for `hidden`/`disabled`/`occluded` refusals whether or not `include_hit_path` is set. Popups in separate Slate windows (combo dropdowns, menus, tooltips) are not part of this viewport surface. Refs are stable until the widget is destroyed; re-query on `WIDGET_REF_STALE`.

`set_property` requires `value` (absent is refused with `INVALID_FIELD`) and accepts only its declared
parameters. Every JSON property write — this command, `blueprint.set_class_defaults`/
`set_component_defaults`, `level.set_actor_property`/`set_component_property`, material parameters — is
type-checked before it is written and returns serializer `warnings`: a JSON value of the wrong type for
the target property (a number into a bool/string, a non-numeric string into an integer, an out-of-range
integer, an undeclared numeric enum value) is refused instead of written, and an array or map write
applies all-or-nothing. `get_property` bounds an instanced object graph: a cycle or a depth beyond the
serializer policy is emitted as an object path string, so a slot read such as `property_path: "Slot"`
terminates.

`get_widget` returns `render_transform`, `slot_type` (e.g. `"CanvasPanelSlot"`, `""` for the root), `slot`, and `non_default_properties` (editable properties differing from CDO defaults, with `bOverride_*`-gated fields such as `USizeBox` `WidthOverride`/`HeightOverride` included only when overridden). For every non-root widget `slot` is an object that always carries `type` (the slot class name) plus the typed layout summary (details vary by slot type) — never `null`, including slot classes without a summary such as ScrollBox or SizeBox. Slots that declare them also report `horizontal_alignment`, `vertical_alignment` and `size`. The root has `slot: null`.

`add_widget` accepts an optional `slot` object of the parent slot class's editable `UPROPERTY` names (`Padding`, `HorizontalAlignment`, `VerticalAlignment`, `Size`, `LayoutData`, `ZOrder`, `bAutoSize`, ...); enum strings accept the declared name (`HAlign_Fill`) or its suffix (`Fill`). The whole map is validated before the widget is constructed, so a refused map leaves no widget behind. `remove_widget` reports `parent`, `slot_index`, `slot` and `slot_properties` (the same map `add_widget.slot` accepts; null for the root).

`replace_widget(asset_path, widget_name, widget_class, keep_variable?)` replaces one leaf widget in place. It keeps the existing `UPanelSlot` object, so the index and every layout property (padding, alignment, size rule, canvas anchors/offsets/z-order, and future slot properties) survive, and the replacement inherits the old widget's exact name. `keep_variable` defaults to the old widget's flag and only changes the Blueprint variable flag (the compiler identity entry stays). A widget with panel children or named-slot content is refused instead of silently losing the subtree. Rename after the replacement with `rename_widget`, which owns graph/property/animation reference rewriting.

`get_tree` is a bounded read. `depth` (root is level 0; present values must be strict integers `>= 0`)
and `max_nodes` (widgets emitted, root included; strict integer `>= 1`) cap the traversal; both are
absent ⇒ unlimited. `names_only=true` keeps hierarchy/name/child counts and drops class identity.
The response reports exact asset-wide `total_widgets` (never reduced by the budget),
`returned_widgets`, `tree_complete` (`!(depth cut || node cut)`) and a `reasons` array — one entry per
cut reason. `tree_complete` and `returned_widgets` are the authoritative completeness signals; a branch
stopped by either budget keeps its real `child_count` and is marked `incomplete: true` rather than
pretending to be a leaf, and a true leaf omits `child_count`/`children` entirely (leaf nodes no longer
carry `children: []`). `out_path` writes the complete tree document to that file and returns only
`asset_path`, `out_path`, `total_widgets`, `returned_widgets`, `tree_complete` and `bytes`; it is the
route for a tree that does not fit inline. With `include_property_bindings=true` the combined payload is
measured as the condensed model-facing JSON: over the module ceiling the command returns a refusal
envelope (`_error="RESPONSE_TOO_LARGE"`, `reader_complete=false`, `asset_path`, `total_widgets`,
`returned_widgets`, `max_response_chars`, `hint` naming `out_path`) with no `root`. There is no
pagination: pass `out_path` for the complete tree, or re-request with a smaller `depth`/`max_nodes` or
`names_only=true`.

Every non-`names_only` `get_tree` node also carries `is_variable`, `non_default_properties` when non-empty (excluding suppressed `bOverride_*` toggles), and, when the widget has a slot, `slot` (`type` plus the same typed layout summary `get_widget` builds; omitted for the root). Every inline `get_tree` response is bounded by the module's response ceiling (`RESPONSE_TOO_LARGE` when exceeded). Nodes are larger than before, so fewer of them fit one response and trees that used to be read inline can now return `RESPONSE_TOO_LARGE`: pass `out_path` for the complete tree, or read the hierarchy with `names_only=true` and `depth`/`max_nodes`, then fetch detail with `get_widget`.

`rename_widget(asset_path, widget_name, new_name, expected_fingerprint, scope?, dry_run?, expected_dependent_fingerprints?)` is a guarded Designer-widget rename with structural/skeleton refresh; it never compiles or saves (compile and save explicitly). `new_name` is used literally — no sanitizing, and case-only renames are refused. The default `scope="asset"` keeps the single-asset contract. `scope="dependents"` also renames the member references in child Blueprints and in Blueprints that reference the owner (discovered through the Asset Registry; unloaded assets are loaded). It is dry-run-first: `dry_run` defaults to `true` and returns the plan — `assets[]` with `asset_path`, `role` (`owner`|`child`|`referencer`), `fingerprint` and `references[]`, plus `conflicts[]` (a child anywhere below the owner that already declares `new_name` as a widget, member variable, component variable, timeline or function graph refuses the plan with `INVALID_OPERATION` before anything is dirtied — the engine would otherwise silently rename such a function graph, timeline or component variable in the child). To apply, send `dry_run=false` with the owner `expected_fingerprint` and `expected_dependent_fingerprints`, an object keyed by `asset_path` whose key set equals the plan's modified dependents exactly, each value being that dependent's plan fingerprint. Missing, extra or stale entries refuse with `STALE_PRECONDITION` before any mutation. A modified dependent that is blocked by the mutation guard refuses with `INVALID_OPERATION` naming the asset, before the transaction opens. References to UIComponent members the engine renames with the widget are scanned too. The apply is one transaction; if a reference to the old name survives the post-rename re-scan (or a dependent the plan listed without references was changed) the request fails and is really rolled back — the transaction is closed and undone, then the owner and every planned dependent are verified against their pre-request content and fingerprint, and original dirty flags are restored only for assets that verify. The error `details` report `rollback_status` (`restored`|`unverified`), `restored[]`, `blocked[]` (assets that could not be verified and are now blocked for further mutation), `remaining_references[]` and `unexpected_changes[]`. Inside a batch the request cannot undo the batch's transaction: it reports `rollback_status: "unverified"` and blocks every asset that is not provably unchanged. Dependents without references are not part of `expected_dependent_fingerprints`; the engine may mark one modified, which is reverted and re-verified. Touched packages are left dirty — save them explicitly. Renaming away from a name that satisfies a required `BindWidget` property of the native parent chain refuses with `INVALID_OPERATION` naming the property (for an optional binding it succeeds and the result has `unbinds_optional_bindwidget: true`). Renaming onto a compatible inherited `BindWidget` name is allowed; an incompatible type refuses.

`rename_widget` also reports the Designer display label, because the engine rename replaces any custom hierarchy label with the new widget name: `display_label_before`, `display_label_after` and `display_label_changed` (a same-name rename leaves the label unchanged; a `scope: "dependents"` dry run reports the predicted label).

`check_native_bindings(asset_path, native_class?)` compares the `BindWidget`/`BindWidgetAnim` members of a native `UserWidget` base (default: the Blueprint's parent class; pass `native_class` to check a prospective base before reparenting) against the Widget Blueprint. It returns `native_class`, a flat `bindings` array sorted by `kind` (`widget`|`animation`) then `name` — each record has `kind`, `name`, `optional`, `status`, `expected_class` and, where relevant, `actual_class` and `name_suggestion` — plus `counts` per status and `has_errors`. `status` is `matched`, `type_mismatch` (right name, incompatible class), `missing` (required, absent), `optional_missing`, or `not_transient` (a `BindWidgetAnim` without `Transient`, a compiler error). Names match case-sensitively; `name_suggestion` appears only for `missing`/`optional_missing`. A binding the compiler satisfies with the parent Widget Blueprint's same-named, compatible widget is `matched` for a child Widget Blueprint. Every record also has `referenced_by_graphs` (variable nodes in the checked Blueprint's own graphs that read or write that member; child Blueprints' graphs are not counted) and `blueprint_visible` (the native property is `BlueprintVisible`/`BlueprintReadOnly`/`BlueprintReadWrite`); a member that graphs reference while `blueprint_visible` is `false` is the reparent compile error "X is not blueprint visible" and is counted in `counts.not_blueprint_visible`. `has_errors` is true for any `missing`, `type_mismatch`, `not_transient` or not-blueprint-visible referenced member. It only reports — nothing is fixed.

`get_embedded_widget_values(asset_path, widget_name?)` reads the per-instance values of embedded `UserWidget`s (all of them, or the one named): every editable (`CPF_Edit`) property declared below `UUserWidget` (Blueprint or native, so a variable moved to a native base stays visible), including defaults-only (`EditDefaultsOnly`) properties. Each record has `property`, `declared_in`, `type`, `value`, `is_override` (differs from the class default) and `instance_editable` (`false` for a defaults-only property that cannot be set per instance); results are sorted by widget then property so they can be diffed before/after a move and after save/reload.

`get_embedded_widget_diff(asset_path)` is the stale-template check after changing a class default or reparenting: for the outer Widget Blueprint, every embedded `UserWidget` (`widgets[]`: `widget_name`, `class`, `widget_blueprint`, `difference_count`, `differences[]`) with the properties whose template value differs from its class default (`property`, `declared_in`, `type`, `instance_value`, `class_default_value`, `instance_editable`); widgets without differences appear with an empty array. It covers the same property set as `get_embedded_widget_values`, defaults-only native properties included, and reports `widget_count` and `difference_count`.

`get_commonui_info(asset_path)` reads CommonUI data for a Widget Blueprint (`commonui_bases`, `activatable` settings, implemented `overrides`, `buttons`, text/border styles, de-duplicated `style_assets`) or, for a CommonUI style Blueprint, `asset_kind: "style"`, `style_kind` and the referenced styles. When the CommonUI plugin is not loaded it returns `commonui_available: false` without an error — treat that as "no CommonUI data", not a failure.

`list_animation_bindings` returns canonical `FWidgetAnimationBinding` records, possessables, tracks, channels, and a version-2 content-guard `fingerprint`. Omit `animation_name` for a compact all-animations index instead: `animation_count`, `animations` (`animation_name`, `umg_binding_count`, `movie_scene_binding_count`, `track_count`, `has_movie_scene`, sorted target `widgets`) and `pagination` over the animation list. `include_track_content` and `expected_fingerprint` require a named animation and are refused otherwise. Add `include_track_content: true` to include each supported float/color track's `property_path`, `type`, canonical evaluation state and sections/channels with per-channel `{frame_number, time_seconds, value, interpolation}`. A detailed page that exceeds the response ceiling returns `_error: "RESPONSE_TOO_LARGE"` with `reader_complete: false` and summary counts instead of a partial page; `pagination.is_complete` independently reports whether every binding was returned. `remove_animation_binding` surgically removes a single binding record by selector (`{widget_name, slot_widget_name, binding_guid, is_root_widget}`) using optimistic locking (`expected_fingerprint`), defaulting to `dry_run=true` and `save=false`. Shared MovieScene possessables and tracks are preserved. Renaming a Designer widget propagates its binding `WidgetName` and possessable name; a stale `expected_fingerprint` refuses with `STALE_PRECONDITION` and the current fingerprint, without mutation.

**Guarded animation authoring:** `ensure_animation_binding` creates or resolves the ordinary Designer-widget binding for `widget_name` (the flag stays `is_root_widget: false`; root-user-widget, slot and dynamic bindings are refused). `set_animation_property_track` creates, replaces or clears exactly one `float`, `FLinearColor` or `FSlateColor` property track on an existing binding, addressed by `selector`, `property_path` and a `track` object (`type` plus half-open `sections` with `time_seconds`/`value`/`interpolation` keys). Both color properties use `type: "color"` with linear RGBA keys. A section optionally accepts `completion_mode: "RestoreState"` (default) or `"KeepState"`; completion state is fingerprinted. `track: null` clears one property track while retaining the binding. Both commands require the full content-guard `fingerprint` from `list_animation_bindings` as `expected_fingerprint`, reject any supplied cursor/limit/offset field, default `dry_run` to `true`, and never compile or save. Limits: ordinary Designer widgets, at most 8 sections and 64 logical keys per track, and a 32,000-character prospective response budget. See `resources/umg-patterns.md` for the full workflow.

`set_widget_variable` changes the designer-variable flag on an existing Widget Blueprint. Inspect the current widget tree first and pass its current `expected_fingerprint`. Invoke it as `umg.set_widget_variable` through `umg_cmd`.

**Designer property bindings:** opt in with `include_property_bindings=true` on
`get_widget` (widget scope) or `get_tree` (asset scope, including orphan targets).
`property_binding_state` includes complete serialized source identities, reader
completeness and an asset-level fingerprint. `set_property_binding` requires asset,
widget, target `property_name`, explicit `binding` and `expected_fingerprint`.
An object creates/replaces a compatible property path or pure function; explicit null
clears. Omitted/empty values refuse; duplicate targets and stale guards are non-destructive.
No implicit compile/save/reload and no pagination fields. This uses existing `umg_cmd`,
not a new MCP tool, and does not change literal `set_property` or animation bindings.

### Composite

- `widget_compose` — atomic creation of a new UMG Widget Blueprint with an initial widget hierarchy; success includes the `undo` block (one titled entry, asset creation not covered); a
  `padding` dict in a widget spec is applied as the nested `padding` object on `umg.set_padding`;
  `dry_run: true` returns the static create/widgets/animations plan without editing the asset

---

## Niagara (`niagara_cmd`)

`niagara_cmd` inspects and authors Niagara systems. Commands: `list_systems`, `get_system`,
`get_emitter`, `get_compile_state`, `list_component_vars`, `create_system`, `add_emitter`,
`add_module`, `set_module_input`, `set_user_parameter`, `compile`, `set_component_var`.
Reads never request a compile. Structural writes go through Niagara's external-edit
utilities and ask for a compile that the engine may coalesce while another is outstanding;
run `compile {wait:true}` after a batch. `add_emitter`, `add_module`, `set_module_input` and
`set_user_parameter` require the `fingerprint` from a read as `expected_fingerprint` and
support `dry_run`; `create_system` saves by default and has neither; `set_component_var`
targets an actor. `compile` defaults `wait:true` with a `timeout_seconds` budget (default
60, max 600). See `skills/cortex-niagara/SKILL.md` and `resources/niagara-development.md`.

## Animation (`anim_cmd`)

- **Inspection:** `list_assets`, `get_sequence_info`, `get_montage_info`, `get_skeleton_info`, `get_animbp_info` (state machines, states, conduits, transitions with `graph_guid`; opt-in `include`: `bindings`, `node_functions`, `property_access`, `lifecycle`, `notify_handlers`, `nodes`; limits `state_machine_limit`, `state_limit`, `conduit_limit`, `transition_limit`, `binding_limit` default 200 max 1000)
- **PIE runtime pose:** `sample_runtime_pose` samples bone transforms of a running PIE skeletal mesh over game time (see below)
- **Guarded authoring:** named notifies, float curves, montage sections, skeleton sockets, object notifies, and notify states.
- Object notify selectors use `{ index, class_path, time }`; notify-state selectors also include `duration`.
- Every mutation requires `expected_fingerprint`, supports `dry_run`, and defaults `save` to `false`. Only live capabilities advertise authoring families in `core.capabilities {domain:"anim"}` notes; later-stage animation systems remain unavailable. The one AnimBP mutation is `rebind_function` (see below); `anim_cmd` commands are live-capability only and absent from the fallback metadata.

---

## Level (`level_cmd`)

- **Actors:** `spawn_actor`, `delete_actor`, `duplicate_actor`, `rename_actor`, `get_actor`, `set_transform`, `set_actor_property`, `get_actor_property`, `list_actors`, `find_actors`, `get_bounds`, `get_mesh_info`, `select_actors`, `get_selection`
- **Queries:** `list_actors(class?, tags?, folder?, recursive?, region?, limit?, offset?)` filters the level and echoes the applied `folder`/`recursive` when a folder filter is present. `find_actors(pattern, include_components?)` matches labels and internal names with wildcard matching (`*` any run, `?` one character, case-insensitive); a pattern without wildcards is substring-matched, punctuation is literal (not regex), and the response reports `matched_by` plus, on zero matches, a `hint` and — when a literal substring would match — a `suggested_pattern`. Folder filters on `list_actors`/`get_bounds` include subfolders by default; `recursive: false` matches only the exact folder on case-insensitive folder components (`Bench` matches `Bench/Batch`, not `Benchmark`).
- **Bounds:** `get_bounds(class?, tags?, folder?, recursive?, region?, include_actors?)` unions each matched actor's world-space component bounds (`min`/`max` corners, `center`, half-size `extent`), not actor origins. Non-colliding components and per-class `GetComponentsBoundingBox` overrides are honored; an actor with no primitive component counts as a point at its location. `include_actors: true` adds `actors: [{name, label, class, min, max, extent}]`; narrow the filter because the MCP response layer may truncate a broad array (`_truncated`). `region` is matched against actor origins with a declared box/sphere shape (numeric 3-element arrays); a malformed region is `INVALID_VALUE`.
- **Placement metadata:** `get_actor`, `set_transform` and the `spawn_actor` reply carry world-space `bounds {min,max,center,extent}` (same component-bounds semantics as `get_bounds`) and `pivot` (world transform origin, equal to `location`); `bounds.center - pivot` is the geometric offset. `spawn_actor(..., anchor)` places the geometry at `location`: `pivot` (default), `center`, `bottom_center`, or `top_center`; an unknown value is `INVALID_VALUE` and spawns nothing, and rotated actors anchor on the world AABB. `level_compose` spawn ops forward `anchor`.
- **Object paths:** `list_actors`, `find_actors`, `select_actors`, `get_selection`, `spawn_actor` and `duplicate_actor` carry `object_path` on the actor; `get_actor`, `set_transform`, `list_components` and `find_actors {include_components: true}` carry it on each returned `components[]` entry. Pass it directly to `object_cmd` (`describe` / `get` / `set`) to read or write reflected properties.
- **Mesh read:** `get_mesh_info(mesh)` returns a static mesh asset's pivot-relative `local_bounds {min,max,center,extent}` and `material_slots [{index, slot_name, material}]` without an actor or `editor.run_python`; a missing package is `ASSET_NOT_FOUND`, a loaded non-mesh asset is `INVALID_VALUE` with its class.
- **Batched writes:** `delete_actor`, `duplicate_actor`, `rename_actor`, `set_component_property`, `attach_actor`, `detach_actor`, `set_tags` and `set_folder` accept `items: [{...}]`. Each item names its actor with `target` or the flat `actor` key; conflicting values are `INVALID_FIELD`. `core.get_operation_schema` publishes the per-item fields as `items.item_schema`, and the flat `actor` param is documented as optional next to `items`.
- **PIE world:** every actor command above except `select_actors`/`get_selection`, plus the component, organization, and `get_info` commands, accepts `world: "editor" | "pie"` (default `editor`). `"pie"` resolves `GEditor->PlayWorld` and returns `PIE_NOT_ACTIVE` without a session; an unknown value is `INVALID_VALUE`. Batched forms apply a top-level `world` to each item unless the item sets its own; a malformed top-level batch `world` is `INVALID_VALUE` before any item runs. `duplicate_actor` refuses `world: "pie"` with `INVALID_OPERATION` in both forms (the batch fails at preflight). `set_pie_view(location, rotation, fov?)` spawns or reuses a transient PIE camera and sets the player view target; `fov` defaults to 90 and must be between 0 and 180.
- **Instance export:** `export_class_instances(class, maps, out_path, changed_only?)` writes every placed instance of an actor class (subclasses included) from saved maps without opening them (changed properties vs the class default, or all editable ones with `changed_only=false`, plus the archetype value; read-only/`EditConst` properties such as component references are excluded and instanced subobjects compare by content) and returns `out_path` and `totals`; World Partition maps are refused, other maps with external actor packages are read; only the persistent level is read (pass a streaming sublevel explicitly); packages a map pulls in stay loaded; synchronous (router window 1800 s)
- **Components:** `list_components`, `add_component`, `remove_component`, `get_component_property`, `set_component_property`
- **Discovery:** `list_actor_classes`, `list_component_classes`, `describe_class`
- **Organization:** `attach_actor`, `detach_actor`, `set_tags`, `set_folder`, `group_actors`, `ungroup_actors`
- **Level management:** `get_info`, `list_sublevels`, `load_sublevel`, `unload_sublevel`, `set_sublevel_visibility`, `list_data_layers`, `set_data_layer`, `save_level`, `save_all`
- **Level assets:** `create_level`, `open_level`, `duplicate_level`, `rename_level`, `delete_level`. `open_level` accepts the canonical `path` or its alias `asset_path`; supplying both with different values is `INVALID_FIELD`

`spawn_actor`, `duplicate_actor` and `set_transform` refuse a malformed transform: a present
`location`/`rotation`/`scale` that is not a 3-number array (a string or object counts as malformed,
not absent) is `INVALID_VALUE`, and no part of the request is applied.

`list_components` gained `include_properties` (boolean, default `false`). Only with `true` does each
component carry `properties` (at most the first 20 admitted `CPF_Edit|CPF_BlueprintVisible` values),
`total_property_count`, `returned_property_count` (≤ 20) and `properties_complete` (`total == returned`).
The four property keys are absent because they were not requested — never because a component has no
properties, which `properties_complete` distinguishes from a truncated page.

`set_actor_property` / `get_actor_property` accept `Component.Property` paths. The component part is
an instance name from `list_components` (for example `LightComponent0`) or an unambiguous component
class name (`PointLightComponent`, optionally `UPointLightComponent`). `get_component_property` /
`set_component_property` take the same identifier in `component` and a flat property name in
`property`. An instance name wins over a class match; two or more components of the same class
refuse with `AMBIGUOUS_COMPONENT` and `candidates`. `remove_component` still requires an exact
instance name, and `describe_class` lists the full property set for a component class.

### Composite

- `level_compose` — atomic placement of multiple actors with transforms in a single batch; success includes the `undo` block (one titled entry; no asset is created, actor edits revert)

---

## StateTree (`statetree_cmd`)

- **Assets:** `list_assets`, `create_asset`, `duplicate_asset`, `delete_asset`
- **Inspection:** `dump_tree`, `get_state`, `check_structure`, `get_node_bindings` (UE 5.8+)
- **Validation/Compile:** `validate_asset`, `compile`
- **States:** `add_state`, `remove_state`, `rename_state`, `move_state`, `set_state_properties`
- **Transitions:** `add_transition`, `remove_transition`, `set_transition_properties`
- **Node authoring:** `add_node`, `move_node`, `remove_node` (UE 5.8+)
- **Node values:** `set_node_properties` (value-only instance data; dry run, optional compile/save)
- **Node migration:** `replace_node` (UE 5.8+), `get_runtime_state` (PIE)

Mutating commands require `expected_fingerprint` for existing assets. Use `dump_tree`, `check_structure` or `get_node_bindings` to get the current fingerprint before mutation, and always pass back a fingerprint a StateTree command returned: it now carries `editor_content_hash`, and a token without it is refused with `STALE_PRECONDITION`. `validate_asset` and `compile` can dirty assets, so do not call them during read-only review.

- `get_node_bindings {asset_path, node_id? | state_id?/state_path?, direction? (target|source|both), limit? (default 50, max 200), offset?}`: read-only per-node stored bindings. Per node `node_id`, `slot`, `node_type` (`kind: struct|blueprint_class`, `is_blueprint`), `as_target[]`/`as_source[]`; per binding `binding_index`, `direction`, `implicit_context`, `is_function_binding`, `source`/`target` = `{struct_id, owner, path, resolved, segments[{name, array_index, property_guid}]}`. `property_guid` is null for native types. Returns `whole_tree_binding_count`. `NOT_AVAILABLE` below UE 5.8. The page is native-owned and complete-or-refuse: a page over the 40,000-character MCP budget (a node with many bindings, or `limit` 200 on a large tree) returns `RESPONSE_TOO_LARGE` with `_native_page_omitted:true` and no rows or continuation; re-request with a smaller `limit` (or one `node_id`/`state_path`) and page with `offset`. A Python `cursor` is refused.
- `add_node {asset_path, slot, class, expected_fingerprint, state_id?/state_path?, transition_id?, index?, name?, dry_run?, compile?, save?}`: `slot` is `task|single_task|enter_condition|consideration|transition_condition|global_task|evaluator`; `class` is a native node struct path or a class deriving the slot's StateTree Blueprint base (`..._C`). Returns `node_id`, `node_type`, placement, `compile_status`, `validation`, `fingerprint`.
- `move_node {asset_path, node_id, expected_fingerprint, index?, new_slot?, new_state_id?/new_state_path?, new_transition_id?, compile?, save?}`: reorder or move to a compatible slot/owner; keeps ID and bindings, refuses a move that breaks a binding.
- `remove_node {asset_path, node_id, expected_fingerprint, dry_run?, compile?, save?}`: deletes the node and the bindings touching it, reported in `removed_bindings`. Failures on all three roll back (`failed_phase`, `rollback_status`, `recovery_compile`, `asset_blocked`).
- `set_node_properties {asset_path, node_id, properties, dry_run? (default false), compile? (default false), save? (default false), expected_fingerprint}`: value-only edits of one node's stored instance data. Keeps the node, its type and every binding; dry run stages without mutating; every requested property is staged before any write and one refusal names all failures in `failures[]`; a compile/save/readback failure restores the old values (`rollback_status`, `recovery_compile`, `content_restored`). Nested struct members and arrays/maps of safe values are accepted; indexed paths, object/class/interface/weak/lazy/soft-object/delegate/field-path values, sets, static arrays and instanced structs/property bags are refused; leaves need `CPF_Edit` without `EditConst|Transient|Deprecated|DisableEditOnInstance`. A struct leaf is replaced whole (omitted members reset to defaults).
- `replace_node {asset_path, expected_fingerprint, node_id | blueprint_class, new_node_struct | new_node_class, property_map?, acknowledged_losses?, dry_run? (default false), compile? (default true), save? (default false)}`: swaps a Blueprint task/condition/evaluator/consideration for a native one **in place, keeping the editor node ID so every binding survives**. It swaps data and bindings, never logic: the native type must already implement the behavior. Always run `dry_run: true` first and read `property_plan`, `bindings.remapped`, `bindings.unresolved`, `required_acknowledgment`, `blueprint_only_members`. Refusals (nothing changed): `POTENTIAL_DATA_LOSS` (echo `required_acknowledgment` in `acknowledged_losses`), `TYPE_MISMATCH`, `PROPERTY_NOT_FOUND`, `VERIFICATION_FAILED` (a binding would not resolve: never dropped), `INVALID_FIELD`, `NODE_NOT_FOUND`, `STALE_PRECONDITION`, `INVALID_OPERATION` (quarantined asset), `NOT_AVAILABLE` below UE 5.8. A failure after the first edit restores a captured journal, runs one recovery compile and verifies content; the error carries `rollback_status`, `recovery_compile`, `content_restored`, `asset_blocked`. An unverifiable restore quarantines the asset until the editor restarts. Router window 1800 s. An applied result (`dry_run:false`) is never replaced by `RESPONSE_TOO_LARGE`: when it exceeds the MCP budget the outcome (`replaced`, `saved`, `compile_status`, `error_count`, `fingerprint`, `bindings.before_count/after_count`) is kept and oversized plan detail is dropped with counts (`bindings.remapped_count`, `property_plan_count`, ...), `reader_complete:false` and `_outcome_detail_omitted`; read the resulting bindings with `get_node_bindings`.
- `get_runtime_state {asset_path?, actor?}`: components of the running PIE world (`actor`, `component`, `state_tree`, `is_running`, `run_status`, `active_states`, `active_states_available`); `PIE_NOT_ACTIVE` without PIE. Router window 1800 s.

### Composite

- `statetree_compose` — create or update one StateTree from declarative `states`, `transitions`, `nodes`, `bindings`, `removals` and `node_removals` (plus explicit `operations`), with aliases for new nodes and transitions, preflight before any write (`dry_run` stops there), fingerprint threading, optional validation, compile and save, and create-mode cleanup on failure. Update mode reports `committed_steps` instead of rolling back.

Current boundary: StateTree support covers structure, node add/move/remove, value-only node instance edits (`set_node_properties`) and Blueprint-to-native node replacement (`replace_node`). It does not edit parameter bags or create output or property-function bindings.

---

## Animation (`anim_cmd`)

- **Assets:** `list_assets`
- **Inspection:** `get_sequence_info`, `get_montage_info`, `get_skeleton_info`, `get_animbp_info`, `sample_runtime_pose` (PIE)
- **AnimBP function retarget:** `rebind_function`
- **Named notifies:** `add_named_notify`, `update_named_notify`, `remove_named_notify`
- **Float curves:** `add_curve`, `set_curve_keys`, `remove_curve`
- **Montage sections:** `add_montage_section`, `update_montage_section`, `remove_montage_section`
- **Skeleton sockets:** `add_socket`, `set_socket_transform`, `remove_socket`
- **Object notifies:** `add_notify`, `update_notify`, `remove_notify`
- **Notify states:** `add_notify_state`, `update_notify_state`, `remove_notify_state`

Every mutating command requires the shared Cortex `expected_fingerprint`, supports
`dry_run`, and defaults `save` to `false`. Inspect the matching asset first, then pass its
`fingerprint` as `expected_fingerprint`. Use an authoring family only when live capabilities
advertise that complete family in the `core.capabilities {domain:"anim"}` notes.

Current boundary: Animation authoring covers sequence skeleton named/object notifies, notify
states, editable float curves, montage sections, and skeleton sockets, plus `rebind_function` for
AnimBP function references. Other AnimBP authoring,
blendspaces, retargeting, runtime preview, Sequencer, and Control Rig are out of scope. The anim domain has
no save command; use a mutation's `save=true` option, or `core.save_asset` where appropriate.

`rebind_function {asset_path, from, to, expected_fingerprint, dry_run? (default true), compile? (default true), save? (default false)}` retargets a Blueprint function to a function the Blueprint or its parents declare, in anim-node function bindings and the three function slots (`initial_update`, `become_relevant`, `update`); K2 call nodes are never touched (`unmodified_references`). Dry run first: `would_retarget[]`, `unmodified_references[]` (`reason:"different_owner"` for a same-named function of another class). Pass `expected_fingerprint` from `get_animbp_info`. Rebind **while the old function still exists**, then retire it with the guarded `blueprint_cmd remove_graph` (`dry_run:true` preview first); `remove_variable` handles variables only. On failure after the first edit the captured journal is restored with one recovery compile (`rollback_status`, `recovery_compile`, `content_restored`); an unverifiable restore returns `VERIFICATION_FAILED` and blocks the asset path until the editor restarts. Variables are not covered: use `blueprint_cmd adopt_native_member`, which retargets anim-node bindings and property-access nodes. Router window 1800 s.

`get_animbp_info` `include` reports (opt-in): `bindings` (flat `bindings[]` with `property_name`, `type`, `path`, `root_declared_in` = `blueprint|native|struct|unresolved`, `resolved`, `is_promotion`; nodes whose storage cannot be read are listed in `unsupported_binding_nodes`), `node_functions` (the three slots with `declared_in`), `property_access` (property-access nodes), `lifecycle` (update hooks with `thread_safe`, `native_equivalent`, `non_thread_safe_calls`, `uses_multithreaded_update`), `notify_handlers` (`AnimNotify_*` handlers with `native_declares`, `native_signature_compatible`, `conflict`; mapping and readiness only: guarded removal of an ordinary editor-created `AnimNotify_*` event entry is currently unavailable, since `retire_entries` refuses non-override events and `prune_island` keeps the entry — open request `docs/requests/graph/2026-11-05-graph-policy-driven-reviewed-removal-node-families.md`), `nodes` (per anim node: `node_id` for `graph_cmd get_node_settings`, `node_struct`, `inputs[]` with `source` = `bound|linked|unconnected` (`linked_to[]`, or the constant `default_value`), and the compiler's fast-path verdict `blueprint_usage` = `does_not_use_blueprint|uses_blueprint|no_properties|not_compiled|unreachable` with `fast_path` true/false/null; `not_compiled` means compile first, `unreachable` means the node feeds no output pose and never runs). Unknown entries are `INVALID_FIELD`. Read nested graphs with `graph_cmd get_subgraph` and the `graph_guid` printed here.

`sample_runtime_pose {actor | actor_class, mesh_component?, bones, space? (local|component|delta_from_ref, default local), sample_count? (1-300, default 10), interval_seconds? (game seconds 0-60, default 0.1), properties? (anim-instance members), timeout_seconds? (real time 1-1800, default 60)}` needs running PIE (`PIE_NOT_ACTIVE`). Samples are spaced in **game** time, so `editor_cmd set_time_dilation {factor:0.05}` slows them with the game to catch a blend mid-way. Response: `completed`, `stop_reason` (`completed|timeout|target_destroyed`, samples taken are kept) and `samples[]` with `game_time`, `time_dilation`, `recently_rendered`, `bones` keyed by name (`translation`, `rotation`, `scale`; `delta_from_ref` adds `angle_degrees` from the reference pose) and `properties`. `actor_class` must match one actor (`AMBIGUOUS_ACTOR` lists `candidates`). Router window `timeout_seconds` + 30 s.

---

## Editor (`editor_cmd`)

- **PIE lifecycle:** `start_pie` (`mode`: `selected_viewport`, the default, plays inside the active level viewport; `new_window` opens a floating PIE window; any other value is `INVALID_FIELD` naming both and changes no PIE state; there is no map override or player-spawn parameter), `stop_pie`, `get_pie_state`, `pause_pie`, `resume_pie`, `restart_pie` (same `mode`). `start_pie`/`restart_pie` also take `disable_blueprint_breakpoints` (boolean, default false): it disables every enabled Blueprint breakpoint right before the play session is requested (after every refusal), persisted in the user's editor settings
- **Viewport:** `get_viewport_info` (`target`: `auto` default — the PIE viewport while PIE plays, else the editor —, `editor`, or `pie`; the reply names `source` and `pie_active`, and PIE adds the viewport's pixel resolution, its `viewport_origin` in screen space and the player camera), `capture_screenshot`, `set_viewport_camera`, `focus_actor`, `set_viewport_mode`
- **Editor UI capture:** `capture_editor_panel(asset_path?, panel?, output_path?)` renders an Editor panel to PNG (asset editor, Details panel, graph, or a whole window)
- **Blueprint breakpoints** (saved per user and restored on load, so one left in an earlier session stops an automated PIE run; the game thread then sits in the Blueprint debugger and every call fails with `BLUEPRINT_BREAKPOINT_HIT` instead of timing out): `list_blueprint_breakpoints` (no params; read-only pre-flight — every persisted breakpoint with `node_path`, `enabled`, `loaded`, plus `paused`/`paused_at` and `break_on_exceptions`; works for breakpoints of Blueprints that are not loaded), `set_blueprint_breakpoints_enabled(enabled, node_paths?)` (JSON boolean; replies `changed_node_paths` — pass them back with `enabled: true` to restore exactly what was disabled), `resume_blueprint_debugger(disable_breakpoints? default true)` (the engine's Continue action; `INVALID_OPERATION` when not paused). These three, `ping`, `get_status`, `get_capabilities` and `client_hello` answer while the editor is paused; every other command is refused with `details.dispatched: false` (it did not run, safe to retry after the resume). `details.dispatched: true` means the command was already running: it is not cancelled, only its reply is dropped, so check the editor state before retrying it. A Blueprint loaded from disk arms its breakpoints only after it is compiled in the session; break-on-exception stops are not breakpoints and can pause again.
- **Utilities:** `get_editor_state` (also `blueprint_breakpoints` `{count, enabled_count}`), `get_recent_logs`, `execute_console_command`, `set_time_dilation`, `get_world_info`, `capture_stats`
- **Performance captures:** `get_frame_timing` (120 frames in PIE), `capture_gpu`, `csv_profile`, `memory`, `trace_start` / `trace_stop` (design/impl: `Plugins/UnrealCortex/docs/plans/2026-12-18-issue448-perf-captures-{design,impl}.md`)
- **Blueprint editor:** `focus_node(asset_path, node_id, graph_name?, graph_guid?)` opens the Blueprint editor on a node; `graph_guid` (from `graph.list_graphs`, nested graphs included) selects the graph when several share a name.
- **Turnaround** (deferred; the router widens its receive window; the native server honours a per-command deferred timeout instead of its 30 s default): `live_coding_compile` (no params; patches only when Live Coding is already running, never starts it; blocks the editor until the patch is built, so transport timeouts must cover the compile — native bound 1800 s, router window 1830 s; new reflected types need a full build), `wait_ready` (`reopen_assets` array — a map path is refused and reported under `failed`; `timeout` (or its alias `timeout_s`, exactly one) seconds >0 and <=3600, default 120, the transport waits it plus a grace; conditions are Asset Registry loaded and no asset compilation pending — Blueprint compiles are synchronous and not observable; returns `ready`, `waited_seconds`, `opened`, `failed`, or `TIMEOUT`)
- **Trusted Python:** `run_python(code, run_next_tick?)`
- **Console variables:** `get_cvar(name)`, `set_cvar(name, value)`, `list_cvars(pattern?, limit?)`
- **Input injection** (requires active PIE): `inject_key`, `inject_mouse`, `inject_input_action`, `inject_input_continuous`, `inject_input_sequence`, `set_pie_cursor`

`run_python` is a high-trust local editor escape hatch: it can mutate assets and files, import content,
call any editor API and trigger project side effects, so prefer structured Cortex commands.
`run_next_tick: true` runs the code on the next core ticker tick and needs a deferred callback, so it is
not available from a no-callback batch; the older `defer` parameter is `INVALID_FIELD`. The reply carries
`result`, a bounded `output` array and `output_truncated`. A Python exception is `INVALID_OPERATION` with
the same three under `details`.

`get_cvar` reads a console variable; an unknown name is `SYMBOL_NOT_FOUND`. `set_cvar` sets it with
`ECVF_SetByConsole` for the running editor, reads it back and replies with `old_value` and `changed`; a
value that does not read back as requested is `INVALID_OPERATION` with `details.post_set`. `list_cvars`
matches `pattern` as a substring, sorts by name ignoring case and returns separate `variables` and
`commands` arrays, capped by `limit` (default 100, 1–500), with `returned_count`, `total_matched` and
`truncated`.

`inject_mouse` takes required `action: "click" | "move" | "scroll"`, optional numeric
`x`/`y` (current cursor by default), optional `button: "left" | "right" | "middle"` (default left
for click), and numeric `delta` required for scroll. It has no object-valued delta. A handled Slate
dispatch does not prove the intended UI control received a click.

`space` (`"screen"` default, or `"viewport"`) selects what `x`/`y` mean. `viewport` takes PIE
viewport pixels — the pixels a PIE `capture_screenshot` returns — and maps them through the viewport
geometry (DPI included); the reply echoes `viewport_x`/`viewport_y` and reports the resolved screen
point as `x`/`y`. A pixel outside the viewport is `INVALID_FIELD`. This is the way to click a point
found in a screenshot: no title-bar offset or window-origin arithmetic.

`click` is a real press/release sequence: `target=auto` moves to the point first (Slate-only), and
the release lands on a later tick after `hold_ms` (0–2000 ms, default 50; click only; 0 means the next tick). That is what a
list/tile/table row needs, because it captures the mouse on the press and runs selection and its
item-click delegate on the release. The reply is therefore **deferred until the release** and carries
`press_handled` and `release_handled` separately (`dispatched` is gone), with
`press_handler` / `release_handler` as `{slate_type, name, class, object_path}` (the last three from the handling
widget or its nearest UMG widget; an entry is absent when no widget handled that half), so a click another widget
consumed can be told apart from one on the intended button; a click without a
deferred reply (a `batch_query` step runs that way) is refused with `INVALID_OPERATION` before the press,
and a mouse `click` step inside `inject_input_sequence` answers after the press while its release still lands
on the next tick. A click cancelled between press and release answers `OperationCancelled` and sends no
release, so the pressed widget may hold the capture until the next click or PIE end. A session that ends between the press and the
release answers `OperationCancelled`. `move` places the real OS cursor and the viewport's cached
cursor position at the screen point when it is inside the PIE viewport, then dispatches the Slate
move, so Slate/UMG hover survives the engine's real-cursor re-sample; the reply adds `cursor_moved`,
and it is `false` (Slate-only move) outside the viewport, without a platform cursor or PIE player
viewport, or under hidden-cursor capture. `move` and `scroll` report `handled`. `click` and `scroll`
never move the OS cursor. For cursor-driven gameplay and `GetMousePosition`/deprojection use
`set_pie_cursor(x, y)` with PIE viewport pixels: it moves the real OS cursor, the reply carries the
read-back `player_mouse_position`, positions outside the viewport are `INVALID_FIELD`, hidden-cursor
mouse capture is `INVALID_OPERATION`, and the cursor is restored after PIE when untouched.

`inject_mouse` also takes `target: "auto" | "pie_window"` (default `auto`). `pie_window` hit-tests only
the PIE window's own Slate hierarchy and routes the pointer move/down/up/wheel event there, so a click
reaches the PIE viewport/UMG even when another window covers the point; it does not move the OS cursor,
but a click can focus/capture the PIE viewport as a real click does. A point outside the PIE viewport, a
hidden/non-input PIE window, or a mouse capture held outside PIE is `INVALID_OPERATION`; the cursor is
restored after each event. `handled`/`press_handled`/`release_handled` report whether a widget handled
the event: a located move over a passive widget can return `false` while still delivering hover, and
success does not imply handling.

`inject_key` refuses a key whose **active primary or secondary** `FPlayWorldCommands` chord (matched
against the modifiers currently held down) would execute an editor PIE command (Escape stops PIE, F8
ejects/possesses, F10 steps, and the pause/abort/step chords) with `INVALID_OPERATION`; pass
`allow_editor_shortcut: true` to dispatch it deliberately. `action: "release"` is never refused.
Optional `focus: "viewport" | "keep"` (default `"viewport"`) controls keyboard focus: `"viewport"`
focuses the PIE game viewport before press and release, while `"keep"` leaves the current Slate
keyboard focus untouched (so a focused widget receives the key, arrow/Tab navigation moves focus,
and unhandled keys bubble to parent `NativeOnKeyDown` handlers) and refuses `press` and `tap` with
`INVALID_OPERATION` when keyboard focus is outside the PIE viewport; a release (including a delayed
`tap` release) goes straight to the PIE viewport that has the key down if focus left PIE. Its reply
reports `press_handled` (press, tap) or `release_handled` (release) — whether Slate handled the event
(a tap release lands later and is not reported) — plus `focused_before` (focus on arrival) and
`focused_after` (focus after press/release; for `tap`, right after press) as
`{name, class, slate_type}` (where `name`/`class` come from the focused widget or its nearest UMG
owner) or `null`. The default Escape binding is machine-specific: if StopPlaySession is rebound
(for example to Shift+Escape), plain Escape is not refused.

`inject_input_action` takes optional `delivery: "inject" | "mapped_keys"` (default `inject`, one frame of
Enhanced Input value) and, for `mapped_keys`, `duration_ms` (default 100). `mapped_keys` queries the keys
currently mapped to the action (the same `QueryKeysMappedToAction` query CommonUI uses) and presses **one**
of them (preferring a keyboard key over gamepad/mouse); use `inject_key` when a specific key is required.
A CommonUI button bound through `TriggeringEnhancedInputAction` reacts in this mode; plain action injection
reaches Enhanced Input delegates but not CommonUI's key routing. The reply carries `delivery`, the chosen
`key`, all `mapped_keys`, and `press_handled`; an action with no mapped key is `INVALID_OPERATION`. If that
chosen key is an active PlayWorld shortcut, the call is refused unless `allow_editor_shortcut: true`.
The CommonUI path reuses the same key query in tests but no `UCommonButtonBase` fixture was exercised; verify
the game response through QA state/assertions.

`capture_stats(frames?, filter?, max_depth?, min_ms?, timeout_seconds?)` is deferred: it averages the
engine's hierarchical cycle stats over `frames` (1–600, default 60) and returns `frame_count`,
game-thread `frame_time_ms {avg, max}` and `nodes` trees of `{name, description, inclusive_ms,
exclusive_ms, calls_per_frame, children}`. `filter` substrings (stat name or description, e.g. a
Blueprint function or asset name) make the matching nodes the roots; `max_depth` (default 6) and
`min_ms` trim. One capture at a time; past `timeout_seconds` (default 30, max 300) it answers `TIMEOUT`.
Use it before/after a change for comparable per-function cost instead of parsing `stat dumpave`.

The perf captures complement `capture_stats` (per-function CPU scopes) with frame distribution, GPU, CSV,
memory and trace data. All file outputs use the safe output path contract (project-relative or under
`Saved/`/`Content/`/`Config/`; defaults under `Saved/CortexPerf/`; the resolved `output_path` is reported).
The router widens its receive window to the command deadline plus 30 s for the deferred commands.

- `get_frame_timing(frames?, source?, timeout_seconds?)` (deferred; `frames` 1–600 default 60, `source`
  `auto|pie|editor` default `auto`, timeout 1–300 default 30): samples engine frames and returns
  `source`, `frame_count`, `frame_time_ms {avg, min, p50, p95, p99, max}`, `fps {avg, min}`,
  `game_thread_ms`/`render_thread_ms` `{avg, max}`, optional `gpu_ms {avg, max}` (omitted when the RHI
  exposes no GPU samples), `worst_frames` (top 5 `{frame_index, ms}`) and `elapsed_seconds`.
  `source=pie` requires active PIE (`PIE_NOT_ACTIVE`) and answers `PIE_TERMINATED` if PIE ends; `auto`
  follows PIE while active, else samples editor frames. Thread/GPU timings are the engine's
  latest-available readings; an editor-world capture in a background-throttled editor whose viewport is
  not drawing every frame can report a stale latest game-thread value. One capture at a time; timeout
  answers `TIMEOUT` and releases it.
- `capture_gpu(frames?, passes?, top_n?, output_path?, timeout_seconds?)` (deferred; `frames` 1–600
  default 30, `passes` `top|all` default `top`, `top_n` 1–200 default 20, timeout 1–300 default 30):
  returns `frame_count`, `queue_count`, `passes [{name, queue, duration_ms, max_ms}]` sorted by average
  duration (`top_n` or all up to 500), `truncated`, and `output_path` when a JSON report holds every
  pass. `Queue Total` records are not passes; an unsupported RHI/platform or total-only capture replies
  `NOT_AVAILABLE`. Pass timings come from the engine GPU profiler stats (not log parsing). One capture at
  a time; timeout unsubscribes and releases it.
- `csv_profile(seconds?, categories?, output_path?, timeout_seconds?)` (deferred; `seconds` 0.5–120
  default 2, timeout 1–300 default 30): captures the CSV profiler and returns `output_path`, `row_count`,
  `column_count`, `columns` and `summary {column: {avg, max, p95}}` for up to the first 64 series columns
  (`truncated`), plus `duration_seconds`. The CSV footer header is authoritative (late columns included,
  short early rows allowed, metadata skipped); the file on disk holds all columns. `categories` enables
  those CSV categories for the capture and restores their previous state; unknown categories are
  `INVALID_FIELD`. Refuses while another CSV capture is active/finalizing or when `csv.CompressionMode=1`
  forces `.csv.gz`; timeout calls `EndCapture` and stops the capture before answering `TIMEOUT`. Note
  `csv.BlockOnCaptureEnd=1` (default) blocks the game thread while the file is finalized.
- `memory(detail?, top_n?, output_path?)` (synchronous; `detail` `classes|assets|summary` default
  `classes`, `top_n` 1–100 default 20): returns `total_used_mb`, `total_physical_mb`,
  `available_physical_mb`, `peak_used_mb`, `top_n`, `top_entries [{name, mb, count}]`,
  `total_entries`, `report_path` and `truncated`. `classes` groups by UClass name, `assets` by outermost
  package (transient/script/temp packages and opaque script objects skipped), sizes are exclusive UObject
  resource sizes; `summary` returns totals with an empty list. A JSON report holds the ranked entries.
- `trace_start(channels?, output_path?)` (synchronous): starts one Cortex-owned Unreal Insights file trace
  and returns `trace_id`, the engine-published `path` (`.utrace`), `channels` and `started_at_seconds`.
  Refuses `NOT_AVAILABLE` when trace support is unavailable, or `INVALID_OPERATION` when a trace is
  already active/pending or the destination file exists (never truncates/overwrites); active channels
  are restored on failure and after stop.
- `trace_stop(trace_id, timeout_seconds?)` (deferred; timeout 1–120 default 15): stops the owned trace
  and returns `trace_id`, `path`, `size_bytes` and `duration_seconds` after the writer has flushed.
  Wrong/missing `trace_id` is `INVALID_FIELD` and never stops the active trace; the engine destination is
  re-checked before stopping; a pending start is retried on the ticker; timeout answers `TIMEOUT`; the
  trace is never left intentionally running.

See `qa-patterns.md` for input injection documentation.

`get_recent_logs` is a finite, natively-paged log **window**, not a tail. Eight parameters:
`severity` (`log|warning|error`, minimum level, default `log`), `since_seconds` (default `30.0`;
**exactly `-1`** disables time filtering and any other negative refuses `INVALID_FIELD`),
`since_cursor` (default `-1` ⇒ from the beginning of the ring), `until_cursor` (**inclusive**
end-of-window watermark; rows past it are never attributed to this window), `limit`
(1–2000, default `200`), `count_only` (default `false`), `category` (exact match, default `""`) and `contains`
(case-insensitive substring of the message, default `""`; combinable with `category` and `severity`).
The response reports `entries` (`{cursor, timestamp, category, message, severity}` — canonical
lowercase severity), `count`, `next_cursor`, `latest_cursor`, `window_end_cursor`,
`oldest_available_cursor`, `matched_count` (matches in the window regardless of page size),
`has_more`, and `lost_before_cursor` (rows before the requested start were evicted from the ring).
The window is `(since_cursor, window_end_cursor]`. Next page: `since_cursor = next_cursor` while
`has_more == true`, **pinning `until_cursor = window_end_cursor` from the first page** so a
late-arriving record is not attributed to this window. `count_only=true` returns `entries=[]`,
`next_cursor=window_end_cursor`, `has_more=false` with exact `matched_count` — the standard way to
capture a baseline watermark. `lost_before_cursor=false` means no loss was *proven*, not that history
is complete. The former string `since_cursor`, duplicate `logs` array and scalar `cursor` field are
gone.

The standalone `get_recent_logs` tool exposes only `severity`, `since_seconds`, `since_cursor` and
`category` and forwards only those; `until_cursor`, `limit`, `count_only` and `contains` are reachable through the
`editor_cmd` router passthrough. Prefer the standalone tool for a quick tail and `editor_cmd` for a
pinned window.

`execute_console_command` runs in the PIE world while PIE is active, else in the editor world
(`EDITOR_NOT_READY` only when neither exists). It first preserves world Exec dispatch, then the console
manager. In PIE the first local player takes it next, as the in-game console does, so cheat manager
(`slomo`), viewport (`viewmode unlit`) and `Exec` functions of the player controller, pawn and HUD
work. Without a local player (or outside PIE) the engine Exec takes it (`stat`). Handled input is not
dispatched again. The response reports `world` (`pie`/`editor`) and `route`
(`world_exec`/`console`/`local_player`/`engine_exec`). Unknown
input returns `CONSOLE_COMMAND_FAILED`. Success means dispatch was accepted, not that a
void callback completed without an application error. Verify the command's observable
effect or callback logs rather than relying only on `status: "ok"`.

Enhanced Input uses canonical `action_name`, not `action`: finite numeric `value` or
`{x,y,z}` shaped to the action type. Continuous start/update/stop is immediate unless
a positive start-only `duration_ms` requests deferred completion. Updates require
the same session-owned subsystem/action; stop does not stop game-managed injections.
Cleanup stops owned native entries on disconnect/PIE end; ownership is session-wide.
Confirm gameplay effects, not only registration.

`capture_screenshot` takes `source`: `auto` (default; the PIE viewport while PIE runs, else the active level
viewport), `editor` (the level viewport, scene only) or `pie` (`PIE_NOT_ACTIVE` without PIE). The PIE capture
reads the PIE viewport window (selected-viewport and new-window PIE alike) through Slate, so UMG is included.
The response reports `source` and `includes_ui` (`true` for the PIE window), `view`, `pie_active` and
`camera_available`. To crop, pass `region` (`{x, y, width, height}` in whole viewport pixels, clipped to the
image) or `widget` (a live ref from `umg.find_live` or `get_live_tree`; PIE only, never falls back to the
scene-only readback), not both; the reply reports the applied `region` and the cropped `width`/`height`.
Only `camera_provenance=editor_client` has a `camera` pose; game-view
pose is unavailable, not guessed. Through `editor_cmd`, the PNG is returned inline by default as an MCP
image content block after the JSON metadata text (native fields plus `inline_width`, `inline_height`,
`inline_bytes`, `inline_mime_type`, `inline_downscaled`); the full-resolution file stays at `path`.
Optional MCP-layer `max_width` (default 1280, 16-16384 px) and `max_bytes` (default 1048576, 256-33554432
raw PNG bytes) downscale only the inline copy; `inline: false` keeps the path-only JSON reply and rejects
the bounds. Missing, non-PNG, corrupt or unmeetable captures return `INLINE_DELIVERY_FAILED` with no image
block. If the Slate PIE capture is impossible (hidden tab, modal dialog,
minimized window, no Slate rendering), `auto` falls back to the scene-only readback (`source: editor`,
`includes_ui: false`) and explicit `source=pie` is refused. `set_viewport_camera` requires
`location={x,y,z}` and optionally `rotation={pitch,yaw,roll}`. Possessed PIE rejects by
default; Boolean `allow_during_pie=true` changes only the transient editor client,
not the rendered game camera. Read `editor_camera_visible`; engine restoration may
discard the override. Ejected/SIE editor views remain controllable.

`capture_editor_panel` captures Editor UI, not the 3D view. It reads the window's own Slate back buffer
(`FSlateApplication::TakeScreenshot`), so it needs no OS screen-capture permission (macOS Screen Recording) and is
not affected by windows covering the editor. `asset_path` opens (or focuses) that asset's editor; maps are refused
with `INVALID_OPERATION`, unknown assets with `ASSET_NOT_FOUND`. `panel`: `editor` (default with `asset_path`; the
asset editor's tab content), `window` (default without; the whole top-level window: the active one, or the main
frame when the editor is in the background), `details` (largest visible `SDetailsView`), `graph` (largest visible
`SGraphEditor`). Without `asset_path`, `details` is the level editor's Details panel: select the actor first (an
empty Details panel is one flat colour). A DataTable row editor is not a `details` panel. A graph whose view is still
moving (just opened, or after `focus_node`) is captured once it settles (up to 2 s). Response: `path`, `width`,
`height`, `file_size_bytes`, `capture_time_ms`, `panel`, `widget_type`, `window_title`, `match_count`
(`details`/`graph`), and with `asset_path` also `asset_path`, `editor_name`. Like `capture_screenshot`, it
returns the PNG inline by default with the same `inline`/`max_width`/`max_bytes` MCP options and
`INLINE_DELIVERY_FAILED` refusal. Missing panel → `WIDGET_NOT_FOUND`;
open modal dialog → `EDITOR_BUSY`; minimized window → `SCREENSHOT_FAILED`; `-NullRHI` → `EDITOR_NOT_AVAILABLE`.
No refusal writes a file. Example: `editor_cmd capture_editor_panel {"asset_path": "/Game/Materials/MI_Foo", "panel": "details"}`
for a material instance's parameter list.

### Standalone

- `editor_start` — start the editor of this project when none is running (the MCP has no connection to launch through otherwise). `editor_start(timeout=120, map=None)` launches the single `.uproject` in `CORTEX_PROJECT_DIR` with the engine of its `EngineAssociation`; `map` is an optional startup map path such as `/Game/Maps/Main`. It refuses and launches nothing (`INVALID_OPERATION`, `launch_attempted: false`) when an editor of the project is already running (`editor_pids`; use `editor_restart`), when there is no or more than one `.uproject` (`candidates`), or when the engine does not resolve; a `map` that is not a map path is `INVALID_FIELD`. The result has the same `state` contract as `editor_restart`: `ready` (`new_pid`, `port`, `engine_path`, `domains`, `start_time_seconds`) means the launched process published its own port file and a probe pinned to that port reported the project; `starting` (no `_error`; `editor_pid`, `editor_running`, `port_file`) means the editor is alive but unverified within `timeout` — a cold boot, or a dialog such as "modules out of date, rebuild?" that needs a person — so poll instead of starting another. A failure reports `launch_attempted`, `launch_attempts`, `editor_pid`, `editor_running` and `exit_code`.
- `editor_restart` — restart the Unreal Editor process. `editor_restart(timeout=120, force=false)` relaunches the editor with the engine of the running one (its executable, else the `.uproject` `EngineAssociation`; `UE_56_PATH` is no longer read; an unresolvable engine is `INVALID_OPERATION` before anything is shut down). `force` is passed to `core.shutdown`: with unsaved packages and `force=false` the restart is refused with `UNSAVED_CHANGES` listing `dirty_packages` and the editor is left running; `force=true` discards them. `state: ready` means the old process exited, the launched process published its own port file and `get_status` reported the project; a positive `state: starting` (no `_error`) means the relaunched editor (`editor_pid`) is alive but was not verified within `timeout` — `port_file` is the `Saved/CortexPort-{editor_pid}.txt` to wait for, poll any Cortex command instead of starting another editor, and a port file that never appears means the Cortex TCP service failed to bind. The restart forgets the connection's target, including an explicit `CORTEX_PORT` pin, so the relaunched editor is re-discovered from its own port file (one MCP server instance talks to one project). The relaunch loop counts only the launched pid's own port file, relaunches once when that process exits before reporting a port and never launches a second editor while one runs; failures carry `relaunch_attempted`, `launch_attempts`, `editor_running`, `editor_pid`, `exit_code` and `launch`. The result reports `state`, `old_pid`, `new_pid` (there is no `pid`), `engine_path`, `port`, `project`, `domains` and `restart_time_seconds`; a starting result reports `editor_pid`, `port_file` and, once the port file exists, `port`.

---

## QA (`qa_cmd`)

- **World queries:** `observe_state`, `get_actor_state`, `get_player_state`
- **Game actions:** `look_at`, `interact`, `interact_widget`, `move_to`, `wait_for`, `teleport_player`, `set_actor_property`, `set_random_seed`, `broadcast_delegate`
- **Audio observation:** `start_sound_recording`, `stop_sound_recording`
- **Call observation:** `start_call_watch`, `stop_call_watch`
- **Assertions:** `assert_state`

`qa.wait_for(type, timeout?, ...)` conditions: `delay`, `actor_visible`, `actor_hidden`, `actor_property(actor, property, value)`, `player_near(actor, distance?)`, `player_stopped`, `log_contains(text, since_cursor?)` (a log line after the cursor contains the text; default cursor is the call time, and inside `core_cmd(run_steps)` it is the position before the preceding command), `widget_exists` / `widget_visible` (`name`, `class`, `text`, at least one; `player?`; `widget_visible` with `text` waits for visible text) and `object_property(object_path, property, value)` (any loaded object; a missing object keeps waiting). A timeout answers success with `condition_met: false`. The log, widget and object types keep polling while PIE is paused.

`qa.interact_widget(actor, action, component?, widget_name?, x?, y?, button?, scroll_delta?)` routes `click`, `press`, `release`, `hover`, or `scroll` into a world-space `UWidgetComponent` in PIE via local `(x, y)` or child `widget_name`, using Slate hit-testing and reporting `hit`, `handled`, `hit_widget`, `hit_widget_class`, `hit_slate_widget`, and `hit_path`.

`qa.start_sound_recording(duration?, max_events?)` / `qa.stop_sound_recording()` record sound starts announced by the audio device, including 2D one-shot sounds that create no audio component, so nothing is sampled and short sounds are not missed. Call `start`, drive the sequence, call `stop`: it returns `events` (`sound` asset path, `time_seconds` since start, `play_order`, `world`, `world_id`, `owner`, `audio_component`), `count`, `dropped_count` (events past `max_events`, default 1000), `window_ended` (a `duration` window had elapsed; later starts are not stored) and `elapsed_seconds`. One recording at a time (`INVALID_OPERATION` otherwise); PIE is not required.

`qa.start_call_watch(class | object, functions, duration?, max_events?)` / `qa.stop_call_watch()` record calls of chosen `UFUNCTION`s on live objects, for parity checks of calls that leave no state a readback can see (a callee's own tick rewrites the value by the next frame). Give exactly one of `class` (instances and subclass instances, including subclass overrides) or `object` (one object path) and the function names. `start` returns `watching` (each resolved function and whether it is `native`) and `limitations`; `stop` restores the functions and returns `calls` in order (`order`, `function`, `target`, `target_class`, `time_seconds` since start, `frame` relative to `start_frame`, `world_time_seconds`, `caller` when a script caller is known, `args` serialized like the readbacks), plus `count`, `dropped_count`, `window_ended`, `elapsed_seconds`. Recorded: `ProcessEvent` calls (native code calling a `UFUNCTION` or a Blueprint event) and script-VM calls to native functions. Not recorded: a Blueprint function called from Blueprint script, direct C++-to-C++ calls, off-game-thread calls, subclasses loaded after the start. Output and non-const reference parameters, interface, delegate-signature and custom-thunk functions are refused (`UNSUPPORTED_OPERATION`). One watch at a time; PIE is not required.

`broadcast_delegate(actor, delegate, component?, args?)` broadcasts an inline or sparse dynamic multicast
delegate on a PIE actor or one of its components, driving every bound listener as the game would (for
example an "interaction target changed" delegate, to test a widget against each object without aiming
at it). `args` are keyed by signature parameter name and all are required; unknown or missing names
are `INVALID_FIELD` listing the expected `name:type` pairs, and object arguments take object paths.
The reply reports `signature` and `bound_count` (listeners before the broadcast).

QA no longer records or replays input. The legacy `start_recording`, `stop_recording`, `replay_session`
and `cancel_replay` commands were removed in the CortexReplay cutover; recorded physical-input
replay now lives in the `replay` domain (`cortex-replay` skill).

`qa.look_at` aims from the player's camera viewpoint (the camera manager location, else the pawn view location), not the pawn origin, so eye height or a boom no longer skews the pitch. The response reports `control_rotation` and `view_origin` (`[x,y,z]`, the point aimed from).

### Standalone

- `qa_test_step` — execute a single declarative QA test step (used by scenario runner)

`qa_test_step` and `scenario_compose` runs emit a per-step/summary `log_coverage` object
(`{complete, lost_before_cursor, window_end_cursor, count, cause}`). It is built on a single one-shot
finite `editor.get_recent_logs` window (a `count_only` baseline watermark, then `since_cursor` with a
pinned `until_cursor`, `limit=200`, page cap 50) with no retry or poll. `complete=false` is forced by
front eviction, an MCP/native size refusal, a read failure, non-advancing pagination, a missing
watermark, or the page cap; `cause` names which. Treat `complete=false` as "log coverage unknown", not
as "no errors occurred". The older unconditional `max_lines`/`cursor` reads are gone, and log-severity
detection reads `recent_logs.entries[].severity` (lowercase) rather than the removed `logs[].level`
plus `"Error:"` text heuristic.

### Composite

- `scenario_compose` — atomic creation of a new QA scenario asset

---

## Replay (`replay_cmd`)

Optional domain — registered only when live capabilities prove the editor exposes `replay`.
Human-captured physical-input recordings are discovered, started once, tracked and cancelled here;
recording, editing, permission and deletion are human-only in the CortexReplay window.

- `list_recordings` — live eligible recording page (ascending integer ID) with map, prerequisites and
  guard-coverage summary (no start pose — read `get_recording`'s `initial_state`); also returns
  `active_ai_run` and up to 100 `recent_ai_runs` terminal summaries from the last 24 hours. Paged
  with `after_recording_id` and `page_size` (1..100, default 20). Generic
  `limit`/`cursor`/`offset`/`page` are rejected.
- `get_recording` — one eligibility-checked recording's metadata, `initial_state` (recorded pawn
  transform, control rotation and viewport state) and `guard_coverage` counts. No input rows or
  arbitrary file access.
- `start_replay` — accept one AI run and return `run_id` plus `state: "Preparing"`. One-shot: never
  inside a Core batch and never automatically resent. Acceptance is not completion.
- `get_run` — live run state or retained terminal result (`Completed`, `Cancelled`, `Interrupted`,
  `Error`), dispatched/total event counts, completed/total frame counts, the admitted recording
  digests, `behind_seconds` (lag at the last paced frame), readiness-wait substate, guard/error details
  and `execution_error` (required for `Error`, present for `Cancelled`/`Interrupted` when the run has
  a cause).
- `cancel_replay` — request cancellation of that AI-originated run; returns `Finalizing` or the
  terminal state, so poll `get_run` until terminal.

After an unknown start outcome (`REPLAY_START_OUTCOME_UNKNOWN`), recover the admitted run through
`list_recordings`/`get_run`; never reissue start. Preparation and environment errors
(`EDITOR_BUSY`, `INCOMPATIBLE_PREREQUISITES`, `INPUT_PREPARATION_TIMEOUT`, …) are not gameplay
verdicts: use the table in [`resources/replay-workflow.md`](replay-workflow.md). Follow the
`cortex-replay` skill. A start refusal and both one-shot start outcomes arrive as the canonical
failure object (`success: false`, `_error`, `_message`, `isError: true`); `outcome` and
`recovery_required`, not `isError`, decide recovery.

---

## Sequencer (`sequencer_cmd`)

Author, inspect and preview Level Sequences. `sequencer.get` returns the canonical model and the
`fingerprint` object every asset write requires as `expected_fingerprint`.

- `create` — create a LevelSequence with `display_rate` / `tick_resolution`; saves by default.
- `get` — rates, playback range, bindings, master tracks, sections, channels, keys and
  fingerprint. `key_limit` bounds keys per channel (default 200, max 2000).
- `add_binding` — exactly one of `actor` (editor-world actor) or `spawnable` (actor class,
  Blueprint or instance); `component` with `actor` binds that component. Returns `binding_id`,
  `kind`, `changed`.
- `add_track` — `transform`, `float`, `bool`, `event`, `material`, `particle`, `animation`
  (with `binding`) or `audio`, `camera_cut`, `subsequence`, `shot` (master, no binding).
  `float`/`bool` require a validated `property`; `material` takes `material_slot`. A spawnable
  binding's `track_index` 0 is its `spawn` track; pass the returned `track_index` to later
  commands. A section or key command on an unsupported track type is `INVALID_OPERATION`.
- `add_section` — half-open `[start, end)` with required `time_unit` (`tick` or `display`);
  `sound_asset`, `volume`, `fade_in`, `fade_out`, `attenuation` (audio); `camera_binding`;
  `sub_sequence`, `start_offset`, `time_scale`, `loop`, `hierarchical_bias` (subsequence/shot);
  `animation`, `play_rate` (animation).
- `set_keys` — replace float `{time,value,interp?}`, bool `{time,value}`, transform
  `{time,location?,rotation?,scale?,interp?}`, material (`parameter`; number or `[r,g,b,a]`)
  or particle (`activate`/`deactivate`/`trigger`) keys.
- `add_event_key` — call an existing non-editor-only UFUNCTION without return value or out
  parameters; `payload` supplies every parameter.
- `add_marked_frame`, `remove_marked_frame` — marked frames; `get` returns `marked_frames`.
- `set_range` — half-open playback range.
- `open`, `play`, `pause`, `set_playback_time`, `get_playback_state` — preview in the Sequencer
  editor; all but `open` and `get_playback_state` need it open (`SEQUENCE_NOT_OPEN`).
- `validate` — section/key/event/camera-cut/sub-sequence findings; `valid` is true only
  without errors.

Time values are never silently converted: a fractional/overflowing display-to-tick conversion
is `TIME_NOT_REPRESENTABLE`, and readback reports both units with exactness/boundedness.
Follow the `cortex-sequencer` skill.

---

## MetaSound (`metasound_cmd`)

Create, read and edit MetaSound Sources and Patches with the engine Builder API.
`metasound.get_graph` returns the canonical page document and the `fingerprint` every write
requires as `expected_fingerprint`.

- `create_source` — new source with `format` (`mono`, `stereo`, `quad`, `5.1`, `7.1`) and
  `one_shot` (false for a loop); saves by default.
- `create_patch` — new patch; add outputs with `add_graph_output` to make it callable.
- `get_graph` — pages, nodes with pins/literals, edges, graph inputs/outputs, fingerprint.
  Multi-page documents require `page`.
- `add_node` — list of `{class, inputs?}`; classes are `Namespace.Name[.Variant]`
  (`UE.Sine.Audio`) or a unique bare name.
- `connect` — list of `{from:{node,output}, to:{node,input}}`; an input with an existing edge
  is refused (`CONNECTION_EXISTS`), never silently rewired.
- `set_input` — list of `{node, input, value}` literals.
- `add_graph_input` / `add_graph_output` — lists of `{name, type, default?}`; graph inputs
  require a default.
- `compile` — structural diagnostics naming the node and pin (`MISSING_REQUIRED_INPUT`,
  `UNKNOWN_NODE_CLASS`, `BROKEN_EDGE`, `MISSING_GRAPH_OUTPUT`).
- `audition` — play a source for a bounded window and report `generator_created`; a patch is
  `INVALID_OPERATION`, no device is `NOT_AVAILABLE`.

Mutators are all-or-nothing, accept `dry_run`, and default `save` to false. Follow the
`cortex-metasound` skill.

---

## MVVM (`mvvm_cmd`)

Author data-driven Widget Blueprints through the engine's ModelViewViewModel plugin (the same editor
subsystem the MVVM panel uses). A widget with a viewmodel updates its bound widgets when a field-notify
property changes; nothing is active until the widget blueprint is compiled, so every mutator compiles by
default (`compile=false` skips it, `save=true` saves and implies compile) and returns `compile`
(`status`, `compiled`, `error_count`, `warning_count`, `messages`).

- `create_viewmodel(asset_path, parent?, save?)` — viewmodel Blueprint (parent `MVVMViewModelBase`; `parent` is a
  `/Script/...` class or a viewmodel Blueprint path). Saves by default.
- `add_property(viewmodel, name, type, notify=true, save?)` — `type` is `bool`, `int`, `float`, `double`, `string`,
  `name`, `text`, a class or struct name, or `array<T>`. `notify` (default) marks it Field Notify and the reply's
  `field_notify_registered` proves the compiled class broadcasts it; the reply carries the viewmodel's `compile` report.
  Duplicates are `PROPERTY_EXISTS`.
- `attach(widget_blueprint, viewmodel, name?, creation_type?, global_identifier?)` — adds a viewmodel (Blueprint path or
  `/Script` class) to the widget. `creation_type`: `manual` (engine default: your code sets the viewmodel at runtime),
  `create_instance` (the widget creates its own; not for abstract classes) or `global` (needs `global_identifier`).
  `name` must be an identifier no widget, variable or function already uses. Widget Blueprints are never accepted as viewmodels.
- `bind_property(widget_blueprint, widget, widget_property, viewmodel, vm_property, conversion?, mode?)` — `viewmodel` is the
  attached name. `widget_property` may be a property or a one-argument function (a list view's `SetListItems`, which the
  engine publishes as `BP_SetListItems`). Different types without a conversion are refused with `CONVERSION_REQUIRED`
  and `details.candidates` (`ClassName:FunctionName`); pass one as `conversion` (`KismetTextLibrary:Conv_IntToText`).
  `mode`: `one_time`, `one_way` (default), `two_way`; a conversion needs `one_time` or `one_way`, and a continuous mode
  needs a Field Notify viewmodel property (`one_time` otherwise). Refusals (`INVALID_CONVERSION`, `INVALID_BINDING`,
  `BINDING_EXISTS`, `PROPERTY_NOT_FOUND`) happen before anything is written.
- `bind_event(widget_blueprint, widget, event, viewmodel, handler)` — widget event delegate (`OnClicked`) to a viewmodel
  function; the function must exist on the viewmodel Blueprint (add it with `blueprint_cmd add_function`, it is recompiled on
  demand).
- `add_condition(widget_blueprint, viewmodel, vm_property, op, value, max_value?, widget, widget_property)` — a numeric or
  bool viewmodel value compared with a constant (`op`: `equal`, `not_equal`, `more_than`, `more_than_or_equal`,
  `less_than`, `less_than_or_equal`, `between_inclusive`, or `== != > >= < <=`) drives a destination widget field.
- `add_list_extension(widget_blueprint, list_widget, entry_widget, entry_viewmodel?)` — a list view creates one entry widget per
  item: sets the list's entry class, adds `IUserObjectListEntry` to the entry widget when missing
  (`entry_interface_added`, saved with the host when `save=true`) and links the entry's viewmodel, which must be attached
  to the entry widget with `creation_type` `manual` (the list sets it per item at runtime). Then bind an `array<EntryViewModel>` viewmodel property to the
  list's `SetListItems` with `bind_property`; without it the compile warns.
- `list_bindings(widget_blueprint, compile?)` — viewmodels (with `creation_type`), bindings (`source`, `destination`,
  `conversion`, `mode`, `errors`, `warnings`, `state`: `ok`/`warning`/`error`/`orphaned`), events, conditions and list
  extensions, plus `blueprint_status`, `compiled` and `messages_current` (false while the widget is dirty).
- `repair(widget_blueprint, save?)` — recreates the wrapper graphs of healthy entries, lists orphans (a deleted widget, a
  detached viewmodel, a missing field or conversion) in `orphaned` without deleting them, then compiles; the compile
  reports the engine's error for each orphan.

---

## CustomizableObject (`customizable_object_cmd`)

Create, inspect and edit Mutable CustomizableObjects, instances and graphs. Graph writes are
fingerprint-guarded with `expected_fingerprint` from `get_graph`; graph writes accept `dry_run` and `save`
(default false). Compile, update and bake return a `job_id` polled with `get_job`.

- `create_object(asset_path, root_object_name?, save?)` — create an object with its base Object node;
  not undoable, `save` defaults to false.
- `create_instance(asset_path, customizable_object, save?)` — create an instance owned by an existing object.
- `list_node_types(asset_path, recommended_only?, search?, limit?, offset?)` — the editor's node menu for the
  graph including configured variants; use a `node_type` with `add_node`.
- `list_parameters(asset_path, limit?, offset?, parameter?, option_offset?, option_limit?)` — compiled
  parameters of an object (`OBJECT_NOT_COMPILED` until compiled).
- `list_instances(path_filter?, limit?, offset?)` — native page of instance assets under a mounted path.
- `get_instance(asset_path, limit?, offset?, parameter?, option_offset?, option_limit?)` — compile state, states,
  stored `value` / committed `effective_value`, enum options, defaults, asset class and components.
- `set_parameter(instance, name, value, save?)` — validates and writes one parameter with readback;
  invalid options return `INVALID_OPTION` with `allowed` and are reported by the next update.
- `set_instance_state(instance, state, save?)` — force a compiled state (`INVALID_VALUE` lists `allowed`);
  run `update_instance` afterwards.
- `update_instance(instance, parameters?, save?)` — validates supplied values and the stored descriptor,
  applies valid ones, returns a `job_id`; invalid values and recorded rejections appear in `ignored`.
  Stale stored options refuse with `details.ignored` before any mutation or job.
- `bake(instance, output_path, save?, base_name?, export_all_resources?, dry_run?, options?)` — async bake to
  real assets; `save` must be literally `true` unless `dry_run:true`; reports `saved_packages` and the applied
  `bake_options` (`generate_constant_material_instances`, `replace_restricted_characters`, `prefixes`).
- `get_graph(asset_path, include_properties?, include_pins?, limit?, offset?, node?, pin_offset?, pin_limit?, link_offset?, link_limit?)`
  — node/pin page, independently paged links, groups, parameters and whole-graph fingerprint.
- `add_node(asset_path, class | node_type, expected_fingerprint, group?, position?, dry_run?, save?)` — add a
  node by `node_type` (from `list_node_types`) or by `class`; a class needing configuration returns
  `CLASS_REQUIRES_CONFIGURATION` with `details.node_types`.
- `remove_node(asset_path, node, expected_fingerprint, dry_run?, save?)` — editor delete sequence; refuses the
  base Object node and cross-asset references (`CROSS_ASSET_EDIT`); undoable.
- `move_node(asset_path, node, expected_fingerprint, position?, parent?, dry_run?, save?)` — set position and/or
  re-link the node's Object output into an Object Group; other links on it are reported in `unlinked`.
- `link(asset_path, from, to, expected_fingerprint, replace_existing?, dry_run?, save?)` — connect
  `Node.Pin[#k]` output to input; silent rewiring returns `LINK_WOULD_REPLACE`.
- `set_node_props(asset_path, node, expected_fingerprint, props?, pin_names?, dry_run?, save?)` — edit
  reflected editable properties and editable pin names, including canonical Object Group renames.
- `compile(asset_path, options?)` — enqueue compile, returning `job_id` immediately; duplicate active compiles
  reuse it. `options` (`optimization_level`, `texture_compression`, `embedded_data_bytes_limit`,
  `min_disk_mips`, `gather_references`) are reported back as `compile_options`.
- `get_job(job_id, field?, offset?, limit?)` — compact summary or `field` page of `diagnostics`,
  `saved_packages`, `applied`, `ignored` or `components`.

Parameter writes cover bool/enum/float/color/texture/skeletal mesh/material/transform/projector and
external-type (`instanced_struct`) values; multidimensional writes are refused. Follow the
`cortex-customizable-object` skill.

---

## Automation (`automation_cmd`)

Discover and run the editor's Unreal automation tests as an asynchronous job. Cortex drives the
automation controller for the local editor worker; it never saves packages or writes reports.
`run_tests` is one-shot and cannot run inside a core batch. Follow the `cortex-automation` skill.

- `list_tests(prefix?, contains?, limit?, cursor?)` — case-insensitive full-name filters; native
  `limit` (1-200, default 50) / opaque `cursor` page (`total`, `returned_count`, `has_more`,
  `next_cursor`, `tests[]` with `full_name`, `display_name`, `test_name`, `flags`, `enabled`,
  `tags`, `source_file`, `source_line`). Disabled tests are not enumerated by the engine.
- `run_tests(filters, exclude?, timeout_seconds?, job_id?)` — `filters` is required (1-32 engine
  expressions: `StartsWith:Name`, `^Name`, `Name$`, substring, `Group:Name`, `+` alternatives;
  `exclude` uses the same syntax). Returns `{job_id, status: "running", test_count}` immediately.
  Refusals: `INVALID_FIELD` (empty/anchor/unknown-group/tag-group), `JOB_ALREADY_EXISTS`,
  `NOT_AVAILABLE` (commandlet/missing automation modules, with reason), `AUTOMATION_BUSY` (active
  automation or PIE, or cleanup draining), `NO_MATCHES`. `timeout_seconds` defaults to 300 (max
  3600). `job_id` is optional `[A-Za-z0-9._-]{1,128}` for later recovery.
- `get_run(job_id, field?, limit?, cursor?)` — compact summary (`status` `running|succeeded|failed|cancelled|timed_out`,
  `started_at`, `elapsed_seconds`, `test_count`, `counts {total, passed, failed, skipped, running, not_run}`,
  `dirty_package_count`, optional `message`) plus a page of `tests` (default) or `dirty_packages`.
  Test rows carry `state`, `duration_seconds`, `errors`, `warnings` (at most 10 each, messages
  truncated to 512 chars with `*_total` / `*_truncated`). `dirty_packages` rows are
  `{package, file, preexisting}`. Cursors are `<field>:<offset>` and must match `field`. Unknown or
  evicted ids return `JOB_NOT_FOUND`.
- `cancel_run(job_id)` — direct route only; stops a running job, waits for worker teardown, and
  returns compact partial counts (in-flight test becomes `not_run`); terminal jobs return their
  summary; duplicate pending cancel returns `INVALID_OPERATION`.
- `list_reports()` — active plus up to 32 retained terminal run summaries newest first
  (`job_id`, `status`, timestamps, `counts`, `timeout_seconds`, `dirty_package_count`).

Timeout and cancellation are cooperative while the game thread is blocked; the timeout clock starts
before synchronous test selection and discovery is capped at 30 seconds. One Cortex job at a time;
each job restores the pre-run enabled selection and refuses active PIE. The controller's
`KeepPIEOpen` setting is left unchanged, so engine completion cleanup still applies to PIE started
by tests. `list_tests` caches the listing per backend until a module load/unload; reload or restart
the editor if a newly registered test is missing.

---

## Navigation (`nav_cmd`)

Read-only navigation queries in the editor world or the active PIE world (`world`: `auto` default,
`editor`, `pie`). No command builds navigation, creates nav data or dirties a package. Points are
`[x, y, z]` arrays. Negative answers are replies with a `reason`; invalid arguments are errors.
Follow the `cortex-nav` skill and `resources/nav-development.md`.

- `get_info(world?)` — `navigation_system_present`, `is_building`, `build_locked`, `needs_rebuild`,
  `default_agent`, `supported_agents[]`, `nav_data[]` (`bounds` or `null`, Recast `tile_count` of populated
  tiles), `bounds_volumes[]` (up to 100) with `bounds_volume_count` / `bounds_volumes_truncated`.
- `project_point(point, extent?, agent?, query_filter?, world?)` — `valid`, `point`, `distance`, `extent`;
  `reason` `no_nav_data` or `no_navmesh_at_point`.
- `find_path(start, end, extent?, agent?, query_filter?, world?)` — `reachable` (complete path only),
  `partial`, `reason`, `failed_point`, `path[]` (at most 512 points, `path_truncated`), `path_length`,
  `point_count`, `start_projected`, `end_projected`.
- `random_point(origin, radius, navigable_radius?, agent?, query_filter?, world?)` — `valid`, `point`;
  reachable-from-origin sampler by default, any navigable point with `navigable_radius: true`; `reason`
  `sampling_failed` after 16 attempts.
- `test_reachable(from, to, radius?, extent?, agent?, query_filter?, world?)` — `reachable`, `partial`,
  `path_length`; `radius` accepts a partial path ending within it (`reason: "within_radius"`).

---

## AI (`ai_cmd`)

Behavior Trees, Blackboard keys and EQS queries. Every write takes `expected_fingerprint` (required
unless `dry_run`), `dry_run` and `save` (default `false`), returns the next `fingerprint`, and is
refused while PIE is active. Follow the `cortex-ai` skill and `resources/ai-development.md`.

- `list_trees(path_filter?, limit?)` — `trees[]`, `count`, `total`.
- `get_tree(asset_path, node?, include_properties?)` — `blackboard`, `has_graph`, `node_count`, nested
  `root` (`node_id`, `node_type`, `class`, `properties`, `blackboard_keys[]`, `decorators[]`,
  `services[]`, `children[]`), `unconnected[]`, `fingerprint`. Oversized replies are refused.
- `validate(asset_path)` — `valid`, `compiled`, `errors[]`, `warnings[]`.
- `get_blackboard(asset_path)` — `parent`, `keys[]` (own and inherited), `fingerprint`.
- `add_key(asset_path, name, key_type, base_class?, enum_type?, description?, category?, instance_synced?)`
- `update_key(asset_path, name, key_type?, base_class?, enum_type?, description?, category?, instance_synced?, force?)`
  and `remove_key(asset_path, name, force?)` — refuse with `HAS_REFERENCES` while the change would
  break tree nodes, unless `force`.
- `add_node(asset_path, parent, kind, class, index?, properties?)` — `kind` `composite`, `task`,
  `decorator` or `service`; `parent` is a `node_id` or `"root"`; returns `node_id` and `node`.
- `remove_node(asset_path, node)` — removes the subtree; `removed_node_ids[]`, `referenced_keys[]`.
- `move_node(asset_path, node, new_parent, index?)` — `node`, `reset_flow_abort_modes[]`.
- `set_node_properties(asset_path, node, properties)` — on `"root"` only `BlackboardAsset`.
- `list_queries(path_filter?, limit?)` — `queries[]`, `count`, `total`.
- `get_query(asset_path)` — `has_graph`, `options[]` (`node_id`, `index`, `generator`, `tests[]`,
  `disabled_tests[]`), `contexts[]`, `fingerprint`.
- `add_option(asset_path, class, index?, properties?)` — adds a generator; returns `node_id`, `node`.
- `remove_option(asset_path, option)` — with its tests; `removed_node_ids[]`.
- `add_test(asset_path, option, class, index?, properties?)` — returns `node_id`, `node`.
- `remove_test(asset_path, test)` — `removed_node_ids[]`.
- `set_query_node_properties(asset_path, node, properties)` — a test id, or an option id for its
  generator.

---

## Reflect

Reflect is reachable **two ways**:
- **Standalone MCP tools** (typed parameters): `query_class_context`, `impact_analysis`,
  `rebuild_graph_cache`, `reflect_cache_status`, `scan_project`
- **The `reflect_cmd` router** for the native commands. The former thin standalone wrappers over
  `class_hierarchy`/`class_detail`/`find_overrides`/`find_usages`/`get_dependencies`/`get_referencers`
  were removed in UnrealCortex 0.4.17 — call
  `reflect_cmd(command="class_hierarchy|class_detail|find_overrides|find_usages|get_dependencies|get_referencers", params={...})`.
  Native commands: (`reflect.class_detail`,
  `reflect.class_hierarchy`, `reflect.search`, `reflect.find_overrides`, `reflect.find_usages`,
  `reflect.get_dependencies`, `reflect.get_referencers`, `reflect.find_broken_config_paths`,
  `reflect.export_dependency_graph`, `reflect.find_name_lookups`, `reflect.find_duplicate_graphs`,
  `reflect.find_interface_implementers`, `reflect.find_type_usages`)

Standalone tools and native commands are not interchangeable:

`reflect_cmd(command="class_detail", params={...})` accepts `summary|properties|full`. The native
`reflect.class_detail` default is **`full`**, and it accepts **only** `summary`/`full` — the routed
`properties` level maps to a native full read with `functions` projected out in Python, so the former
wrapper view is preserved (including `include_inherited` passthrough). `summary` omits `properties`,
`functions` and `components`. An unknown value reaches the native validator and refuses
`INVALID_FIELD` (`Invalid detail '<x>'; expected 'summary' or 'full'`).

### Dependency map commands (project-wide, file-backed)

- **`reflect_cmd(command="get_referencers", params={...})` and config.** `reflect.get_referencers` (and the standalone `reflect_cmd(command="get_referencers", params={...})` tool) takes `asset_path`, `category`, `limit` and `include_config` (default `true`). INI references appear as rows `{package: <ini file>, type: "config", file, line, section, key}`; config rows are listed before asset rows and count toward `limit`, so a small `limit` keeps them, and `total`/`total_unfiltered` include them. The config scan reads `Config/*.ini` of the project (non-recursive) and of project plugins; it never reads `Saved/` or engine plugins.
- **`reflect_cmd` `find_broken_config_paths`** accepts no parameters. It checks every long package path and directory path in those INI files and returns `scanned_files`, `unreadable_files` (listed, never silently dropped), `checked` and `broken: [{file, line, section, key, value, path, kind}]`. A package token is broken when it neither is loaded nor exists on disk; a directory token when neither the Asset Registry nor the mapped disk directory has it.
- **`reflect_cmd` `export_dependency_graph`**: params `path_prefixes` (required array of mounted folders), `edge_kinds` (default all), `ordering_kinds` (default hard kinds) and `out_path` (required, under `Saved`/`Content`/`Config`). Edge kinds (from depends on to): `inherits`, `implements`, `calls_message`, `casts`, `spawns`, `creates_widget`, `widget_tree_child`, `listview_entry`, `level_placement` (the World asset hard-depends on the Blueprint package, or a hard referencer of its external-actor packages), `struct_use`, `enum_use`, `config`. Scheduled nodes are Blueprints, Worlds, user structs and user enums under the prefixes (`kind` `blueprint`/`world`/`struct`/`enum`); targets outside the prefixes (native `/Script/` classes, other content) are nodes flagged `external: true`, and ini files are `config_file` nodes; external, `asset` and config-file nodes are never scheduled. **Waves:** the graph over scheduled nodes is condensed into strongly connected components and each component is placed at its longest-path level, so everything a node depends on is in an earlier wave and every member of a cycle shares one wave. Only the hard kinds (`inherits`, `implements`, `struct_use`, `enum_use`, `widget_tree_child`, `listview_entry`) order the waves by default; soft kinds are still emitted as edges but order waves only when named in `ordering_kinds`. The file holds `{path_prefixes, edge_kinds, ordering_kinds, unresolved, nodes, edges: [{from, to, kind, graph?, widget?}], waves, cycles}` (plus `load_failures` when non-empty); `cycles` lists the components of size above 1. The response is `{out_path, nodes, edges_by_kind, waves: [sizes], cycles: <count>, ordering_kinds, unresolved, matched_assets, warnings}`. `unresolved` counts Blueprints with an unresolvable parent class and interface entries without a class instead of dropping them.
- **`reflect_cmd` `find_name_lookups`**: params `path_prefixes` (Blueprints to match against), optional `symbols`, optional `out_path`. It finds by-name access to Blueprint members that references cannot see: string-literal arguments of `FindFunction*`, `FindPropertyByName`, `FindFProperty`, `SetTimerByFunctionName`, `K2_SetTimer`, `CreateUFunction`, `BindUFunction` in the project's C++ (`Source/` of the game and project plugins) and Blueprint timer nodes with a literal function name. **It is literal-only:** a computed or concatenated name is not found, so an empty result is not proof of absence. Each hit is `{source: "cpp"|"blueprint", file|asset_path, line|node_id, api, name, matches}`; the result also reports `scanned_files`, `unreadable_files`, `matched_assets` and `warnings`. With `out_path` the full result goes to the file and the response is a compact summary (scalars plus the first 10 entries of each list and a `<name>_total` count).
- **`reflect_cmd` `find_duplicate_graphs`**: params `path_prefixes` (required), `min_nodes` (default 5), `similarity` (default 0.9) and optional `out_path`. **Exact groups are strict:** graphs with an identical normalised hash over node descriptors (class, member reference, non-default pin values, link topology; GUIDs, positions, comments and function local variables ignored). **Similar groups are loose:** graphs with the same name in different Blueprints whose descriptor multiset Jaccard is at least `similarity`, where references to other Blueprint classes collapse to their nearest native ancestor and Blueprint member references keep only the member name; those groups carry `loose: true`. Widget trees compare as `kind: "widget_tree"`. The response is `{exact_groups, similar_groups, blueprint_pairs: [{a, b, shared_graphs, widget_tree_similarity}], matched_assets, warnings}` sorted by size; with `out_path` the full result goes to the file and the response keeps the counts plus the first 10 of each list.

All new reflect commands accept only their declared parameters (an unknown one is refused with `INVALID_FIELD`), are read-only for assets, never save anything, and are synchronous with a 1800 s MCP router wait. An oversized inline response is refused with a suggestion to pass `out_path`.

### Interface and type inventories (project-wide, read-only)

- **`reflect_cmd` `find_interface_implementers`**: params `interface` (required: Blueprint Interface asset path, `/Script/Module.Name`, or a class name `URipX`/`RipX`; the C++ spelling `IRipX` is accepted), `path_prefixes` (required array of mounted folders), optional `include_callers` (default `true`), `function` (restrict the reported functions and the message/typed-call sites to one interface function; cast sites are not function-specific and stay), `implementer` (Blueprint asset object path under `path_prefixes`) and `out_path`. Implementers come from the Asset Registry `ImplementedInterfaces` tag, so only candidates are loaded; an inherited implementer is listed with `direct:false` and `via` naming the declaring ancestor. Per interface function the implementation is `function_graph` (`graph_name`, `graph_guid`, `entry_node_guid`, `node_count`), `event` (`graph_guid`, `entry_node_guid`, `has_body`, `subgraph_path` for a collapsed event) or `none`. With callers it lists every call site **matched by the resolved owner of the member, never by name**: `kind` `message` (`UK2Node_Message`), `typed_call` (a `UK2Node_CallFunction` whose member parent is the interface) or `interface_cast` (`UK2Node_DynamicCast`), each with `asset_path`, `graph_name`, `graph_guid`, `subgraph_path`, `node_guid`, `node_class`, `function`; a same-named function on an unrelated class is never reported. Sites whose owner cannot be resolved but whose member name is an interface function are listed under `unresolved_callers`. Result: `implementers`, `implementer_count`, `callers`, `caller_count`, `caller_assets_scanned`. With callers it also returns `referencers: {implements, calls_or_messages, other}` (asset paths): the interface package's hard referencers under `path_prefixes`, classified per asset by the evidence already computed — `implements` (declares the interface), `calls_or_messages` (holds a resolved call, message or cast site), `other` otherwise (e.g. a variable typed by the interface); an asset that both implements and calls is in both; the split ignores the `function` filter; a native interface has no content package, so `other` is always empty. With `out_path` the inline summary carries `referencers {implements_count, calls_or_messages_count, other_count}` instead. `implementer` narrows `implementers` to that asset and adds `implementer_handles` to each interface function (true when the implementer executes an implementation of it, resolved child-first up the parent chain to the declaring ancestor `via`; omitted when that ancestor cannot be resolved). `callers`, `unresolved_callers` and `referencers` stay global: interface dispatch targets are runtime values, so a call site cannot be tied statically to one implementer. A content interface narrows callers to the hard referencers of its package; **a native interface has no content package, so every Blueprint under `path_prefixes` is loaded.** `ASSET_NOT_FOUND`/`CLASS_NOT_FOUND` for an unknown interface, `INVALID_OPERATION` for a class that is not an interface, `INVALID_FIELD` for bad params.
- **`reflect_cmd` `find_type_usages`**: params `user_type` (required: UDS/UDE asset path, `/Script/Module.Name`, or a struct/enum name; `F`/`E` prefix optional), `path_prefixes` (required) and optional `out_path`. It loads the hard referencers of the type's package under the prefixes (Blueprints, user structs) or classifies them from the registry and reports `usages` by `category`: `variable` (member variable incl. array/set/map, `role` type/map_key/map_value), `local_variable`, `function_parameter` (function entry/result and custom event user pins), `pin` (any other node pin of the type, incl. enum equality, for-each-enum and enumerator-name nodes; `node_class`, `graph_guid`, `node_guid`, `pin`), `make_struct`, `break_struct`, `set_fields`, `struct_member`, `switch_enum`, `enum_literal`, `datatable_row_struct` (from the `RowStructure` tag, the table is not loaded), `data_asset` (with `via_class` for a Blueprint DataAsset class whose variables use it), `save_game` (a Blueprint deriving from `USaveGame`; `.sav` slot files are not scanned and `notes` says so) and `nested_struct`. Also `by_category`, `usage_count`, `assets_scanned`, `nodes_scanned`, `other_referencers`. Assets that cannot be loaded are listed under `load_failures` and assets beyond the node budget under `skipped_assets`, **never counted as free of the type**. Run it again against the native type after the replacement to prove no residual use of the user type.
  Errors of `find_type_usages`: `CLASS_NOT_FOUND` (no such struct or enum), `ASSET_NOT_FOUND` (asset path missing or not loadable), `INVALID_OPERATION` (neither a struct nor an enum), `INVALID_FIELD` (bad params). Both commands are synchronous with the 1800 s router wait and load every candidate Blueprint, so pass `out_path` for a project-wide result (the file holds the full result, the response a compact summary).
- **`find_usages` / `find_overrides` (interface owners):** `reflect.find_usages` matches variable and function sites by the resolved owner of the member (a message node is labelled `UK2Node_Message`), never by member name alone, so an unrelated Blueprint's same-named variable is not a usage; a function-local variable of the same name is never a class-variable usage. It resolves `K2Node_PropertyAccess` paths in Animation Blueprints segment by segment from the skeleton class and reports a matching getter as `type:call` and a matching property as `type:read` (`kind:member`, `node_class:UK2Node_PropertyAccess`, plus the joined `path`). It scans every `UBlueprint` subclass, including widget Blueprints; `scope:"derived"` for an interface owner means its implementers (registry tag). `reflect.find_overrides` on an interface returns `implementers` and a `note`; the standalone `reflect_cmd(command="find_overrides", params={...})` accepts optional `path_prefixes` for that case (a live read, not the cached one). `class_name` accepts a native class name or `/Script` path, or a Blueprint package path (`/Game/Dir/BP_Foo`), object path (`/Game/Dir/BP_Foo.BP_Foo`) or generated class path (`/Game/Dir/BP_Foo.BP_Foo_C`); `impact_analysis` forwards the same forms.
- **`truncated` / `truncated_arrays` on `out_path` summaries:** when `find_interface_implementers`, `find_type_usages`, `find_duplicate_graphs` or `find_name_lookups` is given `out_path`, the file holds the complete result and the reply keeps only the first 10 entries of each long array with a `<name>_total` count. The summary always carries `truncated` (true when any array lost entries) and `truncated_arrays` (the names of those arrays; `[]` when none), so a capped list is never mistaken for the full set.

### Other reflect read contracts

`reflect.class_hierarchy` gained `include_flat_classes` (boolean, default `false`). The default response
no longer emits `classes` (pass `include_flat_classes=true` for the flat name list). It now reports
`total_classes`, `cpp_count`, `blueprint_count`, `project_cpp_count`, `engine_cpp_count`,
`project_blueprint_count`, and a new `truncated` boolean set by the walk itself. `truncated` is the
authoritative completeness signal: the `max_results` budget is shared by the whole recursive walk
(intermediaries and deeper nodes consume it), so the emitted child count cannot prove completeness, and
there is no pagination — re-request with a larger `max_results`/`depth`. `query_class_context` derives
`children_complete = !truncated`, bounds children at `max_results=20`, and fetches the parent through a
native `detail=summary` read.

`reflect.search` response changed: `results` is unchanged, plus new `returned` (page length),
`total_matches` (every match counted even past `limit`) and `truncated` (`total_matches > returned`).
The former `total_results` — which was only the returned page length — is removed with no alias.


`reflect.find_usages` publishes `class_name` as **required** (a symbol-only call is refused with `INVALID_FIELD`)
and tags every reference with `kind`: `member` for a property/call/message reference to the searched symbol,
`type` for a cast/spawn/component class-context reference.

`reflect.class_hierarchy` merges on-disk Blueprint descendants from the Asset Registry as `loaded:false` nodes
with the same `name`/`type`/`class_path`/`asset_path` identity as resident nodes; `SKEL_`/`REINST_` classes are
filtered. Registry-only nodes are attached under their nearest emitted ancestor when `include_engine=false`
prunes the engine intermediary, so a project Blueprint under `ACharacter` still appears under `AActor`; any
record that cannot be placed is counted in `unplaced_unloaded_blueprints` with an `unloaded_blueprints_note`,
and depth-omitted descendants set `truncated`. `includes_unloaded_blueprints` is false with a note while the
registry scans, or when `include_blueprint=false`. `loaded` appears only on Blueprint nodes. Counts include
unloaded nodes; `depth`/`max_results` apply to the merged tree. `class_path` is present on every node.

---

## Convention

Resources use full router syntax: `domain_cmd(command="name", params={...})`. Agent `.md` files use bare command names (e.g., `list`) for readability.
