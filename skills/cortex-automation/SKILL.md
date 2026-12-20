---
name: cortex-automation
description: Use when listing, running, polling or cancelling Unreal automation tests through the Cortex automation domain - answering whether the project's automation tests pass, inspecting per-test results or dirty packages, or handling JOB_NOT_FOUND/AUTOMATION_BUSY/NOT_AVAILABLE refusals.
---

# CortexAutomation

Discover, run and collect Unreal automation tests through `automation_cmd`. This domain drives the
editor's automation controller for the local editor worker. It does not create tests, parse log
files, export engine HTML/JSON reports, or run more than one job at a time.

Read `resources/automation-development.md` before the first run. It carries the exact command
contracts, filter syntax, job states, paging fields and diagnostic caps.

## Intent Routing

- "what automation tests exist", "find tests by prefix" -> I want the list -> List Mode
- "run these automation tests", "check the test gate" -> Run Mode
- "are the tests done", "show failures/errors", "what got dirtied" -> Poll Mode
- "stop the test run" -> Cancel Mode
- "show recent test runs" -> Reports Mode

## List Mode

1. `automation_cmd(command="list_tests", params={"prefix": "Cortex.", "limit": 50})`.
2. The page reports `total`, `returned_count`, `has_more` and `next_cursor`; pass `next_cursor`
   back as `cursor` with the same `limit` for the next page. `prefix` and `contains` are
   case-insensitive full-name filters and compose with AND.
3. Each row carries `full_name`, `display_name`, `test_name`, `flags`, `enabled`, `tags`,
   `source_file` and `source_line`. Disabled or unsupported tests are not listed by the engine.
   The listing is cached until a module load/unload; if a newly registered test is missing, reload
   or restart the editor and list again.

## Run Mode

1. `automation_cmd(command="run_tests", params={"filters": ["StartsWith:Cortex.Data"], "exclude": ["Slow"], "timeout_seconds": 120})`.
   `filters` is required and never empty; use it to bound the run.
2. Keep the returned `job_id` (or supply your own `[A-Za-z0-9._-]{1,128}` `job_id` for later
   recovery). The reply is immediate: `status: "running"` and `test_count`.
3. Filter expressions are engine commandline syntax, joined by `+` for alternatives:
   `StartsWith:Name` (prefix plus dot), `^Name`, `Name$`, a bare substring, or `Group:Name`
   (configured settings group, including its Exclude rules). Tag-constrained groups are refused.
4. `run_tests` refuses while automation is already running (`AUTOMATION_BUSY`), while PIE is active,
   when another Cortex job/cleanup is active, or when automation is unavailable
   (`NOT_AVAILABLE`, with the reason). It is one-shot and cannot be called inside a core batch.
   Discovery is capped at 30 seconds; the overall timeout clock starts before test selection.

## Poll Mode

1. `automation_cmd(command="get_run", params={"job_id": "...", "limit": 50})` returns the compact
   summary plus one page of `tests`. Terminal statuses are `succeeded`, `failed`, `cancelled`,
   `timed_out`; keep polling while `status` is `running`.
2. `counts` has `total`, `passed`, `failed`, `skipped`, `running`, `not_run`. Each test row has
   `state`, `duration_seconds`, `errors`, `warnings` and `*_total` / `*_truncated` bounds (at most
   10 messages of 512 characters per kind).
3. Request dirty packages separately with `field: "dirty_packages"`; each row is
   `{package, file, preexisting}` and pages with its own cursor. `preexisting` means the package was
   already dirty before the run. Cortex never saves packages during a run.
4. `cancel_run` and `list_reports` need no paging; a `tests` cursor must be used with `field:
   "tests"`.

## Cancel Mode

Call `automation_cmd(command="cancel_run", params={"job_id": "..."})`. The direct route waits for
worker teardown and returns compact partial `counts` (completed tests stay `passed`/`failed`; the
in-flight test becomes `not_run`). Fetch details with `get_run`. Cancelling a terminal job returns its
summary unchanged; duplicate cancellation while stopping returns `INVALID_OPERATION`.

## Reports Mode

`automation_cmd(command="list_reports", params={})` lists the active and up to 32 retained terminal
runs newest first (`job_id`, `status`, timestamps, `counts`, `timeout_seconds`,
`dirty_package_count`). Unknown or evicted job ids return `JOB_NOT_FOUND`.

## What This Skill Cannot Do

Create or edit tests, force-stop a synchronous test that blocks the game thread, run inside a core
batch, run in commandlets/headless without the interactive editor, export engine HTML/JSON
reports, or list tests flagged `Disabled`.
