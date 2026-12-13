# MetaSound Development

`metasound_cmd` creates, reads and edits `UMetaSoundSource`/`UMetaSoundPatch` assets with the
engine Builder API. All examples use real command and parameter names. Read
`skills/cortex-metasound/SKILL.md` for routing.

## Read model

`metasound.get_graph` returns:

- `asset_path`, `asset_class` (`MetaSoundSource`/`MetaSoundPatch`)
- `format`, `one_shot` for sources
- `page` (`name`, `id`) and `pages[]` (`name`, `id`, `is_default`)
- `nodes[]`: `id`, `name`, `class_id`, `class` (`namespace`, `name`, `variant`, `full_name`,
  `type` such as `External`/`Input`/`Output`/`Template`), and per-pin
  `inputs[]`/`outputs[]` with `name`, `type`, `connected`, and `default` when a literal is
  resolvable
- `edges[]`: `{from:{node,output}, to:{node,input}}`
- graph `inputs[]` (`name`, `type`, `default`) and `outputs[]` (`name`, `type`)
- `fingerprint`

Node ids are GUID strings and stay stable across reads, so comparing two exports shows only
what changed. Node and pin names are engine-assigned; the format output pin is qualified, for
example `UE.OutputFormat.Mono.Audio:0`.

## Pages

A one-page document may omit `page`. A multi-page document requires `page` (name or page GUID)
on reads and writes; without it the tool refuses with `PAGE_REQUIRED` and the available pages.
The default page is named `Default` and is the builder's initial target.

## Create

```json
metasound_cmd(command="create_source", params={
  "asset_path": "/Game/Audio/MS_Engine",
  "format": "mono",
  "one_shot": false,
  "save": true
})
```

`create_source` / `create_patch` are the only unguarded writes; existing assets are
`ASSET_ALREADY_EXISTS`, mounted roots and malformed paths are `INVALID_VALUE`. Creation writes
nothing to disk by itself; `save:true` (the default) is the persistence step.

## Node classes

`class` is `Namespace.Name[.Variant]` (`UE.Sine.Audio`), a unique bare name (`Sine`), or
`{namespace?, name, variant?, major_version?}`. Only classes with the engine's `Referenceable`
access flag are accepted; ambiguous bare names are `AMBIGUOUS_CLASS` with sorted candidates,
unknown full names are `CLASS_NOT_FOUND`.

Inputs are a pin-name to value map on the same call:

```json
metasound_cmd(command="add_node", params={
  "asset_path": "/Game/Audio/MS_Engine.MS_Engine",
  "expected_fingerprint": {...},
  "nodes": [
    {"class": "UE.Sine.Audio", "inputs": {"Frequency": 220}}
  ]
})
```

Literal values must match the pin data type: bool -> Boolean, integer -> Integer, number ->
Float, string -> String. Unknown pins are `PIN_NOT_FOUND`; unsupported or mismatched values
are `UNSUPPORTED_LITERAL_TYPE`; both name the class and pin and mutate nothing.

## Graph inputs and outputs

```json
metasound_cmd(command="add_graph_input", params={
  "asset_path": "...",
  "expected_fingerprint": {...},
  "inputs": [{"name": "Frequency", "type": "Float", "default": 440}]
})
```

`type` is a registered MetaSound data type. Graph inputs require `default`; duplicate names are
`NAME_COLLISION`. `add_graph_output` mirrors this (`outputs`) and makes a patch callable. The
engine interface input `UE.Source.OnPlay` is part of the document and appears in `inputs`.

## Connections

```json
metasound_cmd(command="connect", params={
  "asset_path": "...",
  "expected_fingerprint": {...},
  "connections": [
    {"from": {"node": "<sine id>", "output": "Audio"},
     "to":   {"node": "<output node id>", "input": "UE.OutputFormat.Mono.Audio:0"}}
  ]
})
```

`node` is a node GUID or its unique name in the page (`AMBIGUOUS_NODE` if a name repeats).
Pre-validation checks endpoints, data/access compatibility through the engine's edge rules, and
refuses any input that already has an incoming edge (`CONNECTION_EXISTS` with the current edge
in the details) so an existing connection is never silently replaced. Batches are
all-or-nothing.

## Write discipline

- Mutators require `expected_fingerprint` (from `get_graph`) with `compiled_signature_crc`;
  missing or stale is `STALE_PRECONDITION` with `current_fingerprint`.
- `dry_run: true` validates the whole batch and returns `changed: 0` without dirtying or
  saving; the command never mutates in dry run.
- `save` defaults to false. A successful mutation returns `changed`, `page`,
  `saved_packages`, and the new `fingerprint`; re-read before the next write.
- Every mutation runs in one transaction. A late refusal cancels it, leaving the document
  byte-identical.

## Compile

`metasound.compile` is a structural check, not an operator build. It reports:

- `MISSING_REQUIRED_INPUT`: a graph output has no connection and cannot be satisfied by a
  literal (every `Audio` output; other types only when no node literal, class default or type
  default exists). `node_id`, `node_name` and `pin` are set.
- `UNKNOWN_NODE_CLASS`: a node references a class the document does not define.
- `BROKEN_EDGE`: an edge endpoint does not exist.
- `MISSING_GRAPH_OUTPUT`: the page has no graph output node.

`compiled` is true only without errors. `diagnostic_limit` defaults to 200 (max 1000);
`total_count` and `truncated` make the cap explicit. A Trigger output such as a one-shot
`OnFinished` with its type default is not an error.

## Audition

`metasound.audition` requires a Source, an editor world and a live audio device. It runs the
structural compile on the document's default page first and refuses with `COMPILE_FAILED` plus
diagnostics before playback.
Otherwise it plays the asset on a transient audio component for `seconds` (0.1-10, default 1),
answers deferred, and reports `auditioned`, `generator_created`, `audio_component_id`,
`format` and `one_shot`. `generator_created:true` proves the graph reached a MetaSound
generator; no generator is `AUDITION_FAILED`. A patch is `INVALID_OPERATION`; no audio device is
`NOT_AVAILABLE`; an overlapping audition is `AUDITION_IN_PROGRESS`.

## Error codes

`ASSET_NOT_FOUND`, `ASSET_ALREADY_EXISTS`, `INVALID_FIELD`, `INVALID_VALUE`,
`INVALID_OPERATION`, `CLASS_NOT_FOUND`, `AMBIGUOUS_CLASS`, `NAME_COLLISION`,
`STALE_PRECONDITION`, `SAVE_FAILED`, `LIMIT_EXCEEDED`, `NOT_AVAILABLE`, `EDITOR_NOT_AVAILABLE`,
`COMPILE_FAILED`; domain codes `PAGE_REQUIRED`, `PAGE_NOT_FOUND`, `NODE_NOT_FOUND`,
`AMBIGUOUS_NODE`, `PIN_NOT_FOUND`, `PIN_TYPE_MISMATCH`, `CONNECTION_EXISTS`,
`UNSUPPORTED_LITERAL_TYPE`, `AUDITION_FAILED`, `AUDITION_IN_PROGRESS`.

## Limits and gotchas

- Batch caps: 200 nodes, 400 connections, 400 input literals, 100 graph inputs/outputs.
- MetaSound classes are engine-registered; the standard oscillators are `UE.Sine.Audio`,
  `UE.Saw.Audio`, etc. Search the class registry through the bare-name form when unsure.
- Reads never create a document builder and never compile.
- Saving in a headless/no-audio process (`-nosound`, commandlet without
  `-AllowCommandletAudio`) makes the engine log a `PreSaveAsset` warning and persist nothing;
  use the live editor for persistence and audible checks.
- Out of scope: page authoring/removal, graph variables, node/connection removal, presets,
  custom native node classes, and operator-level diagnostics beyond the structural report.
