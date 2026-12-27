# QA Patterns

Bug detection patterns and classification for exploratory and scenario-driven gameplay testing.

## Severity

- `CRITICAL`: crashes, deadlocks, data corruption, progression blockers.
- `MAJOR`: core mechanic failure, frequent errors, unusable flow.
- `MINOR`: visual issues, minor placement/state inconsistencies.

## Common Checks

- Player below kill Z or outside playable bounds.
- Required interaction has no state change after valid input.
- Wait condition timeouts for expected gameplay transitions.
- Repeated error logs during scenario execution.
- Frame rate drops below defined threshold for sustained periods.

## Log Evidence and `log_coverage`

Log-based findings come from `qa_test_step` / `scenario_compose`, which attach a per-step and summary
`log_coverage` object (`{complete, lost_before_cursor, window_end_cursor, count, cause}`). It is built
on a single one-shot finite `editor.get_recent_logs` window — a `count_only` baseline watermark, then
`since_cursor` with a pinned `until_cursor`, `limit=200`, page cap 50 — with **no retry or poll**.

- `complete=true` — the whole window was read; a missing error is evidence of absence.
- `complete=false` — coverage is unknown. `cause` names the limiting factor: front eviction
  (`lost_before_cursor`), an MCP/native size refusal, a read failure, non-advancing pagination, a
  missing watermark, or the page cap. Never report "no errors" from an incomplete window; report the
  gap and, if a specific error is suspected, re-run with a tighter filter (severity/category) or a
  smaller window.

Severity detection reads `entries[].severity` (canonical lowercase `log|warning|error`) from
`editor.get_recent_logs`; the removed `logs[].level` field and the `"Error:"` text heuristic are no
longer used. The standalone `get_recent_logs` tool only exposes `severity`, `since_seconds`,
`since_cursor`, `category` — use `editor_cmd` for `until_cursor`/`limit`/`count_only` and the
case-insensitive message filter `contains`.

## Input-Driven Testing Patterns

**Single interaction:** Use `qa_cmd(command="interact")` — it handles look-at + key press + timeout in one call. `look_at` aims from the player's camera viewpoint and reports `view_origin`.

**Cursor-driven gameplay:** `inject_mouse` `move` now places the real OS cursor when the screen point is inside the PIE viewport, so Slate/UMG hover persists (`cursor_moved` confirms it). Code that reads the OS cursor through the scene viewport (`GetMousePosition`, deprojection) should use `set_pie_cursor` with viewport pixels from `umg.get_live_widgets` geometry, or a Cortex Replay recording (`resources/replay-workflow.md`).

**World-space `UWidgetComponent` UI:** Use `qa_cmd(command="interact_widget", params={"actor": ..., "action": "click", "widget_name": ...})` (or local `"x"`/`"y"` and `"component"` when an actor has multiple `WidgetComponent`s) for actions `click`, `press`, `release`, `hover`, and `scroll` (`scroll_delta`), with `"button"` (`left`/`right`/`middle`).

**Sound parity (which sounds start, and when):** `qa_cmd(command="start_sound_recording")`, drive the sequence, then `qa_cmd(command="stop_sound_recording")` returns every sound start in order with `time_seconds`; it catches 2D one-shots that have no audio component and is not a sampler. For widget state over the same sequence use `umg_cmd(record_live_widgets, widget_class=..., duration=..., paths=[...])` (it blocks for the window, so start the sequence from the game or another client). Diff two runs by `sound` and `path`.

**Call parity (same calls, arguments and frames):** when a call leaves no readable state (a callee's tick rewrites the value), `qa_cmd(command="start_call_watch", params={"class": "/Script/Engine.Actor", "functions": ["SetActorHiddenInGame"]})`, run the sequence in PIE, then `qa_cmd(command="stop_call_watch")` returns each call with `target`, `frame` (relative to `start_frame`), `world_time_seconds`, `caller` and `args`. Diff two runs by `function`, `target` and `args`. Read `limitations` in the start reply: a Blueprint function called from Blueprint script and a direct C++ call are invisible, so watch the native function the Blueprint calls or the event native code raises.

**Hold mechanics (charge, sprint, aim):**
```
editor_cmd(command="inject_input_sequence", params={
  steps: [
    {at_ms: 0,    kind: "key", key: "LeftShift", action: "press"},
    {at_ms: 2000, kind: "key", key: "LeftShift", action: "release"}
  ]
})
```
Follow with `qa_cmd(command="observe_state")` to confirm stamina drain, sprint state, etc.

**Combo / timed sequence:**
```
editor_cmd(command="inject_input_sequence", params={
  steps: [
    {at_ms: 0,   kind: "key", key: "R",              action: "tap"},
    {at_ms: 500, kind: "key", key: "LeftMouseButton", action: "tap"}
  ]
})
```

**Input failure signatures:**
- `press_handled: true` / `handled: true` but no game state change → input reached Slate but was not bound / no game mode active
- `PIE_NOT_ACTIVE` error → PIE stopped or was never started
- `INVALID_FIELD` error → bad key name or action string (fix the scenario)
- `qa_cmd(command="wait_for")` timeout after input → mechanic not responding; file as MAJOR

**Known limitation:** `editor_cmd(command="inject_key", ...)` and `editor_cmd(command="inject_input_sequence", ...)` only confirm Slate dispatch, not game receipt. Always verify effects with `qa_cmd(command="observe_state")` or `qa_cmd(command="wait_for")` after injecting input. Pass `focus: "keep"` on `inject_key` (or on `key` sequence steps) when testing keyboard UI navigation or `NativeOnKeyDown` so focus is not moved back to the viewport (`focused_before` / `focused_after` report the keyboard-focused widget). A sequence step that is refused ends the sequence with that step's error after releasing keys held by earlier `press` steps (a `tap` still ends after its own `duration_ms`; PlayWorld shortcuts are checked before any step runs); `allow_editor_shortcut` on the step overrides. Steps may also carry `target` for mouse and `delivery`/`duration_ms` for action steps.

**Typed/sustained Enhanced Input:**
```python
editor_cmd(command="inject_input_continuous", params={
    "action_name": "/Game/Input/IA_Move.IA_Move",
    "value": {"x": 0, "y": 1},
    "mode": "start"
})
# Observe the mechanic through QA state/assertions before declaring success.
editor_cmd(command="inject_input_continuous", params={
    "action_name": "/Game/Input/IA_Move.IA_Move", "mode": "stop"
})
```
Use the actual loaded action path and its value type; axis meanings come from the
project's binding, not Cortex. `action_name` takes an object path, a package path
(`/Game/Input/IA_Move`, loaded if needed) or a loaded action's name. `inject_input_action`
with `delivery: "inject"` lasts one frame; `delivery: "mapped_keys"` presses one mapped key for
`duration_ms` (default 100). Continuous start/update/stop return immediately; a positive start-only
`duration_ms` also replies at once with `injecting: true`, holds the action for the duration
and then stops it, so you can observe the held state in between (must fit the native float delay).
Input values must be actual JSON numbers, not numeric strings; Axis1D must fit float.
Update cannot acquire another subsystem's injection. Stop is idempotent for unowned
actions and does not cancel game-managed injection. `injecting` describes Cortex
ownership, not every native injection. Disconnect/PIE end cancels owned runs.
Native values are queued for a subsequent world tick; already queued input can
drain after stop. A successful response does not prove a binding/mechanic reacted.
Session-wide ownership is not multi-agent isolation.

For visual assertions, inspect screenshot `view`, `pie_active`, `camera_available`
and `camera_provenance`. A PIE world can exist while the active view is editor/SIE;
game-view camera pose is unavailable. Default camera mutation rejects possessed
PIE. Its explicit override affects only a transient editor client, not game camera.


## Session Recording and Replay (Moved to CortexReplay)

QA no longer records or replays input; the legacy QA recording commands were removed in the
CortexReplay cutover. Recorded physical-input replay now belongs to the `replay` domain
(`cortex-replay` skill, `replay_cmd`), where a human captures and enables a recording and an AI
replays it once under fixed press-only guards.

- QA keeps its semantic surface: `move_to`, `interact`, `wait_for`, `assert_state`, `qa_test_step`,
  `scenario_compose`.
- AI replay is one-shot and never retried; recover an unknown start through `list_recordings` /
  `get_run`, then report the terminal `state`.
- `Completed` means the recorded sequence finished dispatching — it is not a gameplay pass/fail
  verdict, and there is no assertion/report artifact per event.
- Follow the `cortex-replay` skill and `resources/replay-workflow.md` for replay runs.

## Benchmark Tests

QA and Editor tool coverage in `Plugins/UnrealCortex/MCP/tests/`:

| Test File | Coverage |
|-----------|----------|
| `test_editor_e2e.py` | PIE lifecycle, viewport, screenshots, logs, console commands, time dilation |
| `test_editor_lifecycle.py` | Editor startup/shutdown integration |
| `test_qa_tools.py` | QA composites (`move_to`, `interact`, `observe_state`, `wait_for`, `assert_state`) |

Run to validate after modifying Editor/QA MCP tools or C++ command handlers.

## Reporting

Each finding should include:
- summary
- severity
- repro steps
- observed evidence (state/log/screenshot)
