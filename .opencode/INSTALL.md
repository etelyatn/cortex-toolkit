# Cortex Toolkit — OpenCode Installation

Requires **OpenCode 2.x** (`opencode --version`). OpenCode 1.x plugins use a different API and are not supported.

## Prerequisites
- OpenCode 2.x (https://opencode.ai) installed
- UnrealCortex plugin installed in your Unreal project
- Python 3.10+ with uv (for the MCP server)

## Quick Start

1. **Install** — open your project in OpenCode and paste:

   ```
   Fetch and follow instructions from https://raw.githubusercontent.com/etelyatn/cortex-toolkit/main/.opencode/INSTALL.md
   ```

   The agent adds the toolkit to the `plugins` array in `opencode.json`:
   `"plugins": ["cortex-toolkit@git+https://github.com/etelyatn/cortex-toolkit.git"]`.
   Global install works the same — same entry in `~/.config/opencode/opencode.json`, or install it with
   `opencode plugin add cortex-toolkit@git+https://github.com/etelyatn/cortex-toolkit.git`.
2. **Reload OpenCode** — configuration reloads live, so `/reload` (or a restart) is enough. OpenCode installs
   the plugin from git and registers the `cortex-*` skills. A package install can finish in the background;
   if the verification below is still empty, reload once more.
3. **Verify** — `opencode api get /api/skill` must list a `cortex-setup` entry, and `opencode plugin list`
   must show `cortex-toolkit` as active. Do not continue on "config written" alone; an ignored or
   unresolvable plugin entry produces no error in older docs.
4. **Configure** — run `cortex-setup` and choose OpenCode; it creates `.cortex/` and wires the `cortex_mcp`
   MCP server.
5. **Connect** — run `cortex-editor` to start the Unreal Editor, then `cortex-setup` to verify the connection.
6. **Onboard** — `cortex-setup` handles guided onboarding and schema refresh.
7. **Use** — the `cortex-*` domain skills work while the editor is running.

If the plugin fails to load, see [Windows install issues](#windows-install-issues) and
[Troubleshooting](#troubleshooting).

## Installation

Add the toolkit to the `plugins` array in your project's `opencode.json` (or the global
`~/.config/opencode/opencode.json`):

```json
{
  "plugins": ["cortex-toolkit@git+https://github.com/etelyatn/cortex-toolkit.git"]
}
```

The entry is a package or a directory. Relative paths resolve from the config file that contains the
entry, so a local clone next to the config uses:

```json
{
  "plugins": ["./cortex-toolkit"]
}
```

OpenCode loads the plugin's `exports` entry (`.opencode/plugins/cortex.js`), which registers the toolkit's
`skills/*/SKILL.md` files through OpenCode's skill registry. Skills register unconditionally; session
context is injected only when `hooks.session_context: true` is set in `.cortex/config.yaml`.

The `plugins` key (plural) is the OpenCode 2.x name. OpenCode 2.5 normalizes the old `plugin` key in
many cases, but do not rely on that, and do not keep both forms (or the same plugin in two config files):
the plugin then loads twice and one copy fails with a duplicate plugin ID. Always run the verification
step instead of assuming a written entry loaded.

## Project Setup

Run `cortex-setup` in your project and select OpenCode when asked which assistants to configure.
This creates `.cortex/` and writes the `plugins` entry and the `cortex_mcp` MCP server into
`opencode.json`. If the toolkit is a vendored submodule, `cortex-setup` writes:

```json
{
  "plugins": ["./cortex-toolkit"],
  "mcp": {
    "cortex_mcp": {
      "type": "local",
      "command": ["uv", "run", "--directory", "D:/Path/To/Your/Project/Plugins/UnrealCortex/MCP", "cortex-mcp"],
      "environment": { "CORTEX_PROJECT_DIR": "D:/Path/To/Your/Project" }
    }
  }
}
```

Replace `D:/Path/To/Your/Project` with your project's absolute root (forward slashes). On macOS/Linux, paths start with `/` (e.g. `/home/user/MyProject`). Use the same
absolute path form as `.mcp.json` — the MCP server consumes `CORTEX_PROJECT_DIR` as-is.

`cortex-setup` picks the `plugins` entry automatically: `./cortex-toolkit` when the toolkit is a submodule
in your project, otherwise `cortex-toolkit@git+https://github.com/etelyatn/cortex-toolkit.git`. Existing
entries are never duplicated.

> **Note:** `cortex-setup` writes to the project-level `opencode.json` only. If you installed the plugin
> in the global config, add the `cortex_mcp` MCP entry manually (see the example above).

### Vendored submodule alternative

If your project already ships the toolkit as a submodule (like CortexSandbox), skip the git spec and use
`"plugins": ["./cortex-toolkit"]` — the toolkit lives in the repo.

## Windows install issues

OpenCode resolves the git-backed spec through Bun, which needs `git.exe` on `PATH`. If the install fails,
install the package into the OpenCode config directory first:

```powershell
npm install cortex-toolkit@git+https://github.com/etelyatn/cortex-toolkit.git --prefix "$HOME\.config\opencode"
```

Then point `plugins` at the installed directory with an absolute path — OpenCode does not expand `~` in
plugin paths:

```json
{
  "plugins": ["C:/Users/<you>/.config/opencode/node_modules/cortex-toolkit"]
}
```

The directory must contain this repository's `package.json` with its `exports` entry; a single file path is
not accepted.

## Verify Installation

1. `opencode api get /api/skill` — the output includes `cortex-setup` and the domain skills.
   If the CLI is connected to another server, pass `--server <url>`.
2. `opencode plugin list` — `cortex-toolkit` is listed as active. A failed entry carries its error.
3. Ask "What Cortex skills are available?" — the agent can list the `cortex-*` skills.
4. With the Unreal Editor running, `cortex-setup` should report connection health.

## Troubleshooting
- Plugin not loading: run `opencode plugin list` and read the failure; check that the entry is under
  `plugins` (not `plugin`), points at a directory or package spec, and reload OpenCode. Server logs
  (`opencode --print-logs`) show `loading plugin` for the toolkit entry.
- Skills not found: re-run `opencode api get /api/skill`; if it is empty, reload or restart (the package may
  still be installing) and confirm the plugin is active before reporting.
- MCP not connecting: confirm `cortex_mcp` is in `opencode.json` and the Unreal Editor is running.
