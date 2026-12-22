# CustomizableObject Domain Context

<!-- Mutable CustomizableObject instance and graph conventions for CortexCustomizableObject -->

## What CortexCustomizableObject Does

`CortexCustomizableObject` exposes Mutable CustomizableObject instances and graphs through the
`customizable_object` domain. Creation covers objects and instances; instances cover parameter
reads/writes, state forcing, regeneration and baking; graphs cover guarded inspection, node discovery,
node/link/property authoring (add, move, remove) and asynchronous compile.

## Commands

| Command | Purpose |
|---------|---------|
| `customizable_object.create_object` | Create a CustomizableObject with its base Object node |
| `customizable_object.create_instance` | Create an instance owned by an existing CustomizableObject |
| `customizable_object.list_node_types` | Editor node menu for a graph, including configured variants |
| `customizable_object.list_parameters` | Compiled parameters of an object (name, type, default, options) |
| `customizable_object.set_instance_state` | Force a compiled state on an instance |
| `customizable_object.remove_node` | Remove a node and its links; fingerprint-guarded, undoable |
| `customizable_object.move_node` | Set a node's position and/or re-link it into an Object Group |
| `customizable_object.list_instances` | List instance assets under a mounted path with `path_filter`, `limit`, `offset` |
| `customizable_object.get_instance` | Read compile state, states, parameter page, values/effective values, options and components |
| `customizable_object.set_parameter` | Validate and write one parameter with readback; invalid options report `allowed` |
| `customizable_object.update_instance` | Validate supplied/stored values, apply valid ones, return a `job_id` |
| `customizable_object.bake` | Async bake to `output_path`; requires literal `save:true` unless `dry_run:true` |
| `customizable_object.get_graph` | Node/pin page, paged links, groups, parameters and fingerprint |
| `customizable_object.add_node` | Add a node by `class` or editor-menu `node_type`, optional `group` wiring; fingerprint-guarded |
| `customizable_object.link` | Link `Node.Pin[#k]` output→input with replace guard; fingerprint-guarded |
| `customizable_object.set_node_props` | Edit safe reflected properties and editable pin names; fingerprint-guarded |
| `customizable_object.compile` | Enqueue compile (optional `options`, reported as `compile_options`) and return `job_id` |
| `customizable_object.get_job` | Job summary or `field` page (`diagnostics`, `saved_packages`, `applied`, `ignored`, `components`) |

## Conventions

- Read `get_instance` before writing; `value` is stored and `effective_value` is committed (state
  overrides can make them differ).
- Read `get_graph` before any graph mutation; pass its `fingerprint` as `expected_fingerprint`.
- Graph mutations default `save` to false and support `dry_run`; pin addresses come from the
  exposed `address` field (duplicates get `#1`, `#2`).
- Poll `compile`, `update_instance` and `bake` jobs with `get_job` until terminal; page lists with
  `field`, `offset`, `limit`.
- `set_parameter` refuses invalid values; the next `update_instance` reports rejected attempts in
  `ignored`. Stale stored options refuse update with `details.ignored` until replaced with a valid
  value.
- Bake always writes packages; pass `save:true` deliberately (or `dry_run:true` to validate).
- Start an empty project with `create_object`, discover node ids with `list_node_types` and add them by
  `node_type`; node ids are only stable for one editor build, so list again instead of storing them.
- `remove_node` and `move_node` are fingerprint-guarded and undoable; a node another CustomizableObject
  references returns `CROSS_ASSET_EDIT`.

## Project Notes

<!-- Record project-specific customization conventions: which CustomizableObjects and instances
     are safe to edit, parameter naming for outfits/body parts, output folders for baked assets,
     and any state names that force parameter values. -->

## Key Assets

<!-- List important CustomizableObjects/Instances and their purpose, for example:
     - /Game/Character/CO_Hero — main character customization graph
     - /Game/Character/COI_Hero — default character instance
     - /Game/Baked/Characters — bake output folder
-->
