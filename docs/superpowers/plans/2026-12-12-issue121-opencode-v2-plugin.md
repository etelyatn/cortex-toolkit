# OpenCode 2.x install: V2 plugin port (issue #121) Implementation Plan

**Goal:** Make the documented OpenCode install register all 15 `cortex-*` skills on OpenCode 2.x, restore the opt-in session-context/compaction injection, and make a broken install visibly broken instead of silent.

**Issue:** https://github.com/etelyatn/cortex-toolkit/issues/121 (reporter etelyatn, OpenCode 2.5.1, Windows).

## Root cause (verified on OpenCode 2.5.1, `opencode` CLI installed)

1. V2 configuration prefers `plugins` and can normalize the V1 `plugin` key (`/docs/build/plugins/migrate-v1`; verified live: a `plugin` entry loaded the fixed plugin, and keeping both forms loads it twice and fails one copy with `Duplicate plugin ID`). The docs still need the current key; the reported silent failure came from the implementation, not only the key name.
2. V2 resolves a configured local plugin path only through `package.json` `name` + `exports` (or a root `server`/`index` file). The repo's `package.json` declares only `main`, so `./cortex-toolkit` resolves to nothing, silently. Repro: `plugins: ["<repo>"]` yields zero skills and no plugin entry in `/api/plugin`.
3. The shipped plugin is V1 (`export const CortexPlugin = async (...) => ({ config, ... })`). V2 requires `export default Plugin.define({ id, setup(ctx) })`; no V1 hook runs on V2.
4. The V1 `config` hook pushed `config.skills.paths`. V2 has no config hook; skills come from the `skills` config array or `ctx.skill.transform`.

## Decisions

- **D1 V2 only.** Replace the V1 implementation. The repo has no V1 install pin, current OpenCode is 2.5.1, and leaving a V1 `export` file in `.opencode/plugins/` makes installed packages load a plugin that cannot run. No dual-API shim (project rule: no backward compatibility).
- **D2 Skills from the plugin.** Register `skills/*/SKILL.md` through `ctx.skill.transform` (`id` = directory name, frontmatter `name`/`description`, body without frontmatter, absolute `path`). This keeps the one-entry `plugins` install working for both vendored (`./cortex-toolkit`) and git (`cortex-toolkit@git+...`) installs; a bare `skills` path would not resolve for a git-installed package. Skip an ID that already exists so a user `skills` entry wins.
- **D3 Context hooks.** `hooks.session_context` keeps its opt-in gate (`config.yaml`, `config.local.yaml` shadowing). The project directory is resolved per hook call from the session, not from the plugin package path or `ctx.location`: `await ctx.session.get({ sessionID: event.sessionID })` returns `Session.Info` with `location.directory` (verified in `@opencode/schema@2.5.1`), which is correct for vendored, git, global, and worktree sessions. Any lookup failure skips injection (fail closed, like the unreadable-config path). Implement with `ctx.session.hook("context", ...)` (push the assembled context into `event.system` when the marker is absent) and `ctx.session.hook("compaction", ...)` (project context as a system part). The tool mapping is updated for V2 (`shell`, not the V1 `bash`). `editor_guard` stays out of scope for this port by choice; V2 does expose a `ctx.tool.hook("execute.before", ...)` equivalent if it is wanted later.
- **D4 Fail loudly in docs, not code.** A V2 load failure now surfaces as a `failed` plugin state; the install docs must include a verification step that proves skills are registered (`opencode api get /api/skill` / skill list, `opencode plugin list`) instead of "restart and it should work". Docs also warn against keeping both the old `plugin` and new `plugins` forms, which loads the plugin twice and fails one copy with a duplicate ID.
- **D5 Manifest.** `package.json`: add `"exports": { ".": "./.opencode/plugins/cortex.js" }` and drop `main` (the V1 entry point no longer exists). Update both tests that pin `main` (`tests/test-opencode-plugin.sh`, `tests/test-codex-plugin.sh:125`) to assert the `exports` contract. Keep the repo private and dependency-free (the host provides `@opencode/plugin`; verified with a local plugin dir that imports it with no `node_modules`).

## Files

- `.opencode/plugins/cortex.js` — V2 server part (skills transform, opt-in context + compaction hooks).
- `package.json` — `exports`, remove `main`.
- `.opencode/INSTALL.md`, `README.md`, `docs/opencode-setup.md`, `skills/cortex-setup/SKILL.md` — `plugins` key, OpenCode 2.x wording, verification gate, `cortex-setup` writes `plugins` and checks registered skills.
- `tests/test-opencode-plugin.sh`, `tests/test-codex-plugin.sh` — static contract for the V2 manifest/export/docs (updated from V1 assertions, including the shared `main` pin).
- `tests/test-opencode-hooks.sh` — behavior probe with a stubbed `@opencode/plugin`: skill registration, opt-in off/on/local shadow/unreadable config, context and compaction text.
- Version bump to 0.12.46 in `package.json` + the four plugin manifests (separate `chore(release)` commit).

## Verification

- RED first: new/updated tests fail against the current V1 plugin.
- After the fix: both OpenCode suites pass, plus the remaining toolkit shell suites (version parity, config loader, skill taxonomy, hook opt-in).
- Live OpenCode 2.5.1: a temp project with `plugins: ["./cortex-toolkit"]` (vendored path), `"plugins": ["<abs repo>"]`, and the documented git spec (branch ref pre-merge, `main` after) must list the 15 `cortex-*` IDs from `/api/skill` and an active `cortex-toolkit` plugin in `/api/plugin`. Also verify the npm-fallback local path form actually resolves (test `~` expansion; document an absolute/`file:///` path if V2 does not expand `~`), and note that a package install may complete in the background, so a failed first check is retried after `opencode reload`/restart before reporting. With `hooks.session_context: true`, exercise a model request (cheap model, temp project) and confirm the injected context via `/api/experimental/session/{id}/context/raw`; with it absent, confirm no injection. Record results in the PR.
- Reproduction before the fix: the same harness shows zero cortex skills and no plugin entry.

## Non-goals / excluded slices

- No V1 plugin support.
- No editor guard for OpenCode in this port; V2 exposes `ctx.tool.hook("execute.before", ...)`, so it is a future option, not an upstream blocker.
- The CortexSandbox parent `opencode.json` (old `plugin` key) is consuming-project scope; it is reported, not committed from the toolkit PR.
- No upstream OpenCode changes; the silent-ignore behavior for an unknown `plugin` key is upstream.

## Executed verification (2026-12-12)

- `tests/test-opencode-plugin.sh`, `tests/test-opencode-hooks.sh`, `tests/test-codex-plugin.sh`, `test-hook-optin.sh`, `test-skill-taxonomy.sh`, `test-check-ue-editor-config.sh`: passed. `test-config-loader.sh` still fails its first assertion on pristine `origin/main` (CRLF/newline in the extracted value); unrelated to this change.
- `uv run --with pytest --with pygments python -m pytest tests -q`: 48 passed, 1 skipped (surface drift check skips without the sibling plugin), 167 subtests passed.
- Live OpenCode 2.5.1 on Windows, isolated project, real plugin from the repo:
  - `plugins: ["D:/.../cortex-toolkit"]`: `/api/skill` lists all 15 `cortex-*` IDs; `/api/plugin` reports `cortex-toolkit` active.
  - Legacy `plugin: [...]`: also loads (2.5 normalizes the key) and lists 15 skills. Docs use `plugins`; keeping both forms loads the plugin twice and one copy fails with `Duplicate plugin ID`.
  - Model request through a local mock provider: the body contained `# Cortex Project Context` and the project `context.md` marker with `hooks.session_context: true`; with `session_context: false` the same request contained neither. A compaction request contained the project context and no tool mapping.
- `ctx.session.get({ sessionID })` was exercised live: the hook resolved the session location (`D:\oc-verify-121\...`) and pushed context; a failed lookup skips injection.
