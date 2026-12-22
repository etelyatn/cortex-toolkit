# Navigation Domain Context

<!-- Navigation conventions for CortexNavigation -->

## What CortexNavigation Does

`CortexNavigation` exposes the `nav` MCP domain (`nav_cmd`) for read-only navigation queries in the
editor world or the active PIE world: nav data and agent inventory, point projection, path finding,
reachability tests and random navigable points. It never builds navigation, creates nav data or
dirties packages.

## Commands

| Command | Purpose |
|---------|---------|
| `nav.get_info` | Build state, supported agents, nav data bounds and populated tile counts, nav bounds volumes |
| `nav.project_point` | Nearest navigable point to a location |
| `nav.find_path` | Path points and length between two locations |
| `nav.random_point` | Random reachable (or merely navigable) point within a radius |
| `nav.test_reachable` | Reachability and length, with an optional acceptance radius |

## Conventions

- Negative answers are replies with a `reason` (`no_nav_data`, `no_navmesh_at_point`, `partial_path`,
  `search_limit_reached`, `path_not_found`, `within_radius`, `sampling_failed`); only invalid arguments
  are errors.
- Call `get_info` first: `bounds: null` or `tile_count: 0` means no navmesh is generated; `is_building`
  and `needs_rebuild` mean results may be stale. Rebuild navigation in the editor; queries never do.
- `world: "auto"` uses PIE when it is running, else the editor world.

## Project Notes

<!-- Record project-specific navigation conventions: agent names and sizes, nav query filter classes,
     which levels have nav bounds volumes, and expected path lengths for regression checks. -->

## Reference Checks

<!-- List standard reachability checks for this project, for example:
     - Player start -> each objective: test_reachable must be true
     - Enemy spawn points -> player start: test_reachable with radius 100
-->
