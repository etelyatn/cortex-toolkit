<!-- Template: injected into project CLAUDE.md or AGENTS.md by cortex-setup. Do not remove the sentinel comment or the ## Cortex Toolkit heading. -->
<!-- cortex-toolkit:v2 -->
## Cortex Toolkit

Requires running UE Editor. Read `.cortex/context.md` before first domain operation.
Config: `.cortex/config.yaml` plus optional local `.cortex/config.local.yaml` | Domain details: `.cortex/domains/`

On MCP parameter errors, fetch `core_cmd get_operation_schema` — never guess parameter names. For composite specs or workflow notes: `core_cmd capabilities {domain}`.
Rule: multiple actions on one asset -> `*_compose` (single batch call). Single operations -> `*_cmd` router.

Editor lifecycle: load the `cortex-editor` skill to start/verify/reconnect the UE editor and MCP connection. Use `cortex-setup` for onboarding, schema refresh, and next-step guidance, and `cortex-build` for compile/build requests. The AI may use `editor_cmd` for editor/PIE interaction, `core_cmd` for asset lifecycle operations, and `object_cmd` for generic reflected property describe/get/set (the long tail, instead of `run_python`).

| Domain | When to use | Skills | Key MCP Tools |
|--------|-------------|--------|---------------|
| Blueprint | Create/edit BP logic, wire nodes, variables, migrate to C++ | `cortex-blueprint` `cortex-bp-migrate` | `blueprint_cmd` `graph_cmd` `blueprint_compose` |
| Object | Generic reflected property describe/get/set | — | `object_cmd` |
| Data | DataTables, GameplayTags, balance data | `cortex-data` | `data_cmd` |
| Level | Place/move actors, organize content, sublevels | `cortex-level` | `level_cmd` `level_compose` |
| Material | Materials, parameters, shader graphs | `cortex-material` | `material_cmd` `material_compose` `material_instance_compose` |
| StateTree | Unreal StateTree assets — states, transitions, tags, validation | `cortex-statetree` | `statetree_cmd` `statetree_compose` |
| Niagara | Inspect and author Niagara systems, emitters, modules and live component parameters | `cortex-niagara` | `niagara_cmd` |
| Animation | Skeletal animation assets, notifies, curves, sections, sockets | `cortex-animation` | `anim_cmd` |
| UMG | UMG widgets — menus, HUDs, dialogs | `cortex-umg` | `umg_cmd` `widget_compose` |
| QA | PIE testing, assertions, scenario exploration | `cortex-qa` | `qa_cmd` `qa_test_step` `scenario_compose` |
| Replay | List, replay and validate human-enabled recordings in PIE, check run status, recover an uncertain start | `cortex-replay` | `replay_cmd` |
| Sequencer | Level sequences: bindings, tracks, keys, event payloads, marked frames, playback preview, readback, validation | `cortex-sequencer` | `sequencer_cmd` |
| MetaSound | Sources and patches: graph inputs/outputs, nodes, connections, literals, compile diagnostics, audition | `cortex-metasound` | `metasound_cmd` |
| CustomizableObject | Mutable objects/instances (create, parameters, update, bake) and guarded graph authoring/compile | `cortex-customizable-object` | `customizable_object_cmd` |
| Automation | Discover, run, poll and cancel Unreal automation tests; inspect errors and dirty packages | `cortex-automation` | `automation_cmd` |
| Navigation | Read-only navmesh queries: nav data and bounds, projected points, paths, reachability, random points (editor or PIE) | `cortex-nav` | `nav_cmd` |
| AI | Behavior Tree inspection, validation and node authoring, Blackboard keys, EQS query options and tests | `cortex-ai` | `ai_cmd` |
| Reflect | Class hierarchy, usages, refactor impact | `cortex-reflect` | `reflect_cmd` |
