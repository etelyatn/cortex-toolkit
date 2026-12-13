# MetaSound Domain Context

<!-- MetaSound authoring conventions for CortexMetaSound -->

## What CortexMetaSound Does

`CortexMetaSound` exposes the `metasound` MCP domain (`metasound_cmd`) for creating and editing
MetaSound Sources and Patches with the engine Builder API: graph inputs/outputs, nodes,
connections, input literals, structural compile diagnostics and source audition. It does not
open the MetaSound editor, author pages/variables, or invent node classes.

## Commands

| Command | Purpose |
|---------|---------|
| `metasound.create_source` | New source with a format and one-shot/loop mode; saves by default |
| `metasound.create_patch` | New patch; add graph outputs to make it callable |
| `metasound.get_graph` | Canonical page document: nodes, pins, edges, graph inputs/outputs, fingerprint |
| `metasound.add_node` | Add nodes by registered class with optional input literals |
| `metasound.connect` | Connect outputs to inputs; never rewires an existing input |
| `metasound.set_input` | Set node input literals |
| `metasound.add_graph_input` | Add graph inputs with a type and default |
| `metasound.add_graph_output` | Add graph outputs with a type and optional default |
| `metasound.compile` | Structural diagnostics with node and pin names |
| `metasound.audition` | Play a source for a bounded window; reports generator creation |

## Reads and Writes

Read with `get_graph` and pass its `fingerprint` object as `expected_fingerprint` to every
mutation. `dry_run` validates a batch without writing; `save` defaults to false. Multi-page
documents require an explicit `page`. Node classes are `Namespace.Name[.Variant]` (the standard
sine is `UE.Sine.Audio`) or a unique bare name. Format output pins are engine-qualified, for
example `UE.OutputFormat.Mono.Audio:0`.

## Boundaries

Not supported: page authoring/removal, graph variables, node/connection removal, presets,
custom native node classes, and operator-level compile diagnostics. `compile` is structural;
`audition` is the playback proof and needs a live audio device.

## Project Notes

<!-- Record project-specific audio conventions: naming under /Game/Audio/, default formats,
     common graph inputs (for example Speed/Health), and which sources are safe to edit. -->

## Audio Assets

<!-- List important MetaSounds and their purpose, for example:
     - /Game/Audio/MS_EngineLoop — looping engine tone driven by the Speed graph input
-->
