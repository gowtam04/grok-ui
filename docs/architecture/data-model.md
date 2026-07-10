# Data Model

Mode: PM · Persistence: JSON files + UserDefaults · No remote DB

## Textual ERD

```
AppSettings (1) ──────────────────────────────┐
AuthSnapshot (1, ephemeral)                     │
                                                │ defaults for
AgentProfile (*) ◄── selected by ── Session (*) │
                      │                         │
                      │ has many                │
                      ▼                         │
                   Message (*)                  │
                      │                         │
                      │ optional turn artifacts │
                      ▼                         │
         ToolCallRecord (*)  PlanSnapshot (?)   │
         ThoughtBuffer (?)                      │
                                                │
SessionIndex (1) ── lists ── Session metadata ──┘
```

All durable entities are local. No multi-user ownership fields.

---

## Enumerations

### `SessionStatus`

| Value | Meaning |
|-------|---------|
| `draft` | Created in UI; no prompt sent; cwd/agent still editable |
| `active` | grok process running (or ready); accepting prompts |
| `streaming` | Turn in progress |
| `idle` | Turn complete; ready for next prompt |
| `error` | Process crash / auth / unrecoverable RPC |
| `archived` | Closed; process terminated; persisted only |

### `MessageRole`

`user` | `assistant` | `system` (system reserved; not user-facing in v1)

### `ToolCallStatus`

`pending` | `running` | `complete` | `error`

### `PlanItemStatus`

`pending` | `in_progress` | `completed` | `cancelled`

### `AgentSource`

`user` | `project` | `builtIn`

### `AuthStatus`

`checking` | `authenticated` | `notAuthenticated` | `error`

### `TransportKind`

`acp` | `streamingJson`

---

## Entities

### `Session`

Primary conversation unit (app-native).

| Field | Type | Notes |
|-------|------|-------|
| `id` | `UUID` | App-generated primary key |
| `grokSessionId` | `String?` | If ACP returns one; stored for future, not required for resume |
| `title` | `String` | Editable; default from first prompt truncated (~48 chars) or `"New Session"` |
| `cwd` | `String` | Absolute path; immutable after first prompt |
| `agentName` | `String?` | Agent profile name; immutable after first prompt |
| `model` | `String?` | Model id if set |
| `transport` | `TransportKind` | Last successful transport |
| `status` | `SessionStatus` | Runtime may override on load (`archived`/`idle`/`draft`) |
| `messages` | `[Message]` | Ordered transcript |
| `toolCalls` | `[ToolCallRecord]` | Latest turn + optional history; v1 may keep last turn only for panel |
| `thoughtText` | `String` | Latest turn thinking buffer (panel); optional history omit |
| `plan` | `PlanSnapshot?` | Latest plan checklist |
| `createdAt` | `Date` | ISO-8601 in JSON |
| `updatedAt` | `Date` | Bumped on every persist |
| `hasSentFirstPrompt` | `Bool` | Locks cwd/agent |

**Uniqueness:** `id` unique.  
**Validation:** `cwd` non-empty absolute path when leaving draft with intent to chat; title non-empty after trim on rename.

**Lifecycle:**

1. Create → `draft`, empty messages.  
2. First prompt success → `hasSentFirstPrompt = true`, status cycles `streaming` → `idle`.  
3. Error → `error` with recoverable flag in UI state (not necessarily persisted enum detail).  
4. Delete → remove `{id}.json` and index entry.

---

### `Message`

| Field | Type | Notes |
|-------|------|-------|
| `id` | `UUID` | |
| `role` | `MessageRole` | |
| `content` | `String` | Full text; assistant may grow while streaming |
| `createdAt` | `Date` | |
| `isStreaming` | `Bool` | Runtime only; persist as `false` |

---

### `ToolCallRecord`

| Field | Type | Notes |
|-------|------|-------|
| `id` | `String` | From ACP tool call id if present; else generated |
| `name` | `String` | Tool name |
| `status` | `ToolCallStatus` | |
| `argumentsSummary` | `String?` | Truncated JSON/text for UI |
| `resultSummary` | `String?` | Truncated |
| `isSubagent` | `Bool` | Parent/child badge |
| `parentToolCallId` | `String?` | If known |
| `startedAt` | `Date?` | |
| `updatedAt` | `Date?` | |
| `durationMs` | `Int?` | Computed when complete |

---

### `PlanSnapshot` / `PlanItem`

| Field | Type | Notes |
|-------|------|-------|
| `items` | `[PlanItem]` | Replaces whole plan on each `plan` event |
| `PlanItem.id` | `String` | Stable if provided by event; else index-based |
| `PlanItem.content` | `String` | |
| `PlanItem.status` | `PlanItemStatus` | |

---

### `AgentProfile`

Business view of an agent (inventory + editor).

| Field | Type | Notes |
|-------|------|-------|
| `name` | `String` | Identifier for `_meta.agentProfile` / `--agent` |
| `description` | `String?` | |
| `model` | `String?` | |
| `tools` | `String?` | Pass-through frontmatter |
| `disallowedTools` | `String?` | |
| `extraFrontmatter` | `[String: String]` or YAML map | Unknown keys preserved |
| `promptBody` | `String` | Markdown below frontmatter |
| `source` | `AgentSource` | |
| `filePath` | `String?` | Absolute path for user/project files |
| `isEditable` | `Bool` | `source == user` |
| `parseError` | `String?` | Invalid file badge |

**File format (user agents):** `~/.grok/agents/<name>.md`

```markdown
---
name: my-agent
description: ...
model: grok-build
---

System prompt body...
```

**Validation (save):**

1. `name` non-empty, no `/`, no leading `.`  
2. Unique among user agents on create/rename  
3. YAML frontmatter parses  
4. Frontmatter block required; body may be empty  

---

### `AppSettings` (UserDefaults)

| Key | Type | Default |
|-----|------|---------|
| `grokBinaryPath` | `String?` | nil → auto-detect |
| `defaultCwd` | `String` | `~/Projects` if exists else home |
| `defaultModel` | `String?` | nil |
| `defaultAgentName` | `String?` | nil |
| `autoApproveTools` | `Bool` | `true` |
| `useAcpStdio` | `Bool` | `true` |
| `debugLogging` | `Bool` | `false` |
| `setupCompleted` | `Bool` | `false` |
| `lastFolderPickerPath` | `String?` | |

---

### `AuthSnapshot` (runtime, not long-term secrets)

| Field | Type | Notes |
|-------|------|-------|
| `status` | `AuthStatus` | |
| `detailMessage` | `String?` | Error text |
| `checkedAt` | `Date` | |
| `usernameOrHint` | `String?` | Only if safely available from inspect/auth file metadata — never token |

Auth file read (presence only): `~/.grok/auth.json` — parse structure for “looks valid” without logging contents.

---

## On-Disk Session Schema

### `sessions/index.json`

```json
{
  "version": 1,
  "sessions": [
    {
      "id": "UUID",
      "title": "Fix auth flow",
      "cwd": "/Users/me/Projects/app",
      "agentName": "code-review",
      "updatedAt": "2026-07-10T12:00:00Z",
      "createdAt": "2026-07-10T11:00:00Z"
    }
  ]
}
```

Sorted in UI by `updatedAt` descending. Index is rebuildable by scanning `sessions/*.json` if corrupt.

### `sessions/{id}.json`

```json
{
  "version": 1,
  "id": "UUID",
  "grokSessionId": null,
  "title": "Fix auth flow",
  "cwd": "/Users/me/Projects/app",
  "agentName": "code-review",
  "model": "grok-build",
  "transport": "acp",
  "status": "idle",
  "hasSentFirstPrompt": true,
  "createdAt": "...",
  "updatedAt": "...",
  "messages": [
    { "id": "UUID", "role": "user", "content": "...", "createdAt": "..." },
    { "id": "UUID", "role": "assistant", "content": "...", "createdAt": "..." }
  ],
  "toolCalls": [],
  "thoughtText": "",
  "plan": { "items": [] }
}
```

**Write strategy:** Atomic write (temp file + rename). Debounce 300–500ms during streaming; flush immediately on turn complete, session switch, and app terminate.

---

## Stream event → model mapping

| Domain `StreamEvent` | Model mutation |
|----------------------|----------------|
| `agentMessageChunk(text)` | Append to current assistant `Message.content` |
| `agentThoughtChunk(text)` | Append `Session.thoughtText` |
| `toolCall(...)` | Insert/update `ToolCallRecord` |
| `toolCallUpdate(...)` | Update matching record status/result |
| `plan(items)` | Replace `Session.plan` |
| `turnComplete` | `isStreaming=false`, status → `idle`, persist |
| `error(message)` | status → `error` |

Exact ACP/JSON field names are adapted in `GrokBridge` mappers; UI never parses raw grok JSON.

---

## Indexes / query patterns

| Query | Implementation |
|-------|----------------|
| List sessions by recency | Read `index.json`, sort `updatedAt` desc |
| Open session | Read `sessions/{id}.json` |
| List agents | `InspectClient` + merge user dir |
| Settings | UserDefaults keys |

No full-text search in v1.

---

## Migration

- `version` field on JSON documents.  
- v1 only understands `version: 1`.  
- Unknown future versions: show error “Session created by a newer app version” and skip load.
