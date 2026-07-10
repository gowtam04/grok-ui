# Phase 4 ACP Spike Notes (grok 0.2.93)

## Process launch

```bash
grok --cwd <abs> [--always-approve] [--model <id>] [--agent <name>] agent stdio
```

- `agent stdio` itself only accepts `--debug`, `--debug-file`, `--leader-socket`.
- Put `--cwd`, `--always-approve`, model/agent flags on the **parent** `grok` command.

## JSON-RPC framing

NDJSON (one JSON object per line) on stdin/stdout. stderr is logs.

## Methods verified live

### `initialize` (request id)

```json
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{
  "protocolVersion":"2024-11-05",
  "clientInfo":{"name":"GrokAgentManager","version":"0.1.0"},
  "capabilities":{}
}}
```

Result includes `protocolVersion: 1`, auth methods, model state, etc.

### `session/new`

**Requires** `mcpServers` (array; use `[]`).

```json
{"jsonrpc":"2.0","id":2,"method":"session/new","params":{
  "cwd":"/tmp",
  "mcpServers":[]
}}
```

Optional later: `_meta.agentProfile` if supported.

Result: `{ "sessionId": "<uuid>", "models": {...}, "_meta": {...} }`

### `session/prompt`

**Requires** `sessionId`.

```json
{"jsonrpc":"2.0","id":3,"method":"session/prompt","params":{
  "sessionId":"<uuid>",
  "prompt":[{"type":"text","text":"user message"}]
}}
```

Result on turn end: `{ "stopReason":"end_turn", "_meta": {...} }` — treat as turn complete.

### `session/update` notifications

```json
{"jsonrpc":"2.0","method":"session/update","params":{
  "sessionId":"...",
  "update":{
    "sessionUpdate":"agent_message_chunk",
    "content":{"type":"text","text":"chunk"}
  }
}}
```

| sessionUpdate | StreamEvent |
|---------------|-------------|
| agent_message_chunk | agentMessageChunk(content.text) |
| agent_thought_chunk | agentThoughtChunk(content.text) |
| tool_call | toolCall(...) |
| tool_call_update | toolCallUpdate(...) |
| plan | plan(...) |
| user_message_chunk | ignore |
| available_commands_update | ignore |
| unknown | ignore |

Also vendor notifications (`_x.ai/*`) — ignore for v1 domain events; may use `turn_completed` as secondary complete signal.

## Auth

Default auth method `cached_token` works when `~/.grok/auth.json` present. No explicit authenticate call needed for cached token in this spike.
