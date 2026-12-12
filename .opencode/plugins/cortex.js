// Cortex Toolkit plugin for OpenCode 2.x.
// Registers the toolkit skills and, when opted in, injects session context.
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { Plugin } from '@opencode/plugin';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const TOOLKIT_ROOT = path.resolve(__dirname, '../..');
const SKILLS_DIR = path.join(TOOLKIT_ROOT, 'skills');
const CONTEXT_MARKER = '# Cortex Project Context';

// Per-project-dir cache: { [projectDir]: { mtimeMs, context, bootstrap } }
const contextCache = new Map();

function readContextFile(projectDir) {
  const contextFile = path.join(projectDir, '.cortex', 'context.md');
  let mtimeMs = 0;
  if (fs.existsSync(contextFile)) {
    try {
      mtimeMs = fs.statSync(contextFile).mtimeMs;
    } catch {
      mtimeMs = 0;
    }
  }
  return { contextFile, mtimeMs };
}

function assembleContext(projectDir) {
  const { contextFile } = readContextFile(projectDir);
  const parts = ['# Cortex Project Context', ''];
  if (fs.existsSync(contextFile)) {
    try {
      parts.push(fs.readFileSync(contextFile, 'utf8'));
      parts.push('');
    } catch {
      // Unreadable context degrades to the static sections below.
    }
  }
  const domainDir = path.join(projectDir, '.cortex', 'domains');
  if (fs.existsSync(domainDir)) {
    let domains = [];
    try {
      domains = fs.readdirSync(domainDir)
        .filter((f) => f.endsWith('.md'))
        .map((f) => f.slice(0, -3))
        .sort();
    } catch {
      domains = [];
    }
    if (domains.length) {
      parts.push('## Available Domain Contexts', '', 'Read these files when working in a specific domain:');
      for (const d of domains) parts.push(`- \`.cortex/domains/${d}.md\``);
      parts.push('');
    }
  }
  const configFile = path.join(projectDir, '.cortex', 'config.yaml');
  if (fs.existsSync(configFile)) {
    parts.push(
      '## Project Configuration',
      '',
      'See `.cortex/config.yaml` for shared engine defaults, active domains, and doc references.',
      'Optional per-machine overrides live in ignored `.cortex/config.local.yaml`.'
    );
  }
  return parts.join('\n');
}

const TRUTHY = new Set(['true', 'True', 'TRUE', 'yes', 'Yes', 'YES', 'on', 'On', 'ON', '1']);

// Opt-in gate mirroring hooks/hook-config.sh: session context is disabled
// unless hooks.session_context is truthy in .cortex/config.yaml, with a
// per-machine override in .cortex/config.local.yaml. A key line present in
// config.local.yaml — even with an empty or comment-only value — shadows
// config.yaml and evaluates to disabled.
function hookEnabled(projectDir, key) {
  const assignment = new RegExp(`^[ \\t]*${key}[ \\t]*:[ \\t]*([^#\\s]+)`, 'm');
  const emptyAssignment = new RegExp(`^[ \\t]*${key}[ \\t]*:[ \\t]*(#.*)?$`, 'm');
  for (const file of ['config.local.yaml', 'config.yaml']) {
    const configPath = path.join(projectDir, '.cortex', file);
    if (!fs.existsSync(configPath)) continue;
    let text;
    try {
      text = fs.readFileSync(configPath, 'utf8');
    } catch {
      // Unreadable config (permissions, lock, or a directory in place of the
      // file) degrades to disabled, mirroring hooks/hook-config.sh, which treats
      // a non-file config as absent and falls through to the next candidate.
      continue;
    }
    const match = text.match(assignment);
    if (match) return TRUTHY.has(match[1]);
    if (emptyAssignment.test(text)) return false;
  }
  return false;
}

function toolMapping() {
  return [
    '## OpenCode Tool Mapping',
    '- Load a skill -> use the native `skill` tool',
    '- Ask the user -> use the `question` tool',
    '- Read / edit / write a file -> `read` / `edit` / `write`',
    '- Run a shell command -> `shell`',
    '- Search file contents / find by name -> `grep` / `glob`',
    '- Fetch a URL -> `webfetch`',
    '',
    'Cortex MCP tools (prefixed `cortex_mcp_`) require the Unreal Editor running with CortexCore.',
    'If a `cortex_mcp_*` call fails with a connection error, load the `cortex-setup` skill to',
    'diagnose and the `cortex-editor` skill to start it.'
  ].join('\n');
}

function projectContext(projectDir) {
  const { mtimeMs } = readContextFile(projectDir);
  const cached = contextCache.get(projectDir);
  if (cached && cached.mtimeMs === mtimeMs) return cached;
  const context = assembleContext(projectDir);
  const entry = { mtimeMs, context, bootstrap: context + '\n\n' + toolMapping() + '\n' };
  contextCache.set(projectDir, entry);
  return entry;
}

function readSkill(skillFile) {
  const raw = fs.readFileSync(skillFile, 'utf8');
  const match = raw.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/);
  const frontmatter = match ? match[1] : '';
  const body = match ? match[2] : raw;
  const field = (name) => {
    const found = frontmatter.match(new RegExp(`^${name}[ \\t]*:[ \\t]*(.*)$`, 'm'));
    if (!found) return undefined;
    return found[1].trim().replace(/^["']|["']$/g, '');
  };
  const id = path.basename(path.dirname(skillFile));
  return {
    id,
    name: field('name') || id,
    description: field('description') || '',
    path: path.resolve(skillFile),
    content: body
  };
}

function loadSkills() {
  const skills = [];
  let entries = [];
  try {
    entries = fs.readdirSync(SKILLS_DIR).sort();
  } catch {
    return skills;
  }
  for (const entry of entries) {
    const skillFile = path.join(SKILLS_DIR, entry, 'SKILL.md');
    if (!fs.existsSync(skillFile)) continue;
    try {
      skills.push(readSkill(skillFile));
    } catch {
      // An unreadable skill must not break plugin load; the rest still register.
    }
  }
  return skills;
}

const TOOLKIT_SKILLS = loadSkills();

function hasContextMarker(system) {
  return system.some(
    (part) => part && part.type === 'text' && String(part.text).includes(CONTEXT_MARKER)
  );
}

async function sessionProjectDir(ctx, sessionID) {
  try {
    const session = await ctx.session.get({ sessionID });
    const directory = session && session.location && session.location.directory;
    if (typeof directory === 'string' && directory) return directory;
  } catch {
    // A failed lookup (deleted or not-yet-visible session) skips injection.
  }
  return undefined;
}

export default Plugin.define({
  id: 'cortex-toolkit',
  async setup(ctx) {
    await ctx.skill.transform((editor) => {
      for (const skill of TOOLKIT_SKILLS) {
        if (!editor.get(skill.id)) editor.add(skill);
      }
    });

    await ctx.session.hook('context', async (event) => {
      if (!Array.isArray(event.system) || hasContextMarker(event.system)) return;
      const projectDir = await sessionProjectDir(ctx, event.sessionID);
      if (!projectDir || !hookEnabled(projectDir, 'session_context')) return;
      event.system.push({ type: 'text', text: projectContext(projectDir).bootstrap });
    });

    await ctx.session.hook('compaction', async (event) => {
      if (!Array.isArray(event.system) || hasContextMarker(event.system)) return;
      const projectDir = await sessionProjectDir(ctx, event.sessionID);
      if (!projectDir || !hookEnabled(projectDir, 'session_context')) return;
      event.system.push({ type: 'text', text: projectContext(projectDir).context });
    });
  }
});
