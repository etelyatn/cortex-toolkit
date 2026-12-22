# Sequencer Development

`sequencer_cmd` authors and inspects Level Sequences. All examples use real command and
parameter names. Read `skills/cortex-sequencer/SKILL.md` for routing.

## Read model

`sequencer.get` returns:

- `asset_path`, `asset_class`
- `display_rate`, `tick_resolution` as `{numerator, denominator}`
- `playback_range` as `{start_tick, end_tick, start_display, end_display, *_exact, *_bounded}`
- `bindings[]`: `binding_id`, `name`, `kind` (`possessable`/`spawnable`),
  `bound_object_path`, `class_path`, `tracks[]` summaries (`track_index`, `track_type`,
  `section_count`, `property_name`, `property_path`)
- `tracks[]`: master tracks (virtual camera-cut index 0, then `UMovieScene::GetTracks()`)
- `sections[]`: flat list with `binding_id` (empty for master), `track_index`, `track_type`,
  `section_index`, range fields and `channels[]`
- `fingerprint`

Channels:

- transform: `Location.X/Y/Z`, `Rotation.X/Y/Z`, `Scale.X/Y/Z`
- float/double: `value`
- bool: `value`
- event: `event` with `{time_tick, time_display, time_exact, function, director_function, valid}`
- audio sections carry `sound_asset`; camera-cut sections carry `camera_binding_id` and
  `camera_binding_name`

`key_limit` defaults to 200 and is capped at 2000. `key_count`/`truncated` are per channel.

## Time contract

Every frame input requires `time_unit`:

```json
{"time_unit": "display", "start": 0, "end": 48}
```

- `display`: integer display frame in `display_rate`.
- `tick`: integer frame in `tick_resolution`.

A display frame is converted with exact rational arithmetic. If the result is fractional or
outside int32, the call fails with `TIME_NOT_REPRESENTABLE`; it is never rounded. Readback
reports both units, `*_exact`, and `*_bounded` (open ranges have null times and
`*_bounded:false`). Ranges are half-open `[start, end)`, so a key at `end` is outside the
section.

## Create

```json
sequencer_cmd(command="create", params={
  "asset_path": "/Game/Sequences/LS_Intro.LS_Intro",
  "display_rate": {"numerator": 24, "denominator": 1},
  "tick_resolution": {"numerator": 24000, "denominator": 1},
  "save": true
})
```

`create` validates a new package path, creates `ULevelSequence`, calls `Initialize()`, applies
non-default rates, saves with `SAVE_NoError`, notifies the Asset Registry and returns the full
model. Existing assets are `ASSET_ALREADY_EXISTS`.

## Bindings

`add_binding` takes exactly one of:

- `actor`: editor-world actor label, name or object path -> possessable.
- `spawnable`: actor class, Blueprint or actor instance path -> spawnable; the engine adds a
  `spawn` track.

```json
sequencer_cmd(command="add_binding", params={
  "asset_path": "/Game/Sequences/LS_Intro.LS_Intro",
  "expected_fingerprint": {...},
  "spawnable": "/Game/Blueprints/BP_CameraRig.BP_CameraRig_C",
  "name": "Camera Rig",
  "save": false
})
```

Binding the same actor again returns the existing binding with `changed:false`. A duplicate
requested name is `NAME_COLLISION`. A spawnable always creates a new binding.

## Tracks

| track_type | Binding | Property |
|---|---|---|
| `transform` | required | — |
| `float` | required | required; float/double leaf on the bound class |
| `bool` | required | required; bool leaf |
| `event` | required | — |
| `audio` | omitted (master) | — |
| `camera_cut` | omitted (master) | — |

A spawnable binding reserves `track_index` 0 for the engine's `spawn` track, so user tracks start
at 1. Pass the `track_index` returned by `add_track`; do not count user tracks from 0.

`add_track` is idempotent per owner: a repeated request returns the existing track with
`changed:false`. Float/bool tracks are keyed by property; a missing leaf property is `PROPERTY_NOT_FOUND`, an
unresolved dotted segment is `INVALID_PROPERTY_PATH`, and a wrong type is `TYPE_MISMATCH`.
Unknown track types are `INVALID_FIELD`.

## Sections and keys

```json
sequencer_cmd(command="add_section", params={
  "asset_path": "...", "expected_fingerprint": {...},
  "binding": "<binding_id>", "track": 1,
  "start": 0, "end": 48, "time_unit": "display"
})
```

Audio accepts `sound_asset`; camera-cut accepts `camera_binding` (an existing binding GUID or
name). A camera-cut section without one is a validation error.

A command on a track type it does not support is `INVALID_OPERATION`; the message names the
track type and the indices on the same binding or master list that do support it, and nothing is
written. `add_section` accepts `transform`, `float`, `bool`, `event`, `audio` and `camera_cut`
(not `spawn` or `other`); `set_keys` refuses `spawn`, `event`, `audio` and `camera_cut`, and
decides `other` tracks by their section (float, bool or transform only); `add_event_key` accepts
`event`.

`set_keys` replaces the touched channels:

```json
sequencer_cmd(command="set_keys", params={
  "asset_path": "...", "expected_fingerprint": {...},
  "binding": "<binding_id>", "track": 1, "section": 0,
  "time_unit": "display",
  "keys": [
    {"time": 0, "location": [100, 200, 300]},
    {"time": 12, "location": [110, 210, 310]},
    {"time": 24, "location": [120, 220, 320]}
  ]
})
```

Float: `{"time": 0, "value": 1.5, "interp": "linear"}`. Bool: `{"time": 0, "value": true}`.
Transform: at least one of `location`/`rotation`/`scale`; `rotation` is
`[pitch, yaw, roll]` and maps to `Rotation.Y`, `Rotation.Z`, `Rotation.X`. `interp` is
`linear` (default), `constant` or `cubic`. Duplicate input times are `INVALID_VALUE`.

## Range

```json
sequencer_cmd(command="set_range", params={
  "asset_path": "...", "expected_fingerprint": {...},
  "start": 0, "end": 48, "time_unit": "display"
})
```

The range is half-open; `end` must be greater than `start`.

## Event keys

A function must already exist on the bound class, take no parameters, return nothing, and not
be editor-only:

```json
sequencer_cmd(command="add_event_key", params={
  "asset_path": "...", "expected_fingerprint": {...},
  "binding": "<binding_id>", "track": 2, "section": 0,
  "time": 24, "time_unit": "display",
  "function": "OnSequenceEvent"
})
```

The command creates a director Blueprint custom event, a call-function node with exec and
self links, binds the section, and compiles the director Blueprint so the engine fills the
runtime function pointer. A failure removes the added key and nodes and returns
`EVENT_ENDPOINT_COMPILE_FAILED`. Use the Blueprint domain first to create the function; this
domain does not author function bodies.

## Validation

`sequencer_cmd(command="validate", params={"asset_path": "..."})` returns:

- errors: `SECTION_RANGE_INVALID`, `KEY_OUTSIDE_SECTION`, `DUPLICATE_KEY`,
  `EVENT_MISSING_ENDPOINT`, `EVENT_MISSING_FUNCTION`, `EVENT_FUNCTION_INVALID`,
  `EVENT_FUNCTION_CLASS_MISMATCH`, `CAMERA_CUT_BINDING_INVALID`
- warnings: `SECTION_OUTSIDE_PLAYBACK`, `SUB_FRAME_KEY`, `AUDIO_SECTION_NO_SOUND`,
  `EMPTY_TRACK`, `VALIDATION_TRUNCATED`
- `valid`, `truncated`, `checked` (bindings/tracks/sections/keys)

`finding_limit` defaults to 200 and is capped at 1000.

## Error codes

`ASSET_NOT_FOUND`, `ASSET_ALREADY_EXISTS`, `INVALID_FIELD`, `INVALID_VALUE`,
`INVALID_OPERATION`, `INVALID_PROPERTY_PATH`, `PROPERTY_NOT_FOUND`, `TYPE_MISMATCH`,
`STALE_PRECONDITION`, `SAVE_FAILED`, `NAME_COLLISION`, `LIMIT_EXCEEDED`,
`TRACK_NOT_FOUND`, `ACTOR_NOT_FOUND`, `AMBIGUOUS_ACTOR`, `EDITOR_NOT_AVAILABLE`,
`BINDING_NOT_FOUND`, `BINDING_AMBIGUOUS`, `SECTION_NOT_FOUND`,
`TIME_NOT_REPRESENTABLE`, `EVENT_FUNCTION_NOT_FOUND`, `EVENT_ENDPOINT_COMPILE_FAILED`.

## Fingerprint

Every write except `create` requires `expected_fingerprint`, the `fingerprint` object from a
read. The content CRC is case-sensitive and covers stored sequence data only; world-resolved
paths are excluded. A missing `compiled_signature_crc` is `INVALID_FIELD`; a stale one is
`STALE_PRECONDITION` with `current_fingerprint` in the details. Re-read after every write.

## Gotchas

- `actor` resolves only in the current editor world. Use `spawnable` for a class/Blueprints.
- `spawnable` always creates a new binding; there is no dedupe.
- Master indices are positional: adding camera-cut shifts the other master tracks.
- Track 0 of a spawnable binding is its `spawn` track; it takes no sections or keys here.
- `add_event_key` requires an existing trigger section created by `add_section`; it does not
  create one.
- Event keys compile a director Blueprint, which can emit Blueprint compiler output; check
  the response and re-read `valid`.
- `save` defaults to false for mutations and true for `create`.
- The domain does not play sequences or open Sequencer; use QA/PIE or the editor for playback.
