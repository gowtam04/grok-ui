# API Design

Mode: PM · No HTTP server · All “APIs” are local process and package boundaries

This document defines the contracts builders must implement: (1) grok CLI invocation surface, (2) ACP JSON-RPC subset, (3) streaming-json fallback events, (4) internal package protocols.

---

## 1. grok CLI surface (subprocess)

Executable path: always absolute URL from `GrokBinaryResolver`.

| Purpose | Command | Notes |
|---------|---------|-------|
| Version | `grok --version` | Must exit 0 to accept path |
| Auth check | Prefer `grok inspect --json` (parse auth section) or exit code of lightweight command; fallback: presence/shape of `~/.grok/auth.json` | Never log file contents |
| Login | `grok login` | May open browser; wait for exit |
| Logout | `grok logout` | |
| Inspect | `grok inspect --json` | Optional cwd via process `currentDirectoryURL` |
| Models | From inspect JSON or `grok models` if needed | |
| ACP | `grok agent stdio` | Long-lived; see §2 |
| Fallback chat | `grok -p "<prompt>" --output-format streaming-json` | Plus flags below |

### Common flags (when supported by installed grok)

| Flag | When |
|------|------|
| `--cwd <path>` | Always for session-scoped commands if not set via process cwd |
| `--agent <name>` | Fallback transport when agent selected |
| `--model <id>` | When model set |
| `--always-approve` | When `autoApproveTools == true` |

Exact flag availability may vary by grok version — feature-detect via `--help` only if necessary; otherwise pass flags and surface stderr on failure.

**Environment:** Inherit app environment; do not inject API keys. For login-shell PATH resolution only, run `/bin/zsh -l -c 'which grok'`.

**Errors:**

| Condition | App behavior |
|-----------|--------------|
| Binary missing | Block chat; Settings CTA |
| Non-zero exit on version | Invalid path |
| Auth failure in stream | Banner + Sign in |
| Crash mid-session | Session `error`; Restart action |

---

## 2. ACP JSON-RPC (primary transport)

**Transport:** newline-delimited JSON over stdin (requests) / stdout (responses + notifications). stderr may carry logs — parse only if documented; otherwise log when debug on.

**Framing:** One JSON object per line (NDJSON). Match grok’s ACP implementation; if Content-Length framing is required by a future grok version, isolate framing in `JSONRPCConnection.swift`.

### 2.1 Client → Server requests

#### `initialize`

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "initialize",
  "params": {
    "protocolVersion": "<as required by grok>",
    "clientInfo": { "name": "GrokAgentManager", "version": "<app version>" },
    "capabilities": {}
  }
}
```

Await result before `session/new`. On failure → fallback transport.

#### `session/new`

```json
{
  "jsonrpc": "2.0",
  "id": 2,
  "method": "session/new",
  "params": {
    "cwd": "/absolute/path",
    "_meta": {
      "agentProfile": "optional-agent-name"
    }
  }
}
```

- Omit `_meta.agentProfile` when no agent selected.  
- Persist any `sessionId` from result as `Session.grokSessionId`.

#### `session/prompt`

```json
{
  "jsonrpc": "2.0",
  "id": 3,
  "method": "session/prompt",
  "params": {
    "sessionId": "<if required by protocol>",
    "prompt": [
      { "type": "text", "text": "user message" }
    ]
  }
}
```

Shape of `prompt` content blocks must follow grok ACP (text-only in v1). Adjust field names to match live `grok` during Phase 4 spike if docs diverge — **spike task is mandatory** before locking wire format in code comments.

### 2.2 Server → Client notifications

#### `session/update`

Normalize all variants into `StreamEvent`:

| `sessionUpdate` (or equivalent) | → `StreamEvent` |
|---------------------------------|-----------------|
| `agent_message_chunk` | `.agentMessageChunk` |
| `agent_thought_chunk` | `.agentThoughtChunk` |
| `tool_call` | `.toolCall` |
| `tool_call_update` | `.toolCallUpdate` |
| `plan` | `.plan` |

Unknown update types: ignore (debug log).

### 2.3 Permission / approval (auto-approve off)

If grok emits a permission request notification/request:

- Emit `.permissionRequest`  
- UI shows Approve / Deny  
- Respond with the ACP method grok expects (document in code after spike)

When auto-approve on, pass CLI flag so UI is not involved.

### 2.4 JSON-RPC errors

```json
{ "jsonrpc": "2.0", "id": 3, "error": { "code": -32000, "message": "..." } }
```

Map to `.failed(message)` and set session status `error` when unrecoverable.

---

## 3. Streaming-json fallback

**Command pattern:**

```bash
grok -p "<prompt>" --output-format streaming-json --cwd <cwd> [--agent <name>] [--model <id>] [--always-approve]
```

**stdout:** NDJSON objects. Mapper converts known event types to `StreamEvent`.  
**Multi-turn:** Each user message is a new process invocation in fallback mode (no long-lived session). UI history still accumulates in app storage. Prefer ACP for multi-turn fidelity.

If fallback cannot support multi-turn well, still allow sequential `-p` calls; agent context may reset each turn — acceptable for emergency fallback only. Surface warning: “Using limited fallback mode”.

---

## 4. Internal package APIs

### 4.1 SessionRuntime

See `component-design.md` §2.5. Additional behavioral contract:

| Method | Preconditions | Postconditions |
|--------|---------------|----------------|
| `start` | Valid grok path, cwd exists | Process running; `.transport` event emitted |
| `send` | Started; not streaming | Emits `.turnStarted`, chunks, `.turnComplete` or `.failed` |
| `stop` | Any | Process terminated; streams finished |
| `restart` | — | `stop` + `start` |

**Concurrency:** `send` while busy → throw `BridgeError.busy` (UI should disable send).

### 4.2 SessionStore

| Method | Errors |
|--------|--------|
| `load` | `notFound`, `corrupt(version)` |
| `save` | `io` |
| `delete` | ignore missing file; still fix index |

**Idempotency:** `save` full document replace. `list` reads index; if index missing, rebuild from directory.

### 4.3 AgentRepository

| Method | Errors |
|--------|--------|
| `saveUserAgent` | `validation`, `duplicateName`, `io` |
| `deleteUserAgent` | confirm at UI layer first |
| `duplicateUserAgent` | auto-suffix `-copy`, `-copy-2`, … |

### 4.4 AuthService

| Method | Behavior |
|--------|----------|
| `check` | Never throws; returns snapshot |
| `login`/`logout` | Throws on non-zero exit with stderr snippet |

---

## 5. Error envelope (UI-facing)

```swift
public struct UserFacingError: Identifiable, Equatable {
    public let id: UUID
    public let title: String
    public let message: String
    public let action: RecoveryAction?
}

public enum RecoveryAction: Equatable {
    case openSettings
    case signIn
    case restartSession
    case retry
    case chooseFolder
}
```

No stack traces in UI. Log technical detail via `os.Logger`.

---

## 6. Auth & security rules

1. No API key fields in any request model.  
2. Do not write to `~/.grok/auth.json`.  
3. Debug logs must redact cookies/tokens if present in stderr.  
4. Folder pickers use security-scoped bookmarks only if sandbox is ever introduced (out of scope); v1 non-sandboxed full paths are fine.

---

## 7. Versioning & compatibility

| Artifact | Versioning |
|----------|------------|
| Session JSON | `version: 1` field |
| ACP | Client sends protocolVersion from grok docs / spike |
| App ↔ grok | Display grok version in Settings; min version TBD — document “current stable 0.2.x” as target |

During Phase 4 (ACP), implementer must run against installed `grok` and adjust JSON keys to match reality, keeping domain `StreamEvent` stable.
