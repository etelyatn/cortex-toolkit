# Sequencer Domain Context

<!-- Level Sequence authoring conventions for CortexSequencer -->

## What CortexSequencer Does

`CortexSequencer` exposes the `sequencer` MCP domain (`sequencer_cmd`) for creating and
editing Level Sequences: bindings, transform/float/bool/event/audio/camera-cut tracks,
sections, keys, event endpoints, playback ranges and validation. It does not play sequences,
open Sequencer, or author Control Rig/camera rigs.

## Commands

| Command | Purpose |
|---------|---------|
| `sequencer.create` | Create a LevelSequence with explicit display rate/tick resolution; saves by default |
| `sequencer.get` | Canonical readback and fingerprint |
| `sequencer.add_binding` | Possessable actor or spawnable class/Blueprint/instance |
| `sequencer.add_track` | transform, float, bool, event, audio, camera_cut |
| `sequencer.add_section` | Half-open section; sound for audio, camera binding for camera-cut |
| `sequencer.set_keys` | Replace float/bool/transform channel keys |
| `sequencer.add_event_key` | Director-endpoint call to an existing zero-parameter UFUNCTION |
| `sequencer.set_range` | Set the half-open playback range |
| `sequencer.validate` | Section/key/event/camera-cut checks |

## Time and Writes

Every frame input requires `time_unit` (`tick` or `display`). Conversions are exact and never
rounded; fractional/overflowing values are `TIME_NOT_REPRESENTABLE`. Ranges are half-open
`[start, end)`; readback reports both units, exactness and boundedness.

A spawnable binding's `track_index` 0 is the engine's `spawn` track and takes no sections or
keys; use the `track_index` returned by `add_track`.

Every write except `create` requires the `fingerprint` object from a read as
`expected_fingerprint`. Re-read after every write. `save` defaults to false on mutations and
true on create.

## Event Keys

Event keys call an existing zero-parameter, zero-return, non-editor-only `UFUNCTION` on the
bound object through a generated director Blueprint endpoint. Create the function with the
Blueprint domain first; this domain only binds it. A missing/failed endpoint is
`EVENT_ENDPOINT_COMPILE_FAILED`.

## Boundaries

Not supported: Control Rig, camera rigs, take recording, sub-sequences/shots, marked frames,
director authoring beyond generated call endpoints, event payload parameters, audio
volume/fade, material/particle tracks, imported animation tracks, playback control and
Sequencer UI.

## Project Notes

<!-- Record project-specific sequence conventions: naming under /Game/Sequences/, display
     rates, tick resolutions, event function naming, and which sequences are safe to edit. -->

## Sequences

<!-- List important sequences and their purpose, for example:
     - /Game/Sequences/LS_Intro — 24 fps cinematic camera move; event calls BP_Director.OnIntroEvent
-->
