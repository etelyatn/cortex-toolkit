---
name: cortex-sequencer
description: Use when creating or editing a Level Sequence in UnrealCortex - camera moves, transform/float/bool tracks, keys, event keys, playback ranges, bindings, or readback/validation through the sequencer MCP domain.
---

# CortexSequencer

Author and inspect `ULevelSequence` assets through the `sequencer` MCP domain
(`sequencer_cmd`). This is an authoring surface: it does not play sequences, open the
Sequencer UI, or author Control Rig/camera rigs.

Read `resources/sequencer-development.md` before a first edit. It carries the exact command
contract, time model, readback shape, event-endpoint rules and validation codes.

## Intent Routing

- "create a sequence", "read this sequence", "what tracks/keys does it have" -> Inspect Mode
- "bind this actor", "add a transform/float/bool track", "set keys", "set the range" -> Author Mode
- "fire this function at frame N", "add an event key" -> Event Mode
- "is this sequence valid", "check the sequence" -> Validate Mode

Always read before writing: `sequencer.get` returns the canonical model and the fingerprint
every write requires.

## Inspect Mode

1. Call `sequencer_cmd(command="get", params={"asset_path": "/Game/.../LS_Name.LS_Name"})`.
2. Read `display_rate`, `tick_resolution`, `playback_range`, `bindings`, master `tracks` and
   the flat `sections` array. Keys are nested under each section's `channels`.
3. Keep the returned `fingerprint` object for the next write. `key_limit` (default 200, max
   2000) bounds keys per channel; `key_count`/`truncated` say what was hidden.

## Author Mode

1. `sequencer_cmd(command="create", params={asset_path, display_rate?, tick_resolution?, save?})`
   for a new sequence. `create` saves by default.
2. `add_binding` with exactly one of `actor` (editor-world actor label/name/path) or
   `spawnable` (actor class, Blueprint or instance path). `spawnable` always creates a new
   binding and the engine adds a `spawn` track at `track_index` 0, so user tracks start at 1.
   Use the `track_index` returned by `add_track`; section and key commands refuse the spawn track.
3. `add_track` with `track_type`:
   - `transform`, `float`, `bool`, `event` require `binding`.
   - `float`/`bool` require `property` (validated on the bound class).
   - `audio` and `camera_cut` are master tracks; omit `binding`.
4. `add_section` with `track`, `start`, `end`, `time_unit`. Ranges are half-open
   `[start, end)`. Audio sections accept `sound_asset`; camera-cut sections accept
   `camera_binding`.
5. `set_keys` on a float, bool or transform section. Float keys `{time,value,interp?}`;
   bool keys `{time,value}`; transform keys
   `{time,location?:[x,y,z],rotation?:[pitch,yaw,roll],scale?:[x,y,z],interp?}`.
6. `set_range` for the playback range.
7. `save` defaults to false on mutations; pass `true` when the asset should persist.

## Time Rules

Every frame input requires `time_unit`: `"tick"` (sequence tick resolution) or `"display"`
(display rate). Display frames convert exactly; a fractional/overflowing conversion is
refused with `TIME_NOT_REPRESENTABLE`. Readback reports `*_tick`, `*_display`, `*_exact` and
`*_bounded`. Never infer seconds.

## Event Mode

Event keys call an existing zero-parameter, zero-return `UFUNCTION` on the bound object:

1. `add_track` with `track_type="event"` under the binding.
2. `add_section` on that event track (creates a trigger section).
3. `add_event_key` with `binding`, `track`, `section`, `time`, `time_unit`, `function`.

The domain generates and compiles a director Blueprint call endpoint. The function must
already exist and must not be editor-only. Readback reports `function`, `director_function`
and `valid`; a missing/failed endpoint is `EVENT_ENDPOINT_COMPILE_FAILED`.

## Validate Mode

`sequencer_cmd(command="validate", params={asset_path})` reports errors and warnings:
section range, key outside section, duplicate key, camera-cut binding, event endpoint;
warnings for sub-frame keys, empty tracks, audio without sound, section outside playback.
`valid` is true only when there are no errors. Use `finding_limit` to cap findings.

## Write Discipline

- Every mutation requires the current `fingerprint` object as `expected_fingerprint`.
  A partial fingerprint or a stale one (`STALE_PRECONDITION`) is refused.
- Writes are transactional. `save` only persists; it does not compile or play.
- Never guess track/section indices after a change: re-read `get` and the new fingerprint.
- The camera-cut track is virtual master index 0; adding it shifts other master indices.

## What This Skill Cannot Do

Control Rig, camera rigs/take recording, sub-sequences/shots, marked frames, director
authoring beyond the generated call endpoint, event payload parameters, audio volume/fade,
material/particle tracks, imported animation tracks, playback control and opening Sequencer.
Those are separate surfaces.
