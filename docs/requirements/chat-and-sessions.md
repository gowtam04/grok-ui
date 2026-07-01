# Chat & Sessions — Functional Requirements

## Purpose

Enable interactive, streaming conversations with Grok agents scoped to a project folder and optional agent profile, with full visibility into agent activity and locally persisted session history.

## Integration Model

The app communicates with Grok exclusively through the local `grok` binary. Two integration tiers are planned:

### Tier 1 — Headless Fallback (bootstrap)

- Spawn: `grok -p "<prompt>" --output-format streaming-json` (plus `--cwd`, `--agent`, `--model` as needed).
- Parse streaming JSON events from stdout.
- Use for initial chat proof-of-concept before ACP is wired.

### Tier 2 — ACP stdio (target)

- Spawn: `grok agent stdio` as a long-lived child process.
- Communicate via JSON-RPC over stdin/stdout (Agent Client Protocol).
- Flow per conversation:
  1. `initialize` — declare client capabilities.
  2. `session/new` — pass `cwd`, optional `_meta.agentProfile`, optional `mcpServers`.
  3. `session/prompt` — send user message.
  4. Receive `session/update` notification events until turn completes.

v1 ships with Tier 2 as primary; Tier 1 remains as fallback if ACP session fails to initialize.

## Session Lifecycle

### States

| State | Description |
|-------|-------------|
| `draft` | Session created in UI but no prompt sent yet. |
| `active` | Child `grok` process running; accepting prompts. |
| `streaming` | Agent is processing a prompt; events flowing. |
| `idle` | Turn complete; ready for next prompt. |
| `error` | Process crashed, auth failed, or unrecoverable RPC error. |
| `archived` | User closed session; persisted to disk, process terminated. |

### Creation

1. User clicks "New Session" in sidebar or completes guided setup.
2. App applies defaults: grok path, default cwd (or picked folder), default model, optional default agent.
3. App spawns `grok agent stdio` (or fallback command).
4. App calls `session/new` with selected cwd and agent profile.
5. Session appears in sidebar with auto-generated title (first prompt truncated, or "New Session").

### During Conversation

- User submits message via chat input (Return to send, Shift+Return for newline).
- App sends `session/prompt` with text content blocks.
- App routes `session/update` events to chat pane and right panel per event mapping.
- User can scroll chat history while streaming continues.
- Sending a new prompt while streaming is queued or blocked (see Business Rules).

### Persistence

- On each completed turn (or debounced during streaming), app saves:
  - Session ID (app-generated UUID + grok session ID if available)
  - Title (editable by user)
  - cwd path
  - Selected agent name
  - Model
  - Message history (user + assistant text)
  - Timestamps (created, updated)
- Storage location: app-managed directory under `~/Library/Application Support/GrokAgentManager/` (exact path is an architecture decision).
- On relaunch, sidebar loads persisted sessions. Resuming re-spawns `grok agent stdio` and either continues via grok `--resume` semantics or replays context (architecture decision).

### Deletion

- User can delete session from sidebar context menu.
- Deletes local persistence. Does not delete grok's native session files unless explicitly integrated.

## Stream Event Handling

| Event (`sessionUpdate`) | Destination | Rendering |
|-------------------------|-------------|-----------|
| `agent_message_chunk` | Chat pane (main) | Append text to current assistant message bubble. |
| `agent_thought_chunk` | Right panel — Thinking | Append to collapsible thinking section; collapsed by default after turn ends. |
| `tool_call` | Right panel — Activity | New log entry: tool name, status `pending`, timestamp. |
| `tool_call_update` | Right panel — Activity | Update matching entry: status (`running`, `complete`, `error`), result summary. |
| `plan` | Right panel — Plan | Render as checklist; check/uncheck states from plan entries. |

### Error Events

- Auth errors: surface in chat with "Sign in" action linking to Settings/login flow.
- grok process exit: show reconnect banner; offer "Restart Session".
- Malformed JSON on stdout: log internally; show generic "Connection error" to user.

## Business Rules

1. **One active grok process per app session** — switching sidebar sessions terminates or backgrounds the previous child process.
2. **cwd is immutable after first prompt** — changing project folder requires a new session.
3. **Agent selection locked after first prompt** — changing agent requires a new session (open question #2).
4. **Auto-approve tools by default** — matches `grok` default behavior; pass `--always-approve` or equivalent unless user disables in Settings.
5. **No concurrent prompts** — disable send button while streaming; show stop/cancel if grok supports it (nice-to-have).
6. **Message ordering preserved** — interleaved chunks for a single turn are assembled in arrival order.
7. **Empty input blocked** — send button disabled for whitespace-only input.

## Edge Cases & Failure States

| Scenario | Expected Behavior |
|----------|-------------------|
| grok binary not found | Block chat; show Settings CTA with path configuration. |
| Not authenticated | Block chat; show login button running `grok login`. |
| Invalid cwd (deleted folder) | Warn on session open; prompt user to pick new folder or archive session. |
| Agent file deleted while selected | Show "Agent not found" badge; fall back to default agent on next session. |
| grok process OOM/crash | Session moves to `error` state; offer restart with last known context. |
| Very long thinking stream | Right panel scrolls; truncate display with "Show more" after threshold (UX detail). |
| No sessions yet | Sidebar empty state: "Start your first session" CTA. |
| No messages in session | Chat empty state with suggested prompts (optional, nice-to-have). |

## Out of Scope (Chat)

- Multi-tab concurrent sessions within one window.
- Voice input/output.
- Image/file attachments in chat input (unless grok CLI supports via prompt JSON in v1).
- Exporting transcripts (grok `export` command integration — v1.1).
- Git worktree creation from UI (`--worktree` flag).