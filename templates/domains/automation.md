# Automation Domain Context

<!-- Automation test discovery and run conventions for CortexAutomation -->

## What CortexAutomation Does

`CortexAutomation` exposes the `automation` MCP domain (`automation_cmd`) for listing discoverable
Unreal automation tests, running filtered test jobs asynchronously, polling per-test results and
dirty packages, cancelling runs, and listing retained run summaries. It drives the editor's
automation controller for the local editor worker; it never writes content or reports.

## Commands

| Command | Purpose |
|---------|---------|
| `automation.list_tests` | Filter by `prefix`/`contains`; native `limit`/`cursor` page |
| `automation.run_tests` | Required `filters`, optional `exclude`/`timeout_seconds`/`job_id`; returns `job_id` immediately |
| `automation.get_run` | Compact summary + `field: "tests"` or `"dirty_packages"` page |
| `automation.cancel_run` | Stop a running job, wait for teardown, report partial counts |
| `automation.list_reports` | Retained run summaries newest first |

## Conventions

- Always pass `filters` (engine syntax: `StartsWith:Name`, `^Prefix`, `Suffix$`, substring,
  `+` alternatives, `Group:Name`); empty filters are refused. Poll `get_run` until `succeeded`,
  `failed`, `cancelled` or `timed_out`.
- Unknown job ids return `JOB_NOT_FOUND`; active automation or PIE returns `AUTOMATION_BUSY`;
  the listing is cached until a module load/unload (reload or restart the editor if a new test is
  missing) and active PIE is refused before a run starts;
  commandlet/missing automation modules return `NOT_AVAILABLE`.
- `get_run` diagnostic lists are bounded (10 per kind, 512 chars each) with `*_total` and
  `*_truncated`; `dirty_packages` is paged separately with `preexisting` provenance.
- Timeouts and cancellation are cooperative while the game thread is blocked. Cortex never saves
  packages; tests that touch assets are reported via `dirty_packages`.

## Project Notes

<!-- Record project-specific automation conventions: test path prefixes (e.g., Game.* or
     Project.*), required pre-run editor state, fixture tests, expected duration tiers, and which
     dirty packages are acceptable after test runs. -->

## Test Suites

<!-- List the standard test filters for this project, for example:
     - StartsWith:Project.Core — fast engine-filter gate
     - StartsWith:Project.Integration — slower multi-system suite
-->
