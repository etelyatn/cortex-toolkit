---
name: cortex-editor
description: Use when the Unreal Editor needs to be started, checked, reconnected, or restarted
---

# Cortex Editor

Single public workflow for editor lifecycle and MCP connectivity.

One MCP server instance talks to one project. The server resolves the editor from `Saved/CortexPort-*.txt` in that project's `Saved/`, ignores a port file whose `project_path` is another project, and refuses a connection to a different editor instead of using it; two Cortex-enabled editors on one machine keep separate ports and only the matching one is used. `editor_restart` forgets the connection's target, including an explicit `CORTEX_PORT` pin, so the relaunched editor is re-discovered from its own port file.

## Intent Routing

- "open editor", "start editor" -> Start Mode
- "check status", "why isn't Cortex connected?", "diagnose MCP" -> Status Mode
- "restart editor", "restart after C++ changes", "editor is wedged" -> Restart Mode
- "build", "compile", "UBT error" -> stop and route to `cortex-build`

## Start Mode

Use this when the editor is down and needs to be launched cleanly.

Prefer `editor_start(timeout=120, map?)`: it launches the project's editor through the MCP, so no shell launch (often blocked by agent permission policies) is needed, and it refuses without launching when an editor of the project is already running. Read `state` like a restart: `ready` -> report `port`, `new_pid`, `engine_path` and `domains`; `starting` (no `_error`) -> the editor (`editor_pid`) is alive but unverified, possibly waiting at a dialog such as "modules out of date, rebuild?" that needs the user — poll any Cortex command instead of starting another; `_error` -> report `launch_attempted`, `editor_pid`, `editor_running` and `exit_code`. Use the manual steps below only when `editor_start` is unavailable or refuses for the engine or `.uproject` (several `.uproject` files, an `EngineAssociation` that does not resolve).

1. Check for a running `UnrealEditor.exe` process and use the layered readiness check: a valid `Saved/CortexPort-*.txt` port file with a healthy MCP probe, **or** a live MCP health probe on the default bind range when the editor is running but the port file is missing.
2. If the editor is already healthy (port file + probe, or probe without port file), report the port and registered domains, then stop.
3. Read the effective `engine.path` from `.cortex/config.yaml` plus optional `.cortex/config.local.yaml`. Fall back to `UE_PATH` only if project config does not provide it.

```bash
ENGINE_PATH=$(python cortex-toolkit/lib/cortex_config.py --project-dir . --get engine.path)
```

4. If no project config exists, direct the user to `cortex-setup` first.
5. Verify the `.uproject` exists and that `UnrealCortex` is not explicitly disabled. If the `.uproject` explicitly sets `UnrealCortex` to `"Enabled": false`, stop and tell the user to enable it before launching.
6. If a UE process exists without a valid port file, tell the user the editor may still be starting or blocked by a modal dialog and ask whether to wait or relaunch.
7. Remove stale port files only after confirming there is no healthy editor instance.

```bash
for f in Saved/CortexPort-*.txt; do
  [ -f "$f" ] || continue
  PID=$(echo "$f" | sed 's/.*CortexPort-\([0-9]*\).*/\1/')
  if [ -n "$PID" ] && MSYS_NO_PATHCONV=1 tasklist /FI "PID eq $PID" /NH 2>/dev/null | grep -q "$PID"; then
    continue
  fi
  rm -f "$f"
done
rm -f Saved/CortexPort.txt 2>/dev/null || true
```

8. Launch the editor with:
   - `-AutoDeclinePackageRecovery`
   - `-ExecCmds="Mainframe.ShowRestoreAssetsPromptOnStartup 0"`

```bash
UPROJECT=$(ls *.uproject 2>/dev/null | head -1)
"$ENGINE_PATH/Engine/Binaries/Win64/UnrealEditor.exe" "$(pwd)/$UPROJECT" -AutoDeclinePackageRecovery -ExecCmds="Mainframe.ShowRestoreAssetsPromptOnStartup 0" &
```

9. Poll every 5 seconds for up to 120 seconds using the layered readiness check: process alive → port file present → live MCP health probe (`get_status`). A successful probe counts as ready even if the port file never appears. At 30 seconds, tell the user the editor may be compiling shaders. At 60 seconds, suggest checking the editor window for modal dialogs.
10. Once ready, read the port and verify MCP before calling MCP tools. If the port file is present, use it (preferred discovery); if MCP is healthy but the port file is missing, proceed anyway and say so explicitly:

```bash
RAW=$(cat Saved/CortexPort-*.txt 2>/dev/null | head -1 | tr -d '[:space:]')
if [[ "$RAW" =~ ^[0-9]+$ ]]; then
  PORT="$RAW"
elif [[ "$RAW" =~ \"port\":([0-9]+) ]]; then
  PORT="${BASH_REMATCH[1]}"
fi
if [ -n "$PORT" ]; then
  (echo > /dev/tcp/127.0.0.1/$PORT) 2>/dev/null && echo "TCP OK"
fi
```

11. Report success with the port and registered domains. If readiness came from the live MCP probe without a port file, report: editor running, MCP reachable, port file missing. On timeout, distinguish: editor never started vs. editor started but MCP never became reachable.

## Status Mode

Use this when the editor may already be running but MCP connectivity or domain registration is suspect.

1. Check whether `UnrealEditor.exe` is running.
2. Inspect `Saved/CortexPort-*.txt` and identify the active port file.
3. Call `get_status` to validate the full chain: assistant client -> MCP server -> TCP -> CortexCore.
4. Compare registered domains against the project's expected domains and report any missing ones.
5. Print a concise summary:

```text
Editor:  ✓ Running (PID 12345)
Port:    ✓ 8742
MCP:     ✓ Connected
Domains: ✓ data, blueprint, umg, material, level, qa, reflect, statetree
```

### Reconnect Protocol

Run this only if `get_status` fails while the editor still appears to be running.

1. Re-verify that the editor process is still alive.
2. Re-check the port file and wait briefly if the editor is still initializing.
3. Retry `get_status` up to 4 times over about 55 seconds, with increasing waits between attempts.
4. If the connection comes back, report the restored port, domains, and server version.
5. If it still fails, tell the user that manual reconnect or a full `cortex-editor` restart path is required and stop rather than retrying indefinitely.

## Restart Mode

Use this when the editor is wedged or must be restarted after code changes.

1. Check current state: editor process, port file, and whether the request is really just a start request.
2. Check for unsaved work with `core_cmd(command="list_dirty_packages")` (`count`, `packages: [{package, file}]`; `file` is empty for a never-saved package) and ask whether to save assets before restart.
3. If the user wants a build, stop and route them to `cortex-build`. Do not run build steps inside this skill.
4. Call `editor_restart` (`timeout` default 120, `force` default `false`). The restart is not unconditional: `force` is passed to `core.shutdown`, so with dirty packages and `force=false` it is refused with `UNSAVED_CHANGES` (the dirty packages are listed in `dirty_packages`), nothing is shut down and the editor keeps running. Ask the user to save those assets or to confirm discarding them, and only then repeat the call with `force: true`. Never pass `force: true` on your own.
5. The engine is taken from the running editor (its executable), falling back to the `.uproject` `EngineAssociation`. There is no `UE_56_PATH` and no manual engine selection; if neither resolves, the call fails with `INVALID_OPERATION` before anything is shut down.
6. Read `state`. `ready` means the old process exited, the relaunched process published its own port file and `get_status` reported the project — report `port`, `old_pid` and `new_pid` (the result has no `pid`), `engine_path`, the registered `domains` and `restart_time_seconds`. `starting` is a positive result, not a failure: the relaunched editor (`editor_pid`) is alive but was not verified within `timeout` (a cold boot can compile shaders for minutes), and `port_file` (that process's own `Saved/CortexPort-{editor_pid}.txt`) is what you wait for. Poll any Cortex command (`core_cmd get_status`) until it answers; do not call `editor_restart` again while it starts — it refuses instead of launching a second editor. A port file that never appears means the Cortex TCP service failed to bind; check the editor log and `Saved/`.

If the result has `_error`, report it and give the user the relevant manual recovery path. `relaunch_attempted: false` means nothing was launched: no live editor of the project could be resolved (`saved_dir` names the folder searched), the engine could not be resolved, or `core.shutdown` refused. `editor_running: false` means no relaunched editor is running (`exit_code` says why) and the user must launch it manually. `launch_attempts` is 1 unless the first launch exited before reporting a port.

## Editor Command Notes

Use these through `editor_cmd` when driving PIE or reading editor state:

- `start_pie` / `restart_pie` take `mode`: `selected_viewport` (default, plays inside the active level viewport) or `new_window` (floating PIE window). Any other value is `INVALID_FIELD` and changes no PIE state.
- `execute_console_command` runs in the PIE world while PIE is active, else in the editor world (`EDITOR_NOT_READY` only when neither exists). The response reports `world` (`pie`/`editor`) and `route` (`world_exec`, `console`, `local_player` or `engine_exec`). In PIE, cheat manager, viewport and player `Exec` commands (and `stat`) take `local_player`; in the editor world `stat` takes `engine_exec`.
- `capture_screenshot` takes `source`: `auto` (default: the PIE window while PIE runs, else the level viewport), `editor` (scene only) or `pie` (`PIE_NOT_ACTIVE` without PIE). The PIE window capture includes UMG; the response reports `source` and `includes_ui`. To crop, pass `region` (`{x, y, width, height}` in whole viewport pixels, clipped to the image) or `widget` (a live ref from `umg.find_live` or `get_live_tree`; PIE only, no scene-only fallback), not both; the reply adds the applied `region` and `width`/`height` describe the cropped image. Through `editor_cmd`, `capture_screenshot` and `capture_editor_panel` return the PNG inline by default as an MCP image content block after the JSON metadata text (native fields plus `inline_width`, `inline_height`, `inline_bytes`, `inline_mime_type`, `inline_downscaled`); the full-resolution file stays at `path`. Optional MCP-layer `max_width` (default 1280, 16-16384 px) and `max_bytes` (default 1048576, 256-33554432 raw PNG bytes) downscale only the inline copy, and `inline: false` returns the path-only JSON text.
- `get_viewport_info` takes `target`: `auto` (default: the PIE viewport while PIE runs, else the level editor viewport), `editor`, or `pie` (`PIE_NOT_ACTIVE` without PIE). The reply names `source` and `pie_active`; the PIE branch adds the viewport's pixel resolution, `viewport_origin` (its client-area origin in screen space) and the player camera, so it agrees with `capture_screenshot` about which view is current.
- `get_recent_logs` takes `contains`, a case-insensitive substring filter on the message, combinable with `category` and `severity`.
- Performance triage: use `capture_stats` for per-function CPU call trees and `get_frame_timing` (frames? source? timeout_seconds?) for frame-time percentiles with game/render/GPU split (use while PIE runs for real PIE frame data; `source=pie` requires active PIE). `capture_gpu` returns GPU pass timings (or `NOT_AVAILABLE` on unsupported RHI/platform), `csv_profile` writes a CSV plus an inline capped per-column summary, `memory` reports totals/top classes or assets plus a JSON report, and `trace_start`/`trace_stop` produce a `.utrace` (pass `trace_id` back; one owned trace at a time). Outputs default under `Saved/CortexPerf/` and every file command reports `output_path`/`report_path`. Deferred perf commands are bounded by `timeout_seconds` and release on `TIMEOUT`.
- `inject_mouse` `click` presses and releases on a **later tick** after `hold_ms` (0–2000 ms, default 50; 0 means the next tick), so a list/tile/table row selects the way a real click selects one; the reply is deferred until the release and reports `press_handled` and `release_handled` separately, plus `press_handler`/`release_handler` naming the widget that handled each (a batched click is refused with `INVALID_OPERATION`). `space: "viewport"` takes pixels straight from a PIE screenshot instead of screen coordinates (the reply echoes `viewport_x`/`viewport_y` and reports the screen point as `x`/`y`); a pixel outside the viewport is `INVALID_FIELD`. `move` places the real OS cursor (and the viewport's cached cursor position) at the screen point when it is inside the PIE viewport, so Slate/UMG hover persists; `cursor_moved` reports whether it did, and outside the viewport the move stays Slate-only. Gameplay code that reads the OS cursor (`GetMousePosition`, deprojection) should still use `set_pie_cursor` with viewport pixels or a Cortex Replay recording.
