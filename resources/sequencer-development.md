# Sequencer Development

`sequencer_cmd` authors, inspects and previews Level Sequences. All examples use real command
and parameter names. Read `skills/cortex-sequencer/SKILL.md` for routing.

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
- `marked_frames[]`: `label`, `comment`, `time_tick`, `time_display`, `time_exact`
- `fingerprint`

Channels:

- transform: `Location.X/Y/Z`, `Rotation.X/Y/Z`, `Scale.X/Y/Z`
- float/double: `value`
- bool: `value`
- event: `event` with `{time_tick, time_display, time_exact, function, director_function,
  valid, payload}`
- material: the parameter name, or `Name.R/.G/.B/.A` for colors
- particle: `particle` with `value` `activate`/`deactivate`/`trigger`
- audio sections carry `sound_asset`, `volume`, `fade_in_tick`, `fade_out_tick`,
  `attenuation_asset`; camera-cut sections carry `camera_binding_id` and `camera_binding_name`
- subsequence/shot sections carry `sub_sequence`, `start_offset_tick` (inner ticks),
  `time_scale`, `loop`, `hierarchical_bias`, `row_index`
- animation sections carry `animation_asset`, `play_rate`
- a `time_scale`/`play_rate` that is not a constant rate reads `null` plus `time_warp_type`
- material track summaries carry `material_slot`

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

`{"actor": "...", "component": "StaticMeshComponent0"}` binds a component under the actor
binding and returns `parent_binding_id`. `component` is refused with `spawnable`, and for an
actor the sequence itself spawned.

## Tracks

| track_type | Binding | Property |
|---|---|---|
| `transform` | required | — |
| `float` | required | required; float/double leaf on the bound class |
| `bool` | required | required; bool leaf |
| `event` | required | — |
| `audio` | omitted (master) | — |
| `camera_cut` | omitted (master) | — |
| `subsequence`, `shot` | omitted (master) | — |
| `material` | primitive or decal component binding | `material_slot` (default 0) |
| `particle` | Emitter or FX component binding | — |
| `animation` | skeletal mesh component, or actor with one | — |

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

Per-kind `add_section` fields (set at creation; a field for another kind is `INVALID_FIELD`):

```json
{"track": 0, "start": 0, "end": 48, "time_unit": "display",
 "sub_sequence": "/Game/Sequences/LS_Shot.LS_Shot", "start_offset": 4,
 "time_scale": 1.0, "loop": false, "hierarchical_bias": 100}
```

- `subsequence`/`shot`: `sub_sequence` is required. `start_offset` is counted in the INNER
  sequence's `time_unit`. A sub-sequence that reaches this sequence is `INVALID_VALUE`.
- `audio`: `volume` (>= 0), `fade_in`, `fade_out` (durations in `time_unit`, sum within the
  section), `attenuation` (SoundAttenuation path).
- `animation`: `animation` (AnimSequence, required; incompatible skeleton is `INVALID_VALUE`),
  `play_rate` (> 0). This is how an existing animation is put on a binding;
  `LinkAnimSequence` bake links are not used.

A command on a track type it does not support is `INVALID_OPERATION`; the message names the
track type and the indices on the same binding or master list that do support it, and nothing is
written. `add_section` accepts every `add_track` type (not `spawn` or `other`); `set_keys`
refuses `spawn`, `event`, `audio`, `camera_cut`, `subsequence`, `shot` and `animation`, and
decides `other` tracks by their section; `add_event_key` accepts `event`.

Material keys name one `parameter`; values are all numbers (scalar) or all `[r,g,b,a]`
(color/vector), with optional `interp`. An unknown parameter is `PROPERTY_NOT_FOUND`.
Particle keys are `{"time": 0, "value": "activate"}`. Keys are stored sorted by time.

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

A function must already exist on the bound class, have no return value, out parameters or
container parameters, and not be editor-only. `payload` supplies every parameter:

```json
sequencer_cmd(command="add_event_key", params={
  "asset_path": "...", "expected_fingerprint": {...},
  "binding": "<binding_id>", "track": 2, "section": 0,
  "time": 24, "time_unit": "display",
  "function": "SetActorScale3D",
  "payload": {"NewScale3D": "2,3,4"}
})
```

Payload values: JSON bool; JSON number; string for name/string/text/enum; asset path for object,
class and soft references; Unreal export text for structs (`"1,2,3"` for vector and rotator).
A wrong JSON type is `TYPE_MISMATCH`, a value the pin cannot hold is `INVALID_VALUE`, a missing
or unknown name is `INVALID_FIELD`. Nothing is written on refusal.

The command creates a director Blueprint custom event, a call-function node with exec and
self links, binds the section, and compiles the director Blueprint so the engine fills the
runtime function pointer. A failure removes the added key and nodes and returns
`EVENT_ENDPOINT_COMPILE_FAILED`. Use the Blueprint domain first to create the function; this
domain does not author function bodies.

## Marked frames

```json
sequencer_cmd(command="add_marked_frame", params={
  "asset_path": "...", "expected_fingerprint": {...},
  "time": 24, "time_unit": "display", "label": "Impact"
})
```

A duplicate time is `INVALID_VALUE`, a duplicate label `NAME_COLLISION`.
`remove_marked_frame` takes exactly one of `label` or `time` + `time_unit`
(`MARKED_FRAME_NOT_FOUND` when nothing matches).

## Playback

```json
sequencer_cmd(command="open", params={"asset_path": "/Game/Sequences/LS_Intro.LS_Intro"})
sequencer_cmd(command="set_playback_time", params={"time": 30, "time_unit": "display"})
sequencer_cmd(command="play", params={"speed": 1.0})
sequencer_cmd(command="pause")
sequencer_cmd(command="get_playback_state")
```

`asset_path` is optional after `open` and defaults to the current Sequencer. State:
`sequence`, `is_open`, `is_playing`, `current_tick`, `current_display`, `current_subframe`,
`current_exact`, `playback_speed`, `playback_range`. `play`, `pause` and `set_playback_time`
return `SEQUENCE_NOT_OPEN` without an open editor. Playback never edits the asset.

## Validation

`sequencer_cmd(command="validate", params={"asset_path": "..."})` returns:

- errors: `SECTION_RANGE_INVALID`, `KEY_OUTSIDE_SECTION`, `DUPLICATE_KEY`,
  `EVENT_MISSING_ENDPOINT`, `EVENT_MISSING_FUNCTION`, `EVENT_FUNCTION_INVALID`,
  `EVENT_FUNCTION_CLASS_MISMATCH`, `EVENT_PAYLOAD_INVALID`, `CAMERA_CUT_BINDING_INVALID`,
  `SUBSEQUENCE_MISSING`, `SUBSEQUENCE_CYCLE`, `ANIMATION_MISSING`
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
`TIME_NOT_REPRESENTABLE`, `EVENT_FUNCTION_NOT_FOUND`, `EVENT_ENDPOINT_COMPILE_FAILED`,
`SEQUENCE_NOT_OPEN`, `MARKED_FRAME_NOT_FOUND`, `COMPONENT_NOT_FOUND`.

## Fingerprint

Every asset write except `create` requires `expected_fingerprint`, the `fingerprint` object from a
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
- Playback commands are editor preview, not PIE; use QA/PIE for runtime behavior.
- A locked (read-only) sequence refuses every write with `INVALID_OPERATION`.
