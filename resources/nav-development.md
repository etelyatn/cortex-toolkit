# Navigation Development

Guide for the `nav` domain (`nav_cmd`). Source of truth for parameters is
`core_cmd(command="capabilities", params={"domain": "nav"})`; this guide adds contracts, reasons and
recipes.

## Command Contracts

| Command | Required | Optional | Reply |
|---|---|---|---|
| `get_info` | - | `world` | `navigation_system_present`, `is_building`, `build_locked`, `needs_rebuild`, `default_agent`, `supported_agents[]`, `nav_data[]`, `bounds_volumes[]`, `bounds_volume_count`, `bounds_volumes_truncated` |
| `project_point` | `point` | `extent`, `agent`, `query_filter`, `world` | `valid`, `point`, `distance`, `extent`, `reason?` |
| `find_path` | `start`, `end` | `extent`, `agent`, `query_filter`, `world` | `reachable`, `partial`, `reason?`, `failed_point?`, `path[]`, `path_length`, `point_count`, `path_truncated`, `start_projected`, `end_projected` |
| `random_point` | `origin`, `radius` | `navigable_radius`, `agent`, `query_filter`, `world` | `valid`, `point`, `reason?` |
| `test_reachable` | `from`, `to` | `radius`, `extent`, `agent`, `query_filter`, `world` | `reachable`, `partial`, `reason?`, `failed_point?`, `path_length`, `start_projected`, `end_projected` |

Every reply also has `world` (`editor` or `pie`, the resolved mode), `agent` and `is_building`.
Points are `[x, y, z]` arrays in world centimeters. `extent` components must be in (0, 100000] and
`random_point` `radius` in (0, 100000]; larger values are refused.

## `get_info` Fields

- `nav_data[]`: `name`, `class`, `agent`, `is_default`, `is_pie`, `bounds` (`{min, max}` or `null`
  before any tile exists) and, for Recast nav data, `tile_count` (populated tiles).
- `supported_agents[]`: `name`, `radius`, `height`, `step_height` (-1 uses the nav data default),
  `can_fly`, `default_query_extent`, `nav_data_class`. Only valid agents are listed.
- `bounds_volumes[]`: `actor`, `label`, `bounds`, `supported_agents[]`. Up to 100 are listed;
  `bounds_volume_count` is the total.

## Reasons

| Reason | Meaning | Next step |
|---|---|---|
| `no_nav_data` | No navigation system or no nav data for the agent | `get_info`; add a nav bounds volume and build navigation in the editor |
| `no_navmesh_at_point` | A point is not within `extent` of the navmesh (`failed_point` names which) | Widen `extent`, move the point, or check the volume covers it |
| `partial_path` | Goal is not connected; the path ends at the closest reachable point | Inspect the last `path` point for the disconnect |
| `search_limit_reached` | Search budget ended a long query | Query a shorter leg; not proof of disconnection |
| `path_not_found` | No path and not partial | Check agent size and query filter |
| `within_radius` | `test_reachable` accepted a partial path inside `radius` | - |
| `sampling_failed` | `random_point` found no sample inside the radius in 16 attempts | Retry or widen the radius |

## Recipes

### Does navmesh cover the playable area?

1. `get_info`. Each `bounds_volumes[].bounds` is the intended coverage; `nav_data[].bounds` is the
   generated navmesh. A volume outside the nav data bounds, `bounds: null`, or `tile_count: 0` means
   nothing was generated there.
2. `project_point` at a few floor locations. `valid: false` with `no_navmesh_at_point` where the floor
   exists means a hole (floor collision, agent radius, step height or volume Z range).

### Can the AI reach the goal?

1. In PIE, read both actor locations with `level_cmd` `get_actor` (`world: "pie"`).
2. `find_path` start -> goal. A complete route has `reachable: true`; compare `path_length` with the
   expectation. `partial_path` means a disconnected island or a closed door.

### Stale or missing navmesh

`is_building: true` or `needs_rebuild: true` means the answer may be out of date. In PIE the editor
world reports `build_locked: true` while the game runs. The queries never trigger a build.

## Limits

Editor world and `GEditor->PlayWorld` only (a PIE client world without client-side navigation reports
`navigation_system_present: false`). Results use the navmesh as currently generated. There is no navmesh
build, volume authoring, async or hierarchical path query, or per-query area cost override.
