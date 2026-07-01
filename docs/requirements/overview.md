# Grok Agent Manager — Business Requirements

## Overview

Grok Agent Manager is a native macOS desktop application that wraps the existing Grok Build CLI (`grok`) and provides a developer-focused dashboard for chatting with AI agents and managing agent profiles. It is **not** a web app and **not** a direct xAI API client — all agent communication flows through the locally installed `grok` binary.

The app targets solo developers who use Grok Build daily for coding tasks and want to **replace the terminal TUI** as their primary Grok interface. It solves three intertwined pain points with the status quo:

1. **Poor visibility** — tool calls, thinking streams, and plans are hard to monitor while they stream in the terminal.
2. **Clunky agent management** — creating and editing agent profile markdown files outside a dedicated UI is friction.
3. **Awkward context switching** — juggling project folders, sessions, and agent selection in the terminal is cumbersome.

## Users and Personas

### Primary Persona: Solo Developer / Indie Builder

- Uses Grok Build daily for coding, debugging, and project work.
- Comfortable with developer tools (Xcode, terminal, git) but prefers a polished GUI for long interactive sessions.
- Works across multiple local project folders; expects per-project context (cwd) to matter.
- Wants agent profiles tailored to recurring workflows (code review, architecture, frontend, etc.).
- Does not want to manage API keys — relies on existing Grok/X subscription auth via `grok login`.

## User Stories

### Authentication & Setup

| ID | Story | Acceptance Criteria |
|----|-------|---------------------|
| AUTH-1 | As a user, I want to sign in with my existing Grok subscription so I can chat without entering an API key. | On launch, app checks `~/.grok/auth.json`. If missing or invalid, user can trigger `grok login` from the UI. Successful login updates status in Settings. |
| AUTH-2 | As a first-time user, I want guided setup so I can start chatting quickly. | First launch walks through: (1) locating/confirming `grok` binary path, (2) authentication if needed, (3) default project folder, (4) optional first agent selection or creation. User lands in chat when complete. |
| AUTH-3 | As a user, I want the app to find `grok` even when launched from Finder (no shell PATH). | Settings allow manual `grok` path override. App auto-detects common install locations (`~/.grok/bin/grok`, `/usr/local/bin/grok`, etc.) on first run. Clear error if binary not found. |

### Chat & Sessions

| ID | Story | Acceptance Criteria |
|----|-------|---------------------|
| CHAT-1 | As a user, I want to send prompts and see streaming responses so conversations feel live. | User types in chat input and submits. Assistant text streams incrementally in the chat pane. User can send follow-up messages in the same session. |
| CHAT-2 | As a user, I want to pick a project folder so the agent works in the right codebase context. | Chat screen includes a project folder picker. Selected cwd is passed to `grok` on session creation. Folder persists per session. |
| CHAT-3 | As a user, I want to select an agent profile for a session so behavior matches my task. | Agent dropdown lists discovered agents. Selected agent is passed as `_meta.agentProfile` (ACP) or `--agent` (fallback). Changing agent applies to new messages per business rules in agent-management doc. |
| CHAT-4 | As a user, I want to see tool calls, thinking, and plans in real time so I understand what the agent is doing. | Right panel shows: tool call activity log (pending/running/complete), collapsible thinking stream, plan checklist. Events map per stream-event table in ui-ux doc. |
| CHAT-5 | As a user, I want my chat sessions to persist locally so I can resume work later. | Sessions are saved to local storage with metadata (title, cwd, agent, timestamps). Sidebar Sessions list shows saved sessions. User can open, resume, and delete sessions. |
| CHAT-6 | As a user, I want tool execution to proceed without constant approval prompts (matching grok defaults). | Auto-approve is the default behavior. Settings toggle allows requiring approval per tool call. When approval required, UI shows approve/deny controls before tool executes. |

### Agent Management

| ID | Story | Acceptance Criteria |
|----|-------|---------------------|
| AGENT-1 | As a user, I want to see all my agent profiles in one place. | Agents screen lists agents discovered via `grok inspect --json` and user agents in `~/.grok/agents/*.md`. Each agent shown as a card with name and key metadata from frontmatter. |
| AGENT-2 | As a user, I want to create a new agent profile in-app. | User can create agent with name, frontmatter fields, and system prompt body. Saved as `~/.grok/agents/<name>.md`. Appears in list and chat dropdown after save. |
| AGENT-3 | As a user, I want to edit an existing agent's frontmatter and prompt. | Editor shows YAML frontmatter fields and markdown prompt body. Save writes to disk. Invalid frontmatter shows validation error before save. |
| AGENT-4 | As a user, I want to delete and duplicate agents. | Delete removes file after confirmation. Duplicate creates copy with new name. Built-in agents are read-only (no edit/delete). |

### Settings

| ID | Story | Acceptance Criteria |
|----|-------|---------------------|
| SET-1 | As a user, I want to configure grok path, default cwd, and model. | Settings screen exposes: grok binary path, default project folder, default model (from `grok models` or inspect). Values persist in app preferences. |
| SET-2 | As a user, I want to see my login status and sign out. | Settings shows authenticated user state from auth check. User can run `grok login` or `grok logout` from UI. |

## Success Criteria (v1 Launch Bar)

v1 is complete when a user can:

1. Sign in with grok.com (via `grok login`) with no API key.
2. Chat with streaming responses and see tools/thinking/plans in the right panel.
3. Create an agent profile in-app and run a chat session using that agent.
4. Resume a previously saved session after relaunching the app.

All interaction is local — no direct xAI API calls from the app.

## Assumptions

- User has macOS with Grok CLI installed (or will install during guided setup).
- Grok subscription auth via OAuth is sufficient; API key auth is out of scope.
- Session persistence is app-managed (local storage), complementing grok's own session storage under `~/.grok/`.
- Distribution method (DMG, Homebrew, local build) is deferred — v1 must run locally from build.
- Single-window, single-user experience; no multi-user cloud or collaboration.

## Open Questions

| # | Question | Default Assumption |
|---|----------|------------------|
| 1 | Should the app also surface project-level agents from `.grok/agents/` in the repo, or only user-level `~/.grok/agents/`? | Show both; project agents read-only in v1, user agents fully editable. |
| 2 | Can user switch agent mid-session, or only at session start? | Agent locked after first message; user must start new session to change agent. |
| 3 | Should session list integrate with `grok sessions list` or be fully app-native? | App-native persistence in v1; optional grok sessions integration in v1.1. |
| 4 | Minimum supported macOS version? | macOS 14 Sonoma (aligns with modern SwiftUI). |
| 5 | Should subagent activity from parent sessions appear in the tool panel? | Yes — render subagent tool calls in activity log with parent/child indication. |