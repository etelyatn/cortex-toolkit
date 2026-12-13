---
name: cortex-metasound
description: Use when creating, reading, or editing MetaSound Sources and Patches in UnrealCortex - oscillators, graph inputs/outputs, connections, input literals, compile diagnostics, or auditioning a source through the metasound MCP domain.
---

# CortexMetaSound

Author and inspect `UMetaSoundSource` and `UMetaSoundPatch` assets through the `metasound`
MCP domain (`metasound_cmd`). This is a builder-API authoring surface: it does not open the
MetaSound editor, hand-edit serialized documents, or invent node classes.

Read `resources/metasound-development.md` before a first edit. It carries the command
contract, page and fingerprint rules, literal types, compile semantics and audition limits.

## Intent Routing

- "what does this MetaSound contain", "which nodes/pins/connections", "why doesn't it compile" -> Inspect Mode
- "create a source/patch", "add an oscillator", "wire this node to the output", "set a frequency" -> Author Mode
- "play it", "is it audible", "did the graph compile into a generator" -> Audition Mode

Always read before writing: `metasound_cmd get_graph` returns the canonical page document and
the fingerprint every mutator requires.

## Inspect Mode

1. Call `metasound_cmd(command="get_graph", params={"asset_path": "/Game/Audio/MS_Name.MS_Name"})`.
2. Read `page`, `pages`, `nodes` (with `class` and per-pin `inputs`/`outputs`), `edges`, graph
   `inputs`/`outputs`, and `format`/`one_shot` for sources.
3. Graph input names include the engine interface input `UE.Source.OnPlay`; user inputs appear
   beside it.
4. Keep the returned `fingerprint` object for the next write.
5. Call `metasound_cmd(command="compile", params={"asset_path": ...})` for a structural report.
   Diagnostics name the node (`node_id`, `node_name`) and the pin.

## Author Mode

1. Create the asset:
   - `create_source` with `format` (`mono`, `stereo`, `quad`, `5.1`, `7.1`) and
     `one_shot` (false for a loop). Saves by default.
   - `create_patch` for a callable graph. A patch has no playback surface; add outputs with
     `add_graph_output`.
2. Read `get_graph`, then pass its fingerprint as `expected_fingerprint` to every mutation.
   Use `dry_run: true` to validate a batch first; `save` defaults to false.
3. `add_node` takes a list: `{"class": "UE.Sine.Audio", "inputs": {"Frequency": 220}}`.
   Classes are `Namespace.Name[.Variant]` or a unique bare name (`Sine`); ambiguous bare names
   are refused with the candidates.
4. `add_graph_input` / `add_graph_output` take a list of `{name, type, default?}`. Types are
   registered MetaSound data types (`Float`, `Int32`, `Bool`, `String`, ...). Graph inputs
   require a default.
5. `connect` takes a list of `{from:{node,output}, to:{node,input}}`. `node` is a node GUID
   (from `get_graph`) or its unique name. An input that already has an edge is refused
   (`CONNECTION_EXISTS`); the tool never silently rewires it.
6. `set_input` takes a list of `{node, input, value}` and writes node input literals.
7. The format output pin name is engine-qualified: for a mono source the output node's input
   pin is `UE.OutputFormat.Mono.Audio:0` (stereo `...Stereo.Audio:0`/`Audio:1`). Read it from
   `get_graph` instead of guessing.
8. Re-read the fingerprint after every successful write.

## Audition Mode

`metasound_cmd(command="audition", params={"asset_path": ..., "seconds": 1.0})` plays a
Source on a real audio component and answers after the window. It refuses with
`COMPILE_FAILED` plus diagnostics before playback when the page has errors, `INVALID_OPERATION`
for a patch, and `NOT_AVAILABLE` when the editor has no audio device. `generator_created:true`
is the proof the graph reached playback; `AUDITION_FAILED` means no generator appeared.

## Write Discipline

- Page: a one-page document may omit `page`; a multi-page document requires `page` (name or
  GUID) and the tool refuses rather than guessing.
- Fingerprint: mutators require `expected_fingerprint` with `compiled_signature_crc`; a
  stale or CRC-less fingerprint is `STALE_PRECONDITION` with `current_fingerprint`.
- Batches are all-or-nothing: a bad class, pin, type or connection refuses the whole call and
  leaves the document unchanged.
- `save` defaults to false on mutations. Saving in a headless/no-audio process logs an engine
  warning; prefer the live editor for persistence checks.
- Literal types: booleans, integers, numbers (float) and strings only; anything else is
  `UNSUPPORTED_LITERAL_TYPE` with the type named.
