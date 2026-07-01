# Agent Management — Functional Requirements

## Purpose

Let users discover, create, edit, delete, and duplicate custom agent profiles stored as markdown files with YAML frontmatter, and launch chat sessions bound to a selected agent.

## Agent Profile Model (Business View)

An **agent profile** is a named configuration that controls:

- System prompt (markdown body below frontmatter)
- Optional metadata in YAML frontmatter (model, tools, description, etc.)

### Discovery Sources (priority order for display)

Per Grok CLI behavior, agents are discovered from:

1. **User agents** — `~/.grok/agents/*.md` (editable in app)
2. **Project agents** — `<project>/.grok/agents/*.md` (read-only in v1; visible when project cwd is set)
3. **Built-in agents** — shipped with grok (read-only; discovered via `grok inspect --json`)

The app uses `grok inspect --json` as the authoritative inventory API for listing agents, skills, and related config visible to grok for the current cwd.

## Agents Screen

### Layout

- Accessible from sidebar: **Agents**
- Card grid or list showing each discovered agent:
  - Name (from frontmatter `name` or filename)
  - Description (from frontmatter `description`, if present)
  - Source badge: `User` | `Project` | `Built-in`
  - Model hint (from frontmatter `model`, if present)
- Actions per card:
  - **Edit** (user agents only)
  - **Duplicate** (user agents; creates new user agent)
  - **Delete** (user agents only, with confirmation)
  - **Chat with this agent** — creates or switches to a new session with agent pre-selected

### Empty State

- No user agents: "Create your first agent" CTA with template starter.
- Built-in/project agents still shown if discoverable.

## Agent Editor

### Fields

**Frontmatter (structured form + raw YAML toggle):**

| Field | Required | Notes |
|-------|----------|-------|
| `name` | Yes | Unique among user agents; used as `agentProfile` identifier. |
| `description` | No | Shown on agent card. |
| `model` | No | Overrides default model for sessions using this agent. |
| `tools` | No | Comma-separated allowed tools (mirrors grok frontmatter). |
| `disallowedTools` | No | Tools to exclude. |

Additional frontmatter keys supported via raw YAML editor (pass-through to file).

**Prompt body:**

- Markdown text area for system prompt content below the `---` frontmatter delimiter.
- Syntax highlighting optional (nice-to-have).

### Validation Rules

1. `name` must be non-empty and filesystem-safe (no `/`, no leading `.`).
2. `name` must be unique in `~/.grok/agents/` (on create/duplicate/rename).
3. Frontmatter must be valid YAML before save.
4. File must contain both frontmatter block and body (body may be empty but frontmatter required).
5. Built-in and project agents cannot be saved from editor (read-only view).

### File Format

Saved as `~/.grok/agents/<name>.md`:

```markdown
---
name: my-agent
description: Helps with SwiftUI reviews
model: grok-build
---

You are a senior macOS engineer specializing in SwiftUI...
```

(App does not need to document exact frontmatter schema — defer to grok's agent profile spec; app validates YAML validity and required `name`.)

## CRUD Operations

| Action | Behavior |
|--------|----------|
| **Create** | Opens blank editor with template. Save writes new file. Refresh inventory. |
| **Edit** | Load file content into editor. Save overwrites file. Refresh inventory. |
| **Delete** | Confirm dialog. Remove file from `~/.grok/agents/`. Remove from dropdown. Sessions referencing deleted agent show warning badge. |
| **Duplicate** | Copy frontmatter + body to new editor with `name` suffixed `-copy` (user renames). Save as new file. |

## Session Integration

When user selects an agent in chat dropdown or launches from Agents screen:

- ACP `session/new` params include `_meta.agentProfile: "<name>"` (or equivalent per grok ACP spec).
- Fallback headless mode uses `--agent <name>` flag.
- Agent name must match a discovered agent at session creation time; otherwise block with error.

## Refresh & Sync

- Agent list refreshes on: app launch, Agents screen appear, after any CRUD save/delete, cwd change (to pick up project agents).
- Implementation calls `grok inspect --json` and parses agents section.
- File watcher on `~/.grok/agents/` optional nice-to-have for external edits.

## Edge Cases

| Scenario | Behavior |
|----------|----------|
| User edits agent file externally | Refresh on Agents screen focus picks up changes. |
| Invalid file in agents directory | Show card with parse error badge; offer fix in editor or ignore. |
| Name collision on duplicate | Append numeric suffix (`-copy-2`). |
| `grok inspect` fails | Show cached agent list with stale warning; retry button. |
| Project agent with same name as user agent | User agent wins per grok priority; show both with source badges. |

## Out of Scope (Agents)

- Visual skill editor (skills remain managed via grok/skills ecosystem).
- Subagent role/persona editor (config.toml / `.grok/roles/`).
- Agent marketplace or sharing/export.
- Running `grok inspect` diagnostics UI beyond agent list (v1.1).