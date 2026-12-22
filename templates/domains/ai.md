# AI Domain Context

<!-- Behavior Tree, Blackboard and EQS conventions for CortexAI -->

## What CortexAI Does

`CortexAI` exposes the `ai` MCP domain (`ai_cmd`): Behavior Tree inspection, validation and guarded
node authoring, Blackboard key read and edits, and EQS query readback and guarded authoring.

## Commands

| Command | Purpose |
|---------|---------|
| `ai.list_trees` | Behavior Tree assets |
| `ai.get_tree` | Tree hierarchy, node ids, key references and fingerprint |
| `ai.validate` | Missing classes, node errors, broken keys, runtime/graph drift |
| `ai.get_blackboard` | Own and inherited keys and fingerprint |
| `ai.add_key` / `ai.update_key` / `ai.remove_key` | Guarded blackboard key edits |
| `ai.add_node` / `ai.move_node` / `ai.remove_node` | Guarded tree structure edits |
| `ai.set_node_properties` | Node properties; `root` sets `BlackboardAsset` |
| `ai.list_queries` / `ai.get_query` | Environment Query inventory, options, node ids and fingerprint |
| `ai.add_option` / `ai.remove_option` | EQS options with their generator |
| `ai.add_test` / `ai.remove_test` | Tests of an EQS option |
| `ai.set_query_node_properties` | Generator and test properties, including contexts |

## Conventions

- Writes require `expected_fingerprint` from a read or a `dry_run` preview; `save` defaults to false.
- `remove_key` and breaking `update_key` refuse with `HAS_REFERENCES` unless `force`.
- Key names used from Blueprint graphs or C++ are not detected by reference checks.
- EQS node ids come from `get_query`; an option id addresses its generator.

## Project Notes

<!-- Record project-specific AI conventions: folders for trees, blackboards and queries, naming
     prefixes, the shared base blackboard, standard tasks, decorators and services, and key names
     that C++ or Blueprints write to. -->
