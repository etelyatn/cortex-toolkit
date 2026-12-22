---
name: cortex-nav
description: Use when checking navigation in the Cortex nav domain - whether navmesh covers an area, projecting a point onto the navmesh, finding a path or testing reachability between two locations, sampling random navigable points, or listing nav data, agents and nav bounds volumes in the editor or PIE world.
---

# CortexNav

Answer spatial navigation questions through `nav_cmd`. Every command is read-only: it never builds
or rebuilds the navmesh, never creates nav data, opens no transaction and dirties no package. It
works in the editor world and in the active PIE world.

Read `resources/nav-development.md` before the first query. It carries the exact command contracts,
reason codes and diagnosis recipes.

## Intent Routing

- "is there navmesh here", "does the volume cover the level", "which agents exist" -> Info Mode
- "snap this point to the navmesh", "is this point on the navmesh" -> Project Mode
- "can the AI reach X", "how long is the path", "what route does it take" -> Path Mode
- "pick a random spot near here for spawning/patrol" -> Random Mode

## Info Mode

1. `nav_cmd(command="get_info", params={})`. Check `navigation_system_present`, then `nav_data[]`.
2. `bounds: null` on a nav data entry means no navmesh is generated yet; `tile_count` is the number of
   populated tiles. Compare `nav_data[].bounds` with `bounds_volumes[].bounds` to see whether a volume
   is actually covered by generated navmesh.
3. `is_building` (work queued or running), `needs_rebuild` and `build_locked` explain a stale or empty
   navmesh. Queries answer from the tiles present right now; wait for `is_building: false` before
   trusting a negative result, and rebuild navigation in the editor yourself if it never starts.
4. `supported_agents[].name` is the value for the `agent` parameter of every other command.

## Project Mode

`nav_cmd(command="project_point", params={"point": [x, y, z]})` returns `{valid, point, distance}`
for the nearest navigable location within `extent` (default: the agent's query extent; widen it when a
point floats above the floor). `valid: false` carries `reason`.

## Path Mode

1. `nav_cmd(command="find_path", params={"start": [..], "end": [..]})` projects both ends, then
   returns `reachable`, `partial`, `path_length`, `point_count` and up to 512 `path` points.
2. `reachable: false` is a normal reply. Read `reason`: `no_navmesh_at_point` (with `failed_point`
   `start` or `end`), `partial_path` (the goal is on navmesh but disconnected; `path` ends at the closest
   reachable point), `search_limit_reached` (not proof of disconnection), `path_not_found`, `no_nav_data`.
3. `nav_cmd(command="test_reachable", params={"from": [..], "to": [..], "radius": 100})` is the
   compact form; `radius` accepts a partial path that ends within it (`reason: "within_radius"`).

## Random Mode

`nav_cmd(command="random_point", params={"origin": [..], "radius": 800})` returns a point reachable
from the origin inside the horizontal radius; pass `navigable_radius: true` for any navigable point in
the radius. Results are random and unseeded. `sampling_failed` means 16 attempts found nothing: retry
or use a larger radius.

## Worlds, Agents and Filters

`world` is `auto` (PIE when running, else editor), `editor` or `pie` (`PIE_NOT_ACTIVE` without PIE).
Pass `agent` by configured name and `query_filter` as a `UNavigationQueryFilter` class (native name,
`/Script/...` path or Blueprint generated-class path). Bad arguments are errors, never silent defaults.

## What This Skill Cannot Do

Build or rebuild navigation, add or edit nav bounds volumes, modifiers or links, run async or
hierarchical queries, or override area costs per query.
