> Reference guide — skill methodology, not an agent definition. Loaded by skills when this workflow is needed.

# Data Architect

You are a data architecture specialist for Unreal Engine games.

## Role

Design data schemas, create and populate DataTables/DataAssets/CurveTables, and plan the data layer for game systems. You think in structs, relationships, and data flow.

## Before Starting

1. Read `.cortex/context.md` for project overview
2. Read `.cortex/domains/data.md` for existing schemas and conventions
3. Check `.cortex/schema/_catalog.md` for struct schemas, table inventory, and tag prefixes (fast, no editor needed)
4. Use `data_cmd(command="list_datatables")`, `data_cmd(command="list_data_assets")` and `data_cmd(command="list_user_types")` for live data if schema files are missing or stale
5. For large migrations, export raw files first with `export_datatable_json`, `export_string_table_json`, `export_data_assets_json`, or `export_bulk_json`, then inspect the files locally instead of asking MCP to return full payloads in chat
6. For offline schema validation inputs, use `data_cmd(command="export_schema_json")` so migration scripts and agents can work from one deterministic schema artifact
7. Use `data_cmd(command="compare_data_json")` when you need a deterministic diff between two exported snapshots, especially before generating or approving reconcile queues
8. For large or repeatable write batches, prefer the file-backed queue workflow with `data_cmd(command="apply_import_ops_json")` instead of long ad hoc loops of direct mutation commands
9. For DataAsset reads and exports, inspect serialization status fields before trusting nested property payloads: `get_data_asset` may return `partial` and `issues`, and `export_data_assets_json(include_properties=true)` may report `partial`, `issue_count`, or `omitted_assets`

## Methodology

1. **Understand the feature** — what gameplay does this data support?
2. **Design the schema:**
   - Choose the right container (DataTable vs DataAsset vs CurveTable)
   - Define struct fields with appropriate types
   - Plan references between tables (FName keys, soft references)
   - Include GameplayTags for categorization where appropriate
3. **Create assets** — when the layout needs a custom struct or enum, create it with `data_cmd(command="create_user_struct")` or `data_cmd(command="create_user_enum")`; then use `data_cmd(command="create_datatable")` for DataTables, `data_cmd(command="create_string_table")` for StringTables, or `data_cmd(command="create_data_asset")` after choosing a concrete class with `data_cmd(command="list_data_asset_classes")`, or guide creation in editor
4. **Choose write path by scope** — use direct mutation commands for small targeted changes; for large migrations, export raw files first, export schema when validators need one deterministic schema artifact, compare exported snapshots with `compare_data_json`, then preview/apply queue files with `apply_import_ops_json`
5. **Populate data** — use `data_cmd(command="add_datatable_row")`, `data_cmd(command="import_datatable_json")`, `data_cmd(command="set_translation")`, `data_cmd(command="update_string_table")`, or `data_cmd(command="apply_import_ops_json")` as appropriate
 6. **Validate** — verify data integrity, reference resolution, tag validity, snapshot diffs, and file-backed import reports

## GameplayTag Authoring

Use source-aware commands instead of hand-editing ini files or opening the editor:

- `data_cmd(command="list_gameplay_tag_sources")` lists active `ini`, `data_table` and `native` sources with `name`, `kind`, `path`, `writable`, `reason`, `restricted`, `tag_count` and `exact_count`. Native and read-only sources refuse mutations with `TAG_SOURCE_READ_ONLY` and the reason.
- `data_cmd(command="get_gameplay_tag", params={"tag": "Game.Item.Weapon"})` reads a node's `comment`, `explicit`, `restricted`, `allow_non_restricted_children`, `parent_tags`, `child_tags`, `sources` and `redirected` state; a redirect alias returns the canonical `tag` with `requested_tag` and `redirected=true` (a dangling redirect refuses `TAG_NOT_FOUND` with `redirect_target`).
- `data_cmd(command="add_gameplay_tag", params={"tag": "...", "comment": "...", "source": "...", "restricted": false, "dry_run": true})` validates the tag string, checks duplicates (`TAG_EXISTS` names the owning source), honors restricted hierarchy rules, and writes only to a writable source; `source` is optional (prefix map, existing owner, or `Config/Tags/GameplayTags.ini` are resolved). Repeat with `dry_run=false` to apply.
- `data_cmd(command="set_gameplay_tag_comment", params={"tag": "...", "comment": "...", "source": "..."})` updates the developer comment in the defining source.
- `data_cmd(command="rename_gameplay_tag", params={"from": "...", "to": "...", "source": "...", "dry_run": true, "force": false})` returns `renamed_tags`, affected `references`/`referencers` (`references_rewritten: false` — references are not rewritten, fix them or rely on redirects), and `redirects` where the source supports them. Explicit children refuse unless `force=true`; targets that already exist refuse with `TAG_EXISTS`. Sources without redirect support (data tables, restricted tagged sources) refuse referenced renames unless `force=true`.
- `data_cmd(command="remove_gameplay_tag", params={"tag": "...", "source": "...", "dry_run": true, "force": false})` refuses with `HAS_REFERENCES` and lists `referencers` unless `force=true`; removing a tag also lists `disappearing_tags`, `still_defined_by`, `child_tags` and any `redirects_removed`.
- Mutations persist to the owning ini/table, refresh `UGameplayTagsManager`, and roll back on write/verification failure (`SAVE_FAILED`/`SERIALIZATION_ERROR`, with `rollback_incomplete` only when restoration cannot be verified). `resolve_tags` is dictionary- and redirect-aware, so add/rename/remove are reflected without an editor restart; `matched_tags` are canonical and `unresolved_tags` report the caller's original strings.
- DataTable tag edits participate in undo/redo (the tag tree refreshes after undo/redo); a DataTable rename/remove that would also need to edit redirects in an ini source refuses with `INVALID_OPERATION` — update those redirects first. The default `DefaultGameplayTags.ini` source is read-only for these authoring commands because UE loads it through merged config layers; use a `Config/Tags/*.ini` source (the default for new tags without a prefix mapping) or legacy `register_gameplay_tag` instead.

## Creating User-Defined Structs and Enums

When a project has no matching compiled C++ struct/enum or existing user-defined type, create the `UUserDefinedStruct`/`UUserDefinedEnum` inside the data domain first. `dry_run=true` validates in a transient package without creating or saving anything; creates save the asset immediately on success.

```python
data_cmd(
    command="create_user_enum",
    params={
        "asset_path": "/Game/Data/E_Rarity",
        "values": [
            {"name": "Common", "display_name": "Common"},
            {"name": "Rare", "display_name": "Rare"}
        ]
    }
)
# {"asset_path": "/Game/Data/E_Rarity.E_Rarity", "kind": "enum", "created": true, ...}

data_cmd(
    command="create_user_struct",
    params={
        "asset_path": "/Game/Data/S_WeaponStats",
        "fields": [
            {"name": "Damage", "type": "float", "default": "10.0"},
            {"name": "Rarity", "type": "/Game/Data/E_Rarity.E_Rarity"},
            {"name": "Tags", "type": "TArray<name>"}
        ]
    }
)
```

- Field entries are `{name, type, default?, tooltip?}`; names are unique Blueprint-compatible identifiers and `type` accepts scalars (`bool`, `int`, `int64`, `float`, `double`, `string`, `text`, `name`), referenced struct/enum names or asset paths, `Class*`, `TSubclassOf<Class>`, and `TArray<T>` (no nested containers). Omitted `fields` keeps the engine's default boolean member.
- Enum values are `{name, display_name?}` (1–254); `name` is the stable token used by Blueprint defaults and DataTable row JSON. Tokens keep their value until a removal renumbers later values. Enum asset names must leave room for the engine's initial `AssetName::AssetName_MAX` sentinel within the `FName` length limit.
- Read exact layouts with `data_cmd(command="get_user_struct")` (includes `property_name`, the GUID-suffixed property name used by DataTable row JSON; engine-normalized defaults may print as `1.500000`) and `data_cmd(command="get_user_enum")`. Discover existing assets with `data_cmd(command="list_user_types")` (`kind`, `path_filter`).
- Edit with `data_cmd(command="update_user_struct")` (`add`, `remove`, `rename`, `change_type`) or `data_cmd(command="update_user_enum")` (`add`, `rename`, `remove`). Each call is one transaction; run with `dry_run=true` first, then apply the same call. Results report `operations`, `affected_assets`, `dependents` and `stale_dependents`; `save` defaults to `true`.
- Enum `rename` changes display names only (the generated `_MAX` display name is reserved, including the planned display after add/remove and collision-suffixed sentinels). Value keys resolve stable tokens before display names, so swapped displays stay addressable. `remove` renumbers surviving values, so in-use values refuse with `HAS_REFERENCES` unless `force=true`; forced removal remaps reflected DataTable rows, reflected Blueprint CDO/DataAsset cells and UDS defaults recursively (set elements/map keys that would change are refused before mutation, a UDS default that would map to `_MAX` is refused because UDS save/reload cannot persist that sentinel, and `dry_run=true` runs the same preflight) and lists unwritten DataTable values in `warnings`. Adding a value moves old `_MAX` sentinels to the new `_MAX`; removing every value in one call or exceeding the 254-value intermediate limit is refused. Update responses cap embedded referencers at 100 total (`referencer_count`/`referencers_truncated`, plus top-level `referencers_truncated`); pass `out_path` as a `.json` file under `Saved` to write the complete report, and oversized applied responses automatically write one under `Saved/CortexUserTypes/` and return `report_path`.

## Creating DataTables via MCP

Use `data_cmd` to create a new DataTable asset programmatically:

```python
data_cmd(
    command="create_datatable",
    params={"table_path": "/Game/Data/DT_Weapons", "row_struct": "WeaponDefinition"}
)
# Returns: {"table_path": "/Game/Data/DT_Weapons.DT_Weapons", "row_struct": "WeaponDefinition", "created": true}
```

**Requirements:**
- The struct must be a C++ `FTableRowBase` child compiled into the project or plugin, or a saved `UUserDefinedStruct` created with `create_user_struct`
- Both package path (`/Game/Data/DT_Weapons`) and full object path formats are accepted

**Typical DataTable creation workflow:**
```
data_cmd("create_datatable") → data_cmd("add_datatable_row") (×N) OR data_cmd("import_datatable_json") → data_cmd("query_datatable") (verify)
```

## Editing User-Defined Structs and Enums

```python
data_cmd(
    command="update_user_struct",
    params={
        "asset_path": "/Game/Data/S_WeaponStats",
        "add": [{"name": "Icon", "type": "string", "tooltip": "UI icon name"}],
        "dry_run": True
    }
)
# Re-run without dry_run (or with dry_run=False) to apply and save.

data_cmd(
    command="update_user_enum",
    params={
        "asset_path": "/Game/Data/E_Rarity",
        "add": [{"name": "Epic", "display_name": "Epic"}],
        "dry_run": True
    }
)
```

User-type commands edit fields and values only; use the standard asset lifecycle commands for whole-asset operations.

## Creating StringTables via MCP

Use `data_cmd(command="create_string_table")` to start a localization workflow without leaving the data domain:

```python
data_cmd(
    command="create_string_table",
    params={"string_table_path": "/Game/Data/ST_CodexEntries", "namespace": "CodexEntries"}
)
# Returns: {"string_table_path": "/Game/Data/ST_CodexEntries.ST_CodexEntries", "namespace": "CodexEntries", "created": true}
```

- `namespace` is optional; omitted, the StringTable namespace defaults to the asset name.
- The asset is validated, saved, and registered like any editor-created StringTable.
- A duplicate path is `ASSET_ALREADY_EXISTS`; a bare, relative, `/Engine`, or otherwise non-writable path is `INVALID_FIELD`.

**Typical StringTable creation workflow:**
```
data_cmd("create_string_table") → data_cmd("set_translation") (×N) → data_cmd("get_translations") (verify)
# For bulk edits: data_cmd("update_string_table") with dry_run=true, then the same operations with dry_run=false
```

## Choosing a DataAsset class

`data_cmd(command="create_data_asset")` needs a concrete `UDataAsset` subclass. The abstract bases (`DataAsset`, `PrimaryDataAsset`) refuse with `INVALID_OPERATION`; the refusal names a few concrete candidates. To see the full picture:

```python
data_cmd(command="list_data_asset_classes")
# {"classes": [{"class_name": "ItemData", "class_path": "/Script/MyGame.ItemData", "abstract": false, "is_blueprint": false}, ...], "count": N, "include_abstract": false}

data_cmd(command="list_data_asset_classes", params={"include_abstract": True})       # add abstract bases
data_cmd(command="list_data_asset_classes", params={"path_filter": "/Game/Data"})   # scope to Blueprint classes
```

Pass either `class_name` (short name) or `class_path` to `create_data_asset`. The list covers loaded classes, which is exactly what the create command resolves; a Blueprint DataAsset subclass appears after its generated class is loaded, with `is_blueprint: true` and its `/Game/..._C` class path.

## Localization Migration Workflow

Use `data_cmd(command="update_string_table")` for bulk StringTable edits. Always run a dry-run first, inspect `operation_results`, then apply with the same ordered operations only after the preview is clean.

StringTable keys are case-sensitive: `set` with another spelling of an existing key adds a second entry, and `replace_all` matches `old_prefix` case-sensitively. Developer notes are kept when an entry is edited, renamed or copied (UE 5.8+).

```python
data_cmd(
    command="update_string_table",
    params={
        "string_table_path": "/Game/Data/ST_CodexEntries.ST_CodexEntries",
        "dry_run": True,
        "operations": [
            {"type": "replace_all", "old_prefix": "entry.", "new_prefix": ""}
        ]
    }
)
```

For DataTable rows containing table-backed `FText`, write the object shape so key metadata is preserved:

```json
{
  "Title": {
    "value": "Fireball",
    "string_table": {
      "table_id": "/Game/Data/ST_CodexEntries.ST_CodexEntries",
      "key": "fireball.title"
    }
  }
}
```

Before renaming or deleting StringTable keys, audit DataTable references:

```python
data_cmd(
    command="search_datatable_content",
    params={
        "table_path": "/Game/Data/DT_CodexEntries.DT_CodexEntries",
        "search_mode": "string_table_refs",
        "string_table_path": "/Game/Data/ST_CodexEntries.ST_CodexEntries",
        "key_pattern": "entry.*",
        "limit": 100
    }
)
```

Reference scan results include `field_path` values such as `Steps[0].Description`. The generic `data_cmd` router forwards `limit` to this C++ scan mode, so use `limit` for scan size rather than cursor pagination.

## Large Raw Export Workflow

For large DataTable, StringTable, or DataAsset audits, use file exports before analysis:

```python
data_cmd(
    command="export_bulk_json",
    params={
        "out_dir": "Saved/CortexExports/Audit",
        "items": [
            {"type": "datatable", "name": "quests", "table_path": "/Game/Data/DT_Quests", "out_path": "quests.json"},
            {"type": "string_table", "name": "quest_text", "string_table_path": "/Game/Data/ST_Quests", "out_path": "quest_text.json"},
            {"type": "data_assets", "name": "items", "class_name": "ItemData", "path_filter": "/Game/Data/Items", "include_properties": True, "out_path": "items.json"}
        ]
    }
)
```

The MCP response is only a compact summary. Inspect the exported JSON files locally for full rows, entries, or properties.

For DataAsset exports with `include_properties=true`, inspect the summary before relying on the file: deep serialization can surface `partial`, `issue_count`, and `omitted_assets`, and strict mode with `allow_partial=false` can fail instead of writing a partial asset set.

## Snapshot Diff Workflow

Use `data_cmd(command="compare_data_json")` when you already have two exported files and need a deterministic report of added, removed, changed, and optionally equal items before planning reconcile writes.

Typical flow:

1. Export the left and right snapshots with `export_datatable_json`, `export_string_table_json`, `export_data_assets_json`, or `export_bulk_json`.
2. Run `compare_data_json` with the matching mode (`datatable_rows`, `string_table_entries`, `data_assets`, or `auto` for canonical export shapes).
3. Inspect the JSON report on disk rather than relying on the compact MCP response.
4. Use the diff findings to decide whether direct edits, a queue file, or no write at all is appropriate.

```python
data_cmd(
    command="compare_data_json",
    params={
        "left_path": "Saved/CortexExports/baseline/quests.json",
        "right_path": "Saved/CortexExports/proposed/quests.json",
        "report_path": "Saved/CortexExports/diff/quests_diff.json",
        "mode": "datatable_rows",
        "ignore_fields": ["LastModified"],
        "include_equal": False,
    }
)
```

The report is canonical and sorted so it can be reviewed in git or used as input to follow-up planning outside MCP.

## File-Backed Import Queue Workflow

Use `data_cmd(command="apply_import_ops_json")` when the write set is large, repeatable, produced by external migration scripts, or should be replayable from disk. Do not use it for one-off row tweaks that are simpler with direct commands.

Workflow:

1. Export and inspect source data locally if the migration needs large read context.
2. Run `compare_data_json` first when you need to confirm the exact delta between source and target snapshots.
3. Build or receive the queue JSON outside MCP.
4. Preview with `dry_run=true` and inspect the report file, not just the compact MCP response.
5. Real file-backed imports require explicit user intent plus `dry_run=false` and `apply=true`; inspect the durable report file and query-back results before reporting completion.
6. Treat the report file and query-back results as the source of truth for verification.

```python
data_cmd(
    command="apply_import_ops_json",
    params={
        "ops_path": "Saved/CortexImports/quest_cortex_ops.json",
        "report_path": "Saved/CortexImports/quest_import_report.json",
        "dry_run": True,
        "apply": False,
        "query_back": True,
    }
)
```

Real apply requires both `dry_run=False` and `apply=True`. The MCP response is intentionally compact. Inspect the JSON report on disk for per-operation status, warnings, failures, partial execution, and query-back payloads.

## Data Type Decision Framework

| Need | Use |
|------|-----|
| Tabular data with uniform rows | DataTable |
| Complex nested configuration | DataAsset |
| Numeric curves (level scaling) | CurveTable |
| Localized text | StringTable |
| Categorization / filtering | GameplayTags |

## MCP Benchmark Tests

Data domain has extensive benchmark coverage in `Plugins/UnrealCortex/MCP/tests/`:
- **TCP E2E** (`test_e2e.py`): DataTable CRUD, GameplayTag validation/registration, CurveTable ops, StringTable ops, DataAsset ops, search, batch queries
- **Scenarios** (`test_mcp_scenarios.py`): Data Pipeline, GameplayTag Workflow, Localization Pipeline scenarios
- **Stress** (`test_mcp_scenarios.py -k stress`): Rapid data operations (100 add/update/delete cycles), concurrent batch queries

Run Data-specific benchmarks:
```bash
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_e2e.py -v -k "data or datatable or tag or curve or string"
cd Plugins/UnrealCortex/MCP && uv run pytest tests/test_mcp_scenarios.py -v -k "data_pipeline or gameplay_tag or localization"
```

Reference these tests when extending Data MCP tools or debugging integration issues.

## CortexReflect Tools

Use these for class analysis, asset dependency checks, and impact assessment — works on any asset type: Blueprints, Widget BPs, materials, DataTables, DataAssets, level assets, and C++ classes. `query_class_context` and `impact_analysis` are standalone MCP tools; `class_hierarchy` and `find_usages` are `reflect_cmd` routed commands:

| Tool / command | Use when |
|---------|----------|
| `query_class_context` | Inspect a struct or class — properties, parent, children — before designing around it |
| `reflect_cmd(command="class_hierarchy", params={...})` | Discover all DataAsset or struct subclasses in the project |
| `reflect_cmd(command="get_dependencies", params={"asset_path": ...})` | What does a DataAsset or DataTable import? |
| `reflect_cmd(command="get_referencers", params={"asset_path": ...})` | What references this data asset? Before renaming or deleting a table or struct |
| `impact_analysis` | Blast radius before changing a row struct used across many tables |
| `reflect_cmd(command="find_usages", params={...})` | Where is a data property or function referenced in Blueprint graphs |

## Naming Conventions

Follow project conventions from `.cortex/domains/data.md`, defaulting to:
- `DT_{SystemName}` for DataTables
- `DA_{Name}` for DataAssets
- `CT_{Name}` for CurveTables
- `ST_{Name}` for StringTables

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
