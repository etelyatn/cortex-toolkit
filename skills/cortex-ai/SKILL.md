---
name: cortex-ai
description: Use when inspecting, validating or editing Unreal Behavior Trees and Blackboard keys, or reading EQS Environment Queries, through the Cortex ai domain - tree hierarchy and node ids, adding, moving, removing or configuring composite, task, decorator and service nodes, adding, retyping or removing blackboard keys, broken key references, and EQS generators, tests and contexts.
---

# CortexAI

Work on AI assets through `ai_cmd`. One router covers Behavior Trees, Blackboards and EQS; EQS is
read-only. Reads change nothing. Writes need a fingerprint, open one editor transaction and do not
save unless `save: true`.

Read `resources/ai-development.md` before the first write. It carries the exact command contracts,
response fields, refusal codes and recipes.

## Intent Routing

- "what does this tree do", "which nodes use key X", "is this tree broken" -> Inspect Mode
- "add/move/remove a task, decorator, service or composite", "change a node's settings", "assign a
  blackboard" -> Tree Edit Mode
- "add/retype/remove a blackboard key", "what keys exist" -> Blackboard Mode
- "what does this EQS query score", "which contexts does it use" -> EQS Mode

## Inspect Mode

1. `ai_cmd(command="list_trees", params={"path_filter": "/Game/AI"})`.
2. `ai_cmd(command="get_tree", params={"asset_path": "/Game/AI/BT_Enemy"})` returns `blackboard`,
   `has_graph`, the nested `root` with `node_id`, `class`, `decorators`, `services`, `children` and
   `blackboard_keys`, plus `fingerprint`. For a large tree pass `include_properties: false`, or
   `node` with a `node_id` to read one subtree.
3. `ai_cmd(command="validate", params={"asset_path": "/Game/AI/BT_Enemy"})` returns `valid`,
   `compiled`, `errors[]` and `warnings[]`.

## Tree Edit Mode

1. Read with `get_tree`; keep the `node_id` values and the `fingerprint`.
2. Preview: run the write with `dry_run: true`. It reports refusals and the current `fingerprint`.
3. Apply the same params with `expected_fingerprint` and without `dry_run`. Every write returns the
   next `fingerprint`; chain it into the following write.
4. Read back with `get_tree` and run `validate`. Save only on explicit authority (`save: true` on the
   write).

- Commands: `add_node`, `move_node`, `remove_node`, `set_node_properties`.
- `parent` / `new_parent` is a `node_id` or `"root"`. `root` takes one composite, and
  `set_node_properties` on it takes only `BlackboardAsset`.
- Children run left to right in `index` order. Under `SimpleParallel`, index 0 is the main task and
  index 1 the background branch.
- A blackboard key selector takes the key name. A value-or-key property takes a literal or
  `{"Key": "<name>"}`.
- A tree with `has_graph: false` and nodes has no ids: open and save it in the Behavior Tree editor
  first.

## Blackboard Mode

1. `ai_cmd(command="get_blackboard", params={"asset_path": "/Game/AI/BB_Enemy"})` lists own and
   inherited keys (`is_inherited`) and the `fingerprint`.
2. Preview `add_key`, `update_key` or `remove_key` with `dry_run: true`, then apply with
   `expected_fingerprint`.
3. `HAS_REFERENCES` lists the trees, nodes and properties using the key. Retarget those nodes first.
   Use `force: true` only after the user accepts the listed breakage.
4. References held by Blueprint graphs or C++ literals are not detected: search them before removing
   or renaming-by-replacement.

## EQS Mode

`ai_cmd(command="list_queries", params={})`, then
`ai_cmd(command="get_query", params={"asset_path": "/Game/AI/EQS_FindCover"})` returns `options[]`
with `generator`, `tests`, `disabled_tests` and the query-wide `contexts`.

## What This Skill Cannot Do

Create Behavior Tree or Blackboard assets, rename blackboard keys, author composite-decorator logic,
edit injected subtree nodes, author EQS queries, or debug a running tree in PIE. Writes are refused
while PIE is active.
