# Data Model

Persistence split:

- **SwiftData** — app session index, message history, activity events (UI-fast reads).
- **Filesystem** — `~/.grok/agents/*.md` (agent profiles, CRUD via `AgentStore`).
- **Grok-owned** — `~/.grok/sessions/<encoded-cwd>/<sessionId>/` (authoritative for `session/load`).

Store location: `~/Library/Application Support/GrokAgentManager/default.store`

---

## Entity Relationship Diagram

```
┌─────────────────┐       1:N        ┌─────────────────┐
│   ChatSession   │─────────────────▶│   ChatMessage   │
│                 │                    │                 │
│ id (UUID)       │       1:N        ┌─────────────────┐
│ grokSessionId   │─────────────────▶│  ToolCallEvent  │
│ title           │                    │                 │
│ cwdPath         │       1:N        ┌─────────────────┐
│ agentName?      │─────────────────▶│   PlanEntry     │
│ modelId         │                    │                 │
│ state           │                    └─────────────────┘
│ createdAt       │
│ updatedAt       │
│ isAgentLocked   │
└─────────────────┘

┌─────────────────┐
│  AgentProfile   │  (in-memory / inspect JSON — NOT SwiftData in v1)
│  name           │
│  description    │
│  model          │
│  source         │
│  filePath?      │
└─────────────────┘

┌─────────────────┐
│   AppSettings   │  (UserDefaults — not SwiftData)
│  grokPath       │
│  defaultCwd     │
│  defaultModel   │
│  autoApprove    │
│  useACP         │
│  hasCompletedSetup │
└─────────────────┘
```

---

## SwiftData Entities

### `ChatSession`

| Field | Type | Constraints | Notes |
|-------|------|-------------|-------|
| `id` | `UUID` | PK, unique | App-generated |
| `grokSessionId` | `String?` | Unique when set | From ACP `session/new` or `session/load` |
| `title` | `String` | Non-empty default "New Session" | Auto-set from first user message (prefix 60 chars) |
| `cwdPath` | `String` | Must exist at creation | Immutable after `isAgentLocked` |
| `agentName` | `String?` | — | Immutable after `isAgentLocked` |
| `modelId` | `String` | Default `grok-build` | Set at session creation |
| `runtimeState` | `SessionRuntimeState` | enum raw value | `draft`, `active`, `streaming`, `idle`, `error`, `archived` |
| `isAgentLocked` | `Bool` | Default `false` | Set `true` after first prompt sent |
| `lastError` | `String?` | — | User-facing error summary |
| `createdAt` | `Date` | — | |
| `updatedAt` | `Date` | Indexed | Sidebar sort key |
| `messages` | `[ChatMessage]` | Cascade delete | Relationship |
| `toolEvents` | `[ToolCallEvent]` | Cascade delete | Per-turn activity |
| `planEntries` | `[PlanEntry]` | Cascade delete | Latest plan snapshot |

**Lifecycle:**
- Created on "New Session" in `draft` state.
- After first `session/new`/`session/load` → `active`.
- During prompt → `streaming`; on turn complete → `idle`.
- Process crash → `error`. User dismisses → `archived` or deleted.

**Queries:**
- `FetchDescriptor<ChatSession>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])` for sidebar.

---

### `ChatMessage`

| Field | Type | Constraints | Notes |
|-------|------|-------------|-------|
| `id` | `UUID` | PK | |
| `session` | `ChatSession` | FK | Inverse of `messages` |
| `role` | `MessageRole` | `user` \| `assistant` \| `system` | |
| `content` | `String` | — | Full assembled text (chunks concatenated) |
| `isStreaming` | `Bool` | Default `false` | `true` while chunks arrive |
| `createdAt` | `Date` | — | |
| `turnIndex` | `Int` | — | Groups messages in same prompt/response turn |

**Rules:**
- One `assistant` message per turn with `isStreaming=true` during response; flip to `false` on turn end.
- User messages appended before `session/prompt` send.

---

### `ToolCallEvent`

| Field | Type | Constraints | Notes |
|-------|------|-------------|-------|
| `id` | `UUID` | PK | |
| `session` | `ChatSession` | FK | |
| `grokToolCallId` | `String?` | — | For matching `tool_call_update` |
| `toolName` | `String` | — | From `update.tool` |
| `title` | `String?` | — | Display title if provided |
| `status` | `ToolCallStatus` | `pending`, `running`, `completed`, `error` | |
| `inputSummary` | `String?` | — | Truncated JSON args |
| `outputSummary` | `String?` | — | Truncated result |
| `isSubagent` | `Bool` | Default `false` | From update metadata if present |
| `startedAt` | `Date` | — | |
| `completedAt` | `Date?` | — | |
| `turnIndex` | `Int` | — | Scoped to current turn |

---

### `PlanEntry`

| Field | Type | Constraints | Notes |
|-------|------|-------------|-------|
| `id` | `UUID` | PK | |
| `session` | `ChatSession` | FK | |
| `content` | `String` | — | Plan item text |
| `status` | `PlanItemStatus` | `pending`, `in_progress`, `completed`, `cancelled` | From grok plan event |
| `sortOrder` | `Int` | — | Preserve plan order |
| `turnIndex` | `Int` | — | Replace plan entries each new `plan` event for turn |

**Rule:** On incoming `plan` event, delete existing `PlanEntry` rows for current `turnIndex`, insert fresh set.

---

## Enums

```swift
enum MessageRole: String, Codable { case user, assistant, system }
enum SessionRuntimeState: String, Codable { case draft, active, streaming, idle, error, archived }
enum ToolCallStatus: String, Codable { case pending, running, completed, error }
enum PlanItemStatus: String, Codable { case pending, in_progress, completed, cancelled }
enum AgentSource: String, Codable { case user, project, builtin, plugin }
```

---

## In-Memory / Codable Models (not SwiftData)

### `AgentProfile` (from inspect + file editor)

| Field | Type | Notes |
|-------|------|-------|
| `name` | `String` | Unique key for `_meta.agentProfile` |
| `description` | `String?` | |
| `model` | `String?` | |
| `source` | `AgentSource` | From inspect `source.type` |
| `filePath` | `URL?` | Set for user/project agents |
| `isEditable` | `Bool` | `true` only for `source == .user` |

### `InspectResponse` (Codable, subset of `grok inspect --json`)

```swift
struct InspectResponse: Decodable {
    let grokVersion: String
    let agents: [InspectAgent]
    // skills, mcpServers omitted in v1 unless needed
}
struct InspectAgent: Decodable {
    let name: String
    let description: String?
    let source: InspectAgentSource
}
struct InspectAgentSource: Decodable {
    let type: String  // "builtin" | "user" | "project" | "plugin"
    let path: String?
}
```

### `StreamEvent` (integration layer → UI)

```swift
enum StreamEvent {
    case messageChunk(String)
    case thoughtChunk(String)
    case toolCall(ToolCallPayload)
    case toolCallUpdate(ToolCallUpdatePayload)
    case plan([PlanPayload])
    case turnComplete(stopReason: String?)
    case error(GrokIntegrationError)
}
```

### `AgentFileDocument` (editor state)

| Field | Type |
|-------|------|
| `name` | `String` |
| `description` | `String?` |
| `model` | `String?` |
| `tools` | `String?` |
| `disallowedTools` | `String?` |
| `rawFrontmatter` | `[String: String]` | Extra keys |
| `promptBody` | `String` |

---

## Agent File Format (filesystem)

Path: `~/.grok/agents/<name>.md`

```markdown
---
name: my-agent
description: Optional
model: grok-build
tools: Read,Grep
disallowedTools: Shell
---

System prompt body here.
```

**Validation (AgentValidator):**
- `name` matches `^[a-zA-Z0-9][a-zA-Z0-9_-]*$`
- Valid YAML frontmatter delimited by `---`
- File path does not already exist on create

---

## Auth State (in-memory, not persisted by app)

```swift
enum AuthState: Equatable {
    case unknown
    case checking
    case authenticated(grokVersion: String)
    case notAuthenticated
    case error(String)
}
```

Derived from `GrokAuthService.check()` — reads `~/.grok/auth.json` existence + runs `grok models` or `grok inspect --json` with configured path.

---

## Migration & Seed

- **v1:** No migration framework; single SwiftData schema version.
- **Seed:** No sample agent shipped; guided setup may offer blank template.
- **Future:** If schema changes, use SwiftData `VersionedSchema` + lightweight migration.