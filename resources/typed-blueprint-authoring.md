# Typed Blueprint Authoring

Single workflow reference for constructing a small typed adapter on an existing Blueprint or Widget
Blueprint: discover live, describe, preview, apply under a guard, verify by readback, persist only on
explicit authority. Routed here by `skills/cortex-blueprint`, `skills/cortex-umg` and
`skills/cortex-bp-migrate`.

This guide does not define the contract. The connected Editor owns it: `graph.get_authoring_context`,
`graph.describe_node`, `graph.apply_patch` and the profile schemas served by
`core.get_operation_schema`. Read the live schema before you build a request, and treat the values
published there as authoritative for field names, defaults, limits, families and errors.

## Live contract

Obtain `core.get_operation_schema` for `graph.get_authoring_context`, `graph.describe_node` and
`graph.apply_patch` through the connected Editor: it is the live command contract and returns what
the connected editor actually implements (source, editor instance, plugin build, router and the
command's parameters) — it **carries no policy verdict**. Respect the selected facade profile and
read what it actually does: `profile_operation_schema` reports which domains and commands the
profile allows — `UMGAuthoring` allows `umg`, `graph` and `core`, so it reports the graph operations
below as `policy_allowed: true` and an unrelated Blueprint-domain command as `policy_allowed: false`
with a blocked reason. That verdict is **schema discovery, not enforcement**: the profile does not
intercept a direct router call, so the real restriction comes from the external host's tool filtering.
Treat a reported block as the signal to stop and ask for the authorized path, never as proof that a
direct call would be refused.

Cached metadata, a capability fixture, or a prior-session success is not live capability evidence.
A missing command, a missing profile permission or an editor that does not know `graph.apply_patch`
means **blocked**: stop, record the editor and plugin identity, and request an authorized
rebuild/reload path. Never fall back to `core_cmd(batch_query)` composition, to the removed legacy
`blueprint_compose` update batch, to `run_python`, or to raw describe/add/connect calls to reach the
same mutation.

`graph.apply_patch` is a standalone command: every `core_cmd(batch_query)` rejects it before any
subcommand executes, regardless of rollback settings. Unrelated batches remain available. The patch
owns its own compile and save boundary; an outer batch cannot undo either. Call it directly
through `graph_cmd(command="apply_patch", params={...})`, or through
`blueprint_compose(mode="update", asset_path=..., patch={...})`, which forwards exactly one reviewed
envelope and owns the envelope `asset_path`:

- `patch.asset_path` that conflicts with the envelope asset (including an explicit `null`) is
  refused before forwarding with `INVALID_PATCH`.
- Legacy update fields supplied next to `patch` are refused as a mixed contract
  (`MIXED_UPDATE_CONTRACT`); the stale-write guard belongs inside `patch.expected_fingerprint`.
- `mode="update"` without `patch` fails with `MIGRATION_REQUIRED` and the message
  "mode='update' requires a 'patch' object". The legacy batch update route was removed and is never
  used as a fallback.

Create mode is a separate, unchanged route; this guide covers updates to existing assets.

### Refusal codes

| Code | Raised when |
|---|---|
| `MIGRATION_REQUIRED` | `mode="update"` arrived without a `patch` object (the removed legacy route is never a fallback). |
| `MIXED_UPDATE_CONTRACT` | Legacy update fields were supplied beside `patch`. |
| `INVALID_PATCH` | The facade rejects the patch's own shape: a conflicting `patch.asset_path`, a non-object or empty `patch`, or a flag that is not a JSON boolean. |
| `INVALID_FIELD` | Native shape validation: an unknown field, a malformed flag type (a boolean is never coerced), a missing required selector, or an unmapped reference. |
| `STALE_PRECONDITION` | The fingerprint or the preview token no longer matches the live state; nothing was mutated. |
| `DIRTY_EDITOR_STATE` | `save=true` against a package that is not clean. |
| `LIMIT_EXCEEDED` | A published request bound is exceeded, a non-prune graph scan exceeds `max_scanned_nodes`, or the MCP prune response-capacity boundary refuses an oversized or incomplete in-band preview or an oversized prospective apply. Preview response-capacity refusals report `approval_complete=false`, `response_size_chars`, `max_response_chars`, `removable_count` and `approved_count`; prospective-apply response-capacity refusals report `approval_complete=false`, `prospective_apply_size_chars`, `max_response_chars`, `removable_count` and `approved_count`. |
| `TYPE_MISMATCH` | A transfer boundary mapping is not type-compatible through the destination schema, or its destination pin is an expanded (struct-split) pin the transfer cannot prove. |
| `PIN_TYPE_MISMATCH` | A pin-to-pin connection inside a patch is disallowed by the target schema during preflight. |
| `INVALID_OPERATION` | The asset or graph state cannot carry the request: an ineligible `replace_entry` parent call, an unverified-rollback block, a cross-graph duplicate identity, a graph that is not the target declaration's graph, a prune entry identity owned by several graphs, or native prune scan exhaustion beyond `max_scanned_nodes`. A graph-wide preflight scan refusal reports `scan_limit`, `scanned_nodes` and `complete=false`; an island-partition scan exhaustion also reports `scanned_links`. Both are native `INVALID_OPERATION` refusals, distinct from MCP response-capacity refusal; an incomplete partition is never treated as an empty island. |
| `UNSUPPORTED_OPERATION` | An unknown `migration.op`; only the published operations are accepted. |

### Envelope

The native envelope (all fields published by the live schema):

| Field | Notes |
|---|---|
| `asset_path` | Full asset path; the request must name the same asset the facade forwards. |
| `target` | Locator: `graph_ref` with a canonical `graph_guid` (plus optional `subgraph_path`), or `implementation` with `owner_class` + `function_name`. In `graph_ref`, `graph_guid` names the **target** graph — a root graph or a nested composite child, exactly as `graph.get_authoring_context` publishes it; `subgraph_path`, when supplied, must equal that target's own root-relative path and is verified, so a pair that disagrees is refused (`INVALID_FIELD`) instead of addressing another graph. Pass a discovered locator through unchanged; never substitute a different GUID or path. Required by the authoring shell and by `replace_entry`; must be **absent** for `copy_subgraph` / `move_subgraph` / `prune_island`, which address their graphs inside `migration`. |
| `patch_id` | Caller-generated UUID that deterministically derives the identity of every new node. Reuse it for an idempotent repeat, never for a different mutation set. |
| `expected_fingerprint` | Stale-write guard copied from `graph.get_authoring_context`. Never fabricate or reuse a fingerprint across edits. |
| `nodes`, `connections`, `disconnect`, `pin_updates` | The authoring shell. One family identifier per node (a `CallFunction` with `call_kind: interface_message`, or the `Message` family with `function_name`, creates a `K2Node_Message` for an interface function), tagged defaults, structured edges. `disconnect` is an array of `{from, to}` pairs (output pin to input pin, same endpoint forms as `connections`) removed **before** any `connect` runs, so the default entry -> result link can be replaced in one apply; a link that does not exist is refused at preview. An exec input keeps its existing links and accepts several sources, except the implementation parent-call terminal, which stays single-link (splice it by disconnecting its entry link first); a data input is exclusive, and a planned second link or a link conflicting with a planned default is refused as a competing connection. |
| `migration` | The migration shell: exactly one operation per request. Never mixed with a non-empty authoring array. |
| `dry_run` | Preview only. Default `true`. |
| `compile` | Compile the target once after a reversible apply. Default `true`. |
| `save` | Persist after verified readback. Default `false`. |
| `allow_noop` | Permit an explicitly change-free patch instead of refusing it. Default `false`. |
| `expected_validation_hash` | Preview token; required when `dry_run=false`. It commits to the edit and the live fingerprint only: `compile`, `allow_noop` and `save` are execution flags and may differ between preview and apply. |

Booleans are strict JSON booleans and are **never coerced**: `1`, `"true"` and `"false"` fail with
`INVALID_FIELD` instead of silently selecting a default. Unknown fields fail too — there is no
lenient path.

The Editor publishes its own bounds (`graph.get_authoring_context` → `limits`, and the same bound
descriptions on the `graph.apply_patch` schema: node, edge, client-id, request-size and scan
budgets). Read them live; this guide does not restate numbers that the contract can change.

`disconnect` runs before both `pin_updates` and `connections` in preflight and apply, so one patch
can break a link and set the disconnected input's default (or replace its source). A link that
does not exist is still refused at preview.

### Graph text authoring (bulk edits)

For bulk graph work, migration diffs, or reviewable whole-graph changes, prefer the round-trippable
text route through `graph_cmd`: `export_text` → edit text → `diff_text` → `apply_text`. It is a text
front end over the same patch coordinator (one transaction, compile, readback, journaled rollback
and explicit save), not a second mutation engine.

- `graph_cmd(command="export_text", params={"asset_path": ..., "graph_guid": ...})` returns the
  canonical text, a `revision`, the live `fingerprint` and counts (`nodes`, `opaque`, `defaults`,
  `native_defaults`, `edges`); `out_path` writes raw UTF-8/LF text and returns `out_path`/`bytes`
  instead of inline `text`. Text format v1 is header `cortex-graph-text 1`, `asset "<object path>"`,
  `graph <guid> "<root-relative path>"`, then sorted `node <guid> <Family> <params>`,
  `opaque <guid> <class path>`, `default <guid> <pin> <literal>` and
  `edge <guid> <out-pin> <guid> <in-pin>` lines. Layout, comments, enabled state and breakpoints
  are omitted; composite bodies are separate graphs.
- Only round-trip-proven families are `node` lines (`CallFunction` including
  `call_kind:"interface_message"`, `VariableGet`, `VariableSet`, `Event`, `ComponentBoundEvent`,
  `DynamicCast`, `MacroInstance`, `SwitchEnum`, `ConstructObject`, `IfThenElse`,
  `ExecutionSequence`, `Self`, `Knot`, `MakeArray`, `SwitchInteger`, `SwitchString`). Everything
  else is `opaque` and preserved; opaque nodes still carry editable edges and lossless defaults.
  Unrepresentable stored defaults are read-only `{"kind":"native","value":...}` lines.
- `graph_cmd(command="diff_text", params={"asset_path": ..., "text": ...})` (or `text_path`) never
  mutates. It returns structured `diff.nodes/defaults/edges`, `counts`, `applicable`, `canonical`,
  optional `base_matches` (when `expected_revision` is supplied; never refuses) and bounded
  `refusals` (`node_retyped`, `opaque_retyped`, `opaque_create`, `not_text_authorable`,
  `not_round_trippable`, `native_default_edit`, `default_on_connected_input`, `not_default_pin`,
  `removal_blocked`, `unlinked_create_delegate`, `limit`). `out_path` writes the complete JSON
  report to a file and returns only a bounded summary (identity, revision, fingerprint,
  `base_matches?`, `canonical`, `applicable`, `counts`, `refusal_count`, `out_path`, `bytes`)
  without inline `diff`/`refusals` arrays. Explicit defaults that would clear a stored value are
  refused as `not_round_trippable`; omitted node lines are removal requests; omitted defaults
  inherit the live/constructor default (`defaults.inherited`).
- `graph_cmd(command="apply_text", params={"asset_path": ..., "text": ..., "expected_revision":
  ...})` requires the export's `expected_revision`; a stale value fails `STALE_PRECONDITION` with
  `details.current_revision` before mutation. **Default `dry_run=true`, `compile=true` performs
  apply → compile → readback → fatal re-export round-trip verification → verified rollback** and
  returns the real compile result; pass `compile=false` with `dry_run=true` for a pure preflight
  diff (`verified:null`, skipped compile/readback/roundtrip). Preview compile is unavailable
  (`compile_status:"unavailable"`, `verified:null`) when the Blueprint status is not up-to-date,
  the asset is blocked or PIE is active; transient preview side effects (dirty notifications,
  dependent recompilation, cleared breakpoints on removed nodes) are documented, while target
  authoring hash/generated state/dirty/status/revision/undo history and saved package stay
  unchanged. A preview compile readback or round-trip failure is a `VERIFICATION_FAILED`
  command error carrying the compact outcome after rollback; the asset is blocked only when
  rollback verification fails.
- A real apply (`dry_run=false`) returns only `diff_counts` (never diff lists) plus
  `verification {verified, checks, error_code?, message?}`, fresh `revision_after`/fingerprint and
  phase statuses. `save=true` is allowed only with `dry_run=false` and `compile=true` and a clean
  starting package. Empty diff returns `apply_status:"unchanged"` with no transaction, compile or
  save. `apply_text` is standalone (real apply is a one-shot MCP call; never inside
  `core_cmd(batch/batch_query)`), refuses pagination fields, and its revision replaces a separate
  `expected_fingerprint` parameter.

### Discovery before a request

1. `graph.get_authoring_context` for the asset: candidate graphs (with canonical GUIDs, kind,
   mutability, subgraph paths), the current fingerprint, and the published families. Note that its
   `target` parameter currently resolves only `graph_ref`: asking it to resolve an `implementation`
   target fails with `UNSUPPORTED_OPERATION`, so take the fingerprint without a target and supply
   `target.implementation` (`owner_class` + `function_name`) from the declaration you read. To resolve
   one graph by name instead of a GUID, pass `graph_name` (top level, or `target.graph_name` without a
   `graph_ref`; `graph_ref` keeps precedence): a name carried by several graphs is `INVALID_FIELD` with
   `details.candidates[{graph_guid, graph_name, graph_kind, subgraph_path}]`, a name carried only by
   nested graphs fails with `nested_candidates`.
2. `graph.describe_node` for every family you intend to use. It returns the canonical class, the
   accepted construction parameters and the pins that will exist, including the pins allocated from
   a class selector or an exposed-on-spawn input. Use its names; never guess a pin, an alias or a
   selector, and never carry a private catalog of them.
3. Read the existing graph (`get_subgraph`, `search_nodes`, `find_event_handler`) to learn the exact
   node GUIDs, pin names and current links you will connect to or update.

Outputs and event parameters are **edges**, not defaults. A structured endpoint must be wired: create
(or reuse) a `Self` node and wire its output to the create node's outer input — the input Blueprint
displays as `Outer`, whose addressable name `graph.describe_node` publishes is `self`. Address every
pin by the `PinName` describe publishes, never by a display or friendly name: a `DynamicCast` result
pin is `As` plus the target's display name, and a variable node's pin is the variable name. There is
no `$self` magic object reference, and a caller-supplied object literal in `defaults` in place of an
edge is refused rather than coerced. Tagged defaults are for unconnected input pins only; a default
and an edge on the same input, a default on an output pin, a kind that contradicts the pin's native
storage mode and an unresolvable class/object path all fail preflight.

## Preview

1. Inspect the exact asset and the exact graph or implementation target.
2. Build the intent from live canonical selectors and tags: `client_id` (1–32 ASCII letters, digits,
   `_` or `-`; `entry` is reserved), `node_class`, `params`, tagged `defaults`, and an optional
   `position` or `placement {relative_to, side, gap?, offset?}`. `placement.relative_to` accepts a
   `client_id` of this patch (including a later one), an existing node id/GUID, or the reserved
   `entry`/`result`/`parent_call` locator; placements resolve in dependency order and a cycle is
   refused. For a `graph_ref` target with exactly one live function entry or result node, `entry`
   and `result` also resolve without a prior graph read; implementation targets keep the planned
   `entry`/`result`/`parent_call` locators, and an ambiguous graph still needs GUIDs. A node with neither is auto-placed from its planned links (exec insertion between its
   neighbours, pure source left of its consumer, otherwise beside its single neighbour) and
   collision-checked; explicit `position` stays exact. `layout: {make_room: true}` opts in to
   shifting the established downstream exec closure when an insertion does not fit. `connections` and `disconnect` endpoints whose `from`/`to` carry exactly one identity (`client_id`, `node_guid`,
   `entry: true` for the implementation entry, `result: true` for the single function result node, or `parent_call: true` for the single parent-call node a BlueprintCallable override gets) plus `pin`.
3. Obtain the fingerprint and send the intent with `dry_run=true`, `compile=true`, `save=false`.
4. Keep `patch_id`, the returned `node_mappings`, `validation_hash` and the previewed intent
   together. The token is a precondition derived from the normalized intent, the fingerprint, the
   resolved symbols and the schema context — not an authentication secret, and not reusable after
   the state changes.

A preview never mutates, never compiles and never saves. It reports `changed`, `apply_status`/
`compile_status`/`readback_status`/`rollback_status`/`save_status` as `not_requested`, the live
before/after fingerprint and dirty state, the planned `locators`, and every planned or reused
identity in `node_mappings` (`reused_client_ids` names the deterministic nodes it would reuse).

Migration previews publish a bounded inventory: transfers report `crossing_edges`, `boundary`,
`dependencies`, `removal_set`, `internal_edges`, `node_count` and graph GUIDs; `prune_island` reports
its partition and scan counts. Prune approval uses a dedicated complete-or-refuse boundary, not
generic list truncation: the complete native preview is accepted only when its serialized response
fits `max_response_chars=40000`. Otherwise the caller receives a bounded refusal, never a partial
`removable` approval set. A native graph-wide preflight scan refusal reports `scan_limit`,
`scanned_nodes` and `complete=false`; an island-partition scan exhaustion also reports `scanned_links`.
These fields describe native traversal, not MCP response capacity. See **Bounded prune response and apply
preflight** below for refusal fields and the exact apply sequence.

`replayed_with_absent_source` is published on preview and apply. It is `true` when the source
locator you named no longer exists and the request was accepted as an idempotent replay of work this
patch id already performed; the response carries a diagnostic saying so. Absence alone never proves
that a destructive operation succeeded — read the current state before concluding anything.

## Apply

1. Require user/task authority for the exact mutation set before sending it.
2. Send the **same** intent with `dry_run=false` and `expected_validation_hash` from the preview.
   Keep `save=false` unless you have explicit persistence authority.
3. Compile once for a changed patch (the default), then inspect the canonical readback instead of
   assuming success.
4. Report the outcome by phase.

A stale fingerprint or a stale token fails `STALE_PRECONDITION` before any mutation. An identical
repeat reports `apply_status="unchanged"` and performs no compile, no save, no layout change and no
new undo entry. A partial or conflicting deterministic identity set is refused outright — not
completed, not repaired. Read the result by phase:

| Field | Meaning |
|---|---|
| `apply_status` | `applied`, `unchanged` or `failed`. |
| `compile_status` | `compiled`, `failed` or `not_requested` (an apply with `compile=false` never claims compile success). |
| `readback_status` | `matched` or `mismatched` — canonical identity comparison, never display text. |
| `rollback_status` | `restored` (exact restoration verified) or `unverified`. |
| `save_status` / `post_save_status` | `not_requested`, `saved`, `failed` / `verified`, `failed`. |
| `target_compile_count`, `recovery_compile_count` | Compiles actually performed. |
| `saved`, `blocked` | Persistence result and the blocked-for-mutation state. |
| `locators`, `node_mappings` | Durable identities to re-resolve, never transient pointers. |
| `fingerprint_before` / `fingerprint_after`, `dirty_before` / `dirty_after` | Live state around the patch. |
| `diagnostics` | Bounded (16 entries, 512 characters each, single omission marker). |

Read back through reads (`get_subgraph`, `search_nodes`, `blueprint_cmd(get_info)`) and compare the
canonical identities and tagged defaults the patch mapped, not the visual layout.

## Persistence

`save=true` is an explicit, separate disk boundary and the only step that persists. It requires
`compile=true` and a clean starting package; a dirty starting package is refused
(`DIRTY_EDITOR_STATE`) rather than silently persisting unrelated work. Persistence happens only after
a verified readback, so a successful compile is not a successful save and a preview never saves.

`save=true` commits the file and is never rolled back: if the save fails after a verified apply,
report an applied-but-unsaved state instead of replaying the graph mutation. `save=false` preserves
unrelated unsaved work in an already-dirty package.

A designer widget that is not a variable cannot be read or written by the graph patch. Repair it as a
**separate** `umg.set_widget_variable` operation, then refresh the context and obtain a fresh
fingerprint — the widget-variable repair is its own operation and is never part of the patch
transaction, and the pre-repair fingerprint must never be reused.

## Recovery

No blind retry. After a timeout, a lost response, a truncated or oversized response, save uncertainty,
a stale guard or an unverified rollback, read the current state first, reconcile the identities you
already have, and re-preview before sending anything again. A retried mutation with a stale guard or a
new identity is how a small failure becomes a duplicated graph.

The patch journals its own changes and reverses them exactly on a late failure. When restoration is
verified the result reports `rollback_status="restored"` and the asset stays usable. When it cannot
be verified the asset is **blocked from mutation** (`rollback_status="unverified"`, `blocked=true`)
and later graph mutations are refused with `INVALID_OPERATION` — plus a reason. Preserve the residual
diagnostics and escalate; do not restart, reload, save or clean the package to make the block go
away, and do not treat a blocked asset as successfully reverted.

Always report the original structured error together with the phase statuses. Never report a failed
phase, a dirty package or an unverified rollback as success.

## Migration operations (supported subset)

One operation per request, inside `migration`, never mixed with the authoring shell. Selectors and
identities come from the live context and reads; the shapes below are the contract, not a substitute
for `describe_node` and the schema.

### Bounded prune response and apply preflight

The `graph.apply_patch` profile publishes the MCP-owned
`mcp_limits.max_response_chars=40000`. This is a delivery limit, not a native request parameter.
`max_scanned_nodes` remains the native traversal bound; it is not a response-capacity limit and does
not define a prune node-count cap.

A prune preview is complete-or-refuse: MCP accepts it only when native `complete=true` and the
serialized preview fits the response budget. A response-capacity refusal returns `LIMIT_EXCEEDED`
for an oversized or incomplete in-band preview, with `approval_complete=false`, `response_size_chars`,
`max_response_chars`, `removable_count` and `approved_count`; the refusal envelope itself fits the
same response budget.
A native graph-wide scan exhaustion returns `INVALID_OPERATION` with `scan_limit`, `scanned_nodes`
and `complete=false` before the island-partition scan. An island-partition scan exhaustion also
reports `scanned_links`. Both are native traversal refusals, not response-capacity refusals, and
neither uses the response-capacity refusal fields. In either case, an incomplete partition is never
treated as an empty or approvable island.

For a prune apply, the MCP boundary performs a pre-mutation, non-mutating native preflight.
The preflight uses `dry_run=true` and `save=false`, omits `expected_validation_hash`, and does not
compile or save. It retains `expected_fingerprint` and the caller's approved GUIDs. The fresh preview's
`validation_hash` must match the caller's `expected_validation_hash`, and the native approved GUID set
must exactly match the nonempty set the caller approved. MCP estimates the prospective apply response;
if it exceeds `max_response_chars`, it returns `LIMIT_EXCEEDED` with `prospective_apply_size_chars`
before dispatching the mutation. The bounded refusal envelope also fits the budget. If it fits, MCP sends
the mutation once, and native code revalidates the current state.

Use this approval sequence:

1. Request the partition preview and receive the complete `removable` inventory.
2. Approve that exact GUID set, then request an exact approved-set preview.
3. Apply with the **second preview token**, which is bound to the exact approved set.

The partition-preview token alone does not authorize the later set. The MCP boundary refuses
`limit`, `cursor`, `offset` and `page` on every `graph.apply_patch` before native dispatch; generic
pagination never participates in mutation approval. Unrelated read pagination remains separate from
the mutation boundary.

Prune mutation dispatch is one-shot. After an ambiguous transport result, a lost response, or an
unexpected oversized post-apply response, do not blindly retry. Reconcile by patch identity and
readback first. A compact post-apply response preserves authoritative outcome/error fields and sets
`reconciliation_required=true` when data is omitted.

### Lossless large-island inventory retrieval remains unsupported

An island can be pruned through MCP only when its complete preview and conservative prospective
apply response fit the response budget; otherwise the safe pre-mutation refusal applies. A separate
lossless or resumable large-island inventory retrieval is future scope and outside #102. The
bounded response guard is tracked at [CortexSandbox #102](https://github.com/etelyatn/CortexSandbox/issues/102).

**Stop and reconcile** whenever an inventory or outcome is missing or ambiguous. Never approve a
partial set, reconstruct GUIDs from a read to force approval, or send a second mutation to discover
the first mutation's result. Read current state, reconcile the identities already issued, and obtain
a fresh preview before any newly authorized mutation.


**`replace_entry`** — replace a stale inherited implementation entry while preserving the downstream
body:

```json
{"op":"replace_entry",
 "source":{"graph_ref":{"graph_guid":"…"},"entry_node_guid":"…"},
 "pin_map":[{"entry":"input","from_pin":"…","to_pin":"…"}],
 "remove_shadowing_member":false}
```

It requires `target.implementation` (`owner_class`, `function_name`), refuses a `call_kind="parent"`
target (`replace_entry` preserves the body and never authors a parent call), and removes a shadowing
Blueprint variable only when `remove_shadowing_member=true` and the reference set is provably
interior to the asset. Every visible pin of the replacement terminator must be mapped exactly once.

**`copy_subgraph` / `move_subgraph`** — bounded same-asset transfer of a selected node set between
two graphs, with an explicit boundary mapping for every crossing edge:

```json
{"op":"copy_subgraph",
 "source":{"graph_ref":{"graph_guid":"…"},"node_guids":["…"]},
 "destination":{"graph_ref":{"graph_guid":"…"}},
 "boundary":[{"from":{"node_guid":"…","pin":"…"},"to":{"node_guid":"…","pin":"…"}}]}
```

`target` must be absent. A crossing edge needs exactly one boundary entry; an expanded (struct-split)
destination pin, an incompatible pin type, a destination that already owns the planned identity in
another graph, or a partial selection (neither a fresh transfer nor a complete replay) is refused.
`move_subgraph` needs a destination graph different from the source.

**`prune_island`** — remove only the uniquely owned execution island of one entry:

```json
{"op":"prune_island",
 "source":{"graph_ref":{"graph_guid":"…"},"entry_node_guid":"…"},
 "approved_node_guids":["…"]}
```

Preview without `approved_node_guids` publishes the partition. The MCP route returns a complete
preview or a capacity refusal, never a partial approval inventory. For a complete preview, echo
exactly its `removable` set in the approved intent, **preview that exact intent again**, then apply
with its new validation hash — approval changes the reviewed request. `awaiting_approval` flips after
approval; `reused` marks an idempotent replay.

A preview or prospective-apply capacity refusal is pre-mutation; do not approve an incomplete or
unavailable inventory. After a lost or ambiguous apply outcome, or an unexpected oversized
post-apply response, **Stop and reconcile** before any retry. Lossless retrieval of inventories too
large for the bounded route remains future scope; see the preceding section.

`complete=false` means the scan budget was exhausted — it never means "empty island". Never send an
empty approved set, and never substitute disconnect-plus-orphan-deletion for ownership-aware
pruning: a node the entry does not uniquely own is `shared` or listed in `blocked_nodes` and stays.

`prune_island` removes reroute knots whose links all stay inside the removed set with the island (no `additional_node_guids`). The opt-in `migration.include_result_producers: true` (strict boolean, default `false`) additionally removes pure data nodes whose only consumers are removed nodes or a retained function result node; the severed result pins keep their stored default and each severed link is journaled.

## When something is wrong

| Situation | Required next action |
|---|---|
| Live command absent | Stop, record editor/plugin identity, request an authorized rebuild/reload path; no fallback mutation. |
| Designer widget not variable | Isolated guarded UMG repair, then fresh context/preview. |
| Static validation error | Correct only from the returned canonical contract; respect the facade retry budget. |
| Stale fingerprint/token | Inspect changed state and re-preview; do not overwrite. |
| Partial/conflicting deterministic IDs | Reconcile the existing graph; do not append or delete to force a match. |
| Compile/readback failure, rollback verified | Report failure and restored state; no save. |
| Rollback unverified | Stop writes; preserve residual detail and escalate. |
| Save failed after verified apply | Report applied-but-unsaved state; do not replay graph mutation. |
| Lost response | Read current state first; an absent source alone does not prove a destructive operation succeeded. |
| Unexpected oversized post-apply or ambiguous outcome | **Stop and reconcile** current state before any retry; never proceed on a partial approval set or resend. A preview/apply-preflight capacity refusal is pre-mutation and is not an approval. |

## Examples

`examples/typed-blueprint-authoring/` holds executable JSON intent fixtures with their live-bindings
table: the authoring preview/apply pair, `replace_entry`, `copy_subgraph`, `move_subgraph` with
explicit boundary mappings, `prune_island` preview plus approved-set apply, and the negative requests
that must be refused. Every fixture states which parts are bound live; none of them contains a
fingerprint, a validation token or a fabricated GUID.
