# Sequencer Domain Context

<!-- Level Sequence authoring conventions for CortexSequencer -->

## What CortexSequencer Does

`CortexSequencer` exposes the `sequencer` MCP domain (`sequencer_cmd`) for creating, editing
and previewing Level Sequences: bindings, tracks (including sub-sequences, material, particle
and animation), sections, keys, event payloads, marked frames, playback and validation. It
does not author Control Rig/camera rigs.

## Commands

| Command | Purpose |
|---------|---------|
| `sequencer.create` | Create a LevelSequence with explicit display rate/tick resolution; saves by default |
| `sequencer.get` | Canonical readback and fingerprint |
| `sequencer.add_binding` | Possessable actor or component, or spawnable class/Blueprint/instance |
| `sequencer.add_track` | transform, float, bool, event, audio, camera_cut, subsequence, shot, material, particle, animation |
| `sequencer.add_section` | Half-open section plus per-kind fields |
| `sequencer.set_keys` | Replace float/bool/transform/material/particle keys |
| `sequencer.add_event_key` | Director-endpoint call to an existing UFUNCTION with a payload |
| `sequencer.add_marked_frame` / `sequencer.remove_marked_frame` | Edit marked frames |
| `sequencer.set_range` | Set the half-open playback range |
| `sequencer.open` / `sequencer.play` / `sequencer.pause` | Preview in the Sequencer editor |
| `sequencer.set_playback_time` / `sequencer.get_playback_state` | Move and read the playhead |
| `sequencer.validate` | Section/key/event/camera-cut/sub-sequence checks |

## Time and Writes

Every frame input requires `time_unit` (`tick` or `display`). Conversions are exact and never
rounded; fractional/overflowing values are `TIME_NOT_REPRESENTABLE`. Ranges are half-open
`[start, end)`; readback reports both units, exactness and boundedness.

A spawnable binding's `track_index` 0 is the engine's `spawn` track and takes no sections or
keys; use the `track_index` returned by `add_track`.

Every asset write except `create` requires the `fingerprint` object from a read as
`expected_fingerprint`. Re-read after every write. `save` defaults to false on mutations and
true on create. Playback commands never edit the asset and take no fingerprint.

## Event Keys

Event keys call an existing non-editor-only `UFUNCTION` without return value or out parameters
on the bound object through a generated director Blueprint endpoint; `payload` supplies every
parameter. Create the function with the Blueprint domain first; this domain only binds it. A
missing/failed endpoint is `EVENT_ENDPOINT_COMPILE_FAILED`.

## Boundaries

Not supported: Control Rig, camera rigs, take recording, director authoring beyond generated
call endpoints, keyed audio volume, component bindings under spawnables, and editing or
removing an existing section.

## Project Notes

<!-- Record project-specific sequence conventions: naming under /Game/Sequences/, display
     rates, tick resolutions, event function naming, and which sequences are safe to edit. -->

## Sequences

<!-- List important sequences and their purpose, for example:
     - /Game/Sequences/LS_Intro — 24 fps cinematic camera move; event calls BP_Director.OnIntroEvent
-->
