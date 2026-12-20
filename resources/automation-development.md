# Automation Development

`automation_cmd` lists, runs, polls and cancels Unreal automation tests through the editor's
automation controller. Read `skills/cortex-automation/SKILL.md` for routing.

## Commands

| Command | Params | Result |
|---|---|---|
| `list_tests` | `prefix?`, `contains?`, `limit?` (1-200, default 50), `cursor?` | `total`, `returned_count`, `has_more`, `next_cursor`, `tests[]` |
| `run_tests` | `filters` (required, 1-32 strings), `exclude?`, `timeout_seconds?` (default 300, max 3600), `job_id?` | `job_id`, `status: "running"`, `test_count` |
| `get_run` | `job_id`, `field?` (`tests` default or `dirty_packages`), `limit?`, `cursor?` | summary + one page of the selected field |
| `cancel_run` | `job_id` | compact summary after worker teardown (or terminal summary) |
| `list_reports` | none | `count`, `reports[]` newest first |

Every command rejects undeclared parameters with `INVALID_FIELD`. Error codes include
`JOB_NOT_FOUND`, `NO_MATCHES`, `NOT_AVAILABLE`, `AUTOMATION_BUSY`, `JOB_ALREADY_EXISTS` and
`INVALID_CURSOR` plus the standard `INVALID_FIELD`.

## Filter syntax

`filters` and `exclude` use engine commandline tokens joined by `+` for alternatives:

- `StartsWith:Cortex.Data` — prefix match; the engine appends `.` unless present, so it matches
  tests beneath `Cortex.Data.`.
- `^Cortex.Data` — raw prefix match.
- `Slow$` — suffix match.
- `CurveTable` — case-insensitive substring.
- `Group:Smoke` — expands a configured `UAutomationControllerSettings` group, preserving its
  per-filter `Exclude` rules. A group with tag predicates cannot be evaluated from settings and is
  refused with `INVALID_FIELD` rather than widening the selection.

Empty expressions, empty `+` alternatives, empty anchors (`^`, `$`, `StartsWith:`) and unknown groups
are refused. Exclude filters remove matching tests after the include selection. The engine's
`Automation.TestTagGlobalFilter` CVar is not applied.

## Job lifecycle

1. `run_tests` validates the request, rejects duplicate `job_id` before busy checks, requires the
   editor automation modules, refuses active PIE or an already-running automation session, filters
   the test list, and starts discovery. It returns immediately with `test_count`.
2. Discovery waits for the local editor worker (verified by `FApp::GetInstanceId()`), builds the
   report tree, enables exactly the selected full paths and starts the run. Discovery is capped at
   30 seconds (or `timeout_seconds` if smaller) and reports `timed_out` if the worker never replies.
3. `get_run` while running reflects live report states; terminal results are frozen. Normal
   completion marks `succeeded` when no test failed and every selected test ran; failed tests or
   infrastructure failures mark `failed`. Missing reports surface as `not_run` and fail the run.
4. `timeout_seconds` covers the whole job from admission, including synchronous test selection;
   expiry requests `StopTests()` and enters a stopping phase until worker teardown is observed, then
   reports `timed_out`.
5. `cancel_run` stops a running job (or a discovery-phase job synchronously), waits for worker
   teardown on the direct route and reports `cancelled` with partial counts.
6. After a terminal state Cortex restores the pre-run enabled test selection. It does not override
   the controller's `KeepPIEOpen` setting; active PIE refuses admission, and tests that start PIE
   rely on the controller's normal completion/`StopTests()` cleanup when `KeepPIEOpen` is false
   (the default). Abandoned discovery is drained (up to 30 s) before another run is admitted.

## Results and paging

`get_run` summary fields:

- `job_id`, `status` (`running | succeeded | failed | cancelled | timed_out`), `started_at`
  (UTC ISO-8601), `elapsed_seconds`, `test_count`, `dirty_package_count`, optional `message`,
  optional `cancel_requested` while a cancel is stopping.
- `counts`: `{total, passed, failed, skipped, running, not_run}` where `total == test_count`.
- `field`: the selected page array and `returned_count`, `has_more`, `next_cursor`.

`field: "tests"` rows:

```json
{"full_name": "Cortex.Data.CurveTable.ListCurveTables", "state": "passed",
 "duration_seconds": 0.012, "errors": [], "warnings": [],
 "errors_total": 0, "warnings_total": 0,
 "errors_truncated": false, "warnings_truncated": false}
```

- `state`: `passed | failed | skipped | running | not_run`.
- At most 10 error messages and 10 warning messages are included per test, each truncated to 512
  characters; `*_total` and `*_truncated` report what was bounded.

`field: "dirty_packages"` rows are `{package, file, preexisting}` sorted by package name. The
snapshot is taken at terminal state after worker teardown; `preexisting` marks packages already dirty
at admission. `dirty_package_count` is present in every summary; the list is empty until terminal.

Cursor tokens are opaque: `<field>:<offset>` for `get_run` (must match the requested field) and a
decimal offset for `list_tests`. Invalid or out-of-range cursors return `INVALID_CURSOR`. The MCP
router treats both commands' `limit`/`cursor` as native-owned and refuses an oversized page
complete-or-refuse without an advancing cursor; lower `limit` (a test row is bounded by the
diagnostics caps, so `limit: 1` always fits).

## Examples

```json
automation_cmd(command="list_tests", params={"prefix": "Cortex.Automation", "limit": 20})
automation_cmd(command="run_tests", params={"filters": ["StartsWith:Cortex.Data", "Slow$"], "exclude": ["Stress"], "timeout_seconds": 180})
automation_cmd(command="get_run", params={"job_id": "job-id", "field": "tests", "limit": 50})
automation_cmd(command="get_run", params={"job_id": "job-id", "field": "dirty_packages"})
automation_cmd(command="cancel_run", params={"job_id": "job-id"})
automation_cmd(command="list_reports", params={})
```

## Limits and refusals

- `NOT_AVAILABLE` — not in the interactive editor (commandlet), automation tests are not compiled,
  or the AutomationController/AutomationWorker modules are unavailable; the message names why.
- `AUTOMATION_BUSY` — PIE is active, another automation session is running, or this domain is
  still stopping/draining a previous job.
- `NO_MATCHES` — filters/exclude select no tests.
- `JOB_ALREADY_EXISTS` — a supplied `job_id` is active or retained.
- One Cortex job at a time; 32 terminal jobs retained. Disabled tests are not listed; unbounded
  runs are refused (filters required).
- Deadline and cancellation are cooperative: a synchronous test that blocks the game thread delays
  the controller tick and Cortex's ticker. Engine test exclusions/environment checks can report a
  selected test as `skipped`; skipped does not fail the run.
- Running tests may dirty packages (reported, never saved by Cortex). The test listing is cached
  per backend until a module load/unload event; if a newly registered test is missing, reload or
  restart the editor and list again. The engine test modules may log duplicate automation-tag
  warnings on repeated test-list refreshes; those are engine test-side warnings and do not alter
  Cortex test results.
