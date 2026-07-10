# Phase 3 Implementation Review — Streaming-json chat (fallback + UI)

**Reviewer:** reviewer (Phase 3 implementation)  
**Date:** 2026-07-10  
**Scope:**  
- `Packages/GrokBridge/Sources/GrokBridge/Fallback/**`  
- `Packages/GrokBridge/Sources/GrokBridge/Runtime/**`  
- `Apps/GrokAgentManager/Chat/**`  
- `Apps/GrokAgentManager/App/**`  
- Cross-read: `StreamEvent` (domain), mapper tests/fixtures, RootView / utilities as needed  
**Criteria:** Correctness vs Phase 3 plan + api-design §3 / §4.1 + component-design §2.4–2.5 + StreamEvent interface; UI can stream assistant text; package boundaries; concurrency/edge cases; maintainability; Phase 3 test contract  
**Architecture sources:**  
- `docs/architecture/implementation-plan.md` Phase 3  
- `docs/architecture/component-design.md` §2.4–2.5 + Interface detail: `StreamEvent`  
- `docs/architecture/api-design.md` §3 (streaming-json), §4.1 (`SessionRuntime`)  
- `docs/requirements/chat-and-sessions.md` (cwd lock, no concurrent prompts, Tier 1 fallback)  
**Prior reviews / signals:**  
- `phase-3-test-review.md` (**APPROVE-WITH-NOTES**)  
- `phase-3-red.md` (RED expected — mapper missing)  
- `phase-3-regression.md` (**PASS** — Domain 80/80, Bridge 55/55 incl. mapper 22, app build green)  
**Do not fix code** — findings only

**Reviewed production files:**

| Area | Absolute path |
|------|----------------|
| Event mapper | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Fallback/StreamingJSONEventMapper.swift` |
| Fallback client | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Fallback/StreamingJSONClient.swift` |
| Session runtime | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Runtime/SessionRuntime.swift` |
| Launch config | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Runtime/SessionLaunchConfig.swift` |
| Chat model | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/Chat/ChatSessionModel.swift` |
| Chat view | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/Chat/ChatView.swift` |
| Composer | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/Chat/ComposerView.swift` |
| Context bar | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/Chat/ContextBarView.swift` |
| Message bubble | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/Chat/MessageBubbleView.swift` |
| Transcript | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/Chat/TranscriptView.swift` |
| App model | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/App/AppModel.swift` |
| App services | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/App/AppServices.swift` |
| Session coordinator | `/Users/gowtam/Projects/grok-ui/Apps/GrokAgentManager/App/AppSessionCoordinator.swift` |

**Also consulted (wiring / domain):**  
`StreamEvent.swift`, `BridgeError.swift`, `ProcessRunner` / `ProcessConfiguration`, `UserFacingError.swift`, `FolderPicker.swift`, `RootView.swift`, `GrokAgentManagerApp.swift`

**Test contract (cross-check):** `StreamingJSONEventMapperTests` (22) + fixtures under `Fixtures/*.ndjson`  
**Regression signal:** Phase 3 regression **PASS** (`docs/progress/phase-3-regression.md`).

---

## Verdict

**APPROVE-WITH-NOTES**

Phase 3 delivers the planned product slice: pure NDJSON → `StreamEvent` mapper matching the locked test/wire table (grok 0.2.93), one-shot `StreamingJSONClient` with correct CLI flag assembly, minimal `SessionRuntime` wired to fallback only (protocol + busy/`turnStarted`/transport/warning behavior), and a chat UI that resolves grok, picks cwd, sends prompts, and appends streaming assistant text (plus light thinking). Package boundaries hold. Automated regression is green.

No MUST-FIX blockers for the Phase 3 outcome (“user can send a prompt and see streaming tokens”). Notes cover a real concurrent-send window while resolve/start awaits, draft-loss on preflight failure, busy vs UI streaming desync, thin coverage of client/runtime (accepted by plan test focus), and a few UX/architecture nits.

---

## Checklist

| Requirement | Result |
|-------------|--------|
| Phase 3 deliverable: send prompt → streaming tokens in UI | **PASS** (ChatSessionModel + SessionRuntime + StreamingJSONClient) |
| `StreamingJSONEventMapper` pure; fixture contract | **PASS** (matches test table; 22/22) |
| Wire map: `text`/`thought`/`end` → chunks / `turnComplete`; unknown → ignore | **PASS** |
| Mapper does not emit `.turnStarted` | **PASS** |
| `StreamingJSONClient`: `grok -p … --output-format streaming-json --cwd …` + optional agent/model/always-approve | **PASS** |
| Explicit executable URL (not PATH alone) | **PASS** (`config.grokPath` → `fileURLWithPath`) |
| Non-zero exit → failure path (`.failed` via runtime) | **PASS** (`BridgeError.processFailed`) |
| Minimal `SessionRuntime` fallback-only | **PASS** (`preferACP` ignored for selection; warning if true) |
| `SessionRuntimeProtocol` surface matches component-design §2.5 | **PASS** |
| `start` emits `.transport(.streamingJson)` | **PASS** |
| `send` emits `.turnStarted`, chunks, `.turnComplete` or `.failed` | **PASS** (synthesizes complete if no `end`) |
| `send` while busy → `BridgeError.busy` | **PASS** |
| `stop` / `restart` = cancel active + start | **PASS** (minimal) |
| App: ChatView + ComposerView + ChatSessionModel streaming | **PASS** |
| cwd picker; hard-coded/settings/auto grok path | **PASS** (FolderPicker + `GrokBinaryResolver`, preferredPath nil) |
| cwd immutable after first prompt | **PASS** |
| Empty / whitespace send blocked | **PASS** (`canSend`) |
| Package deps: Bridge → Domain only; UI may import Bridge | **PASS** |
| Phase scope: no ACP / full runtime switch / Activity panel / SessionStore | **PASS** |
| Maps only onto existing `StreamEvent` cases | **PASS** |
| Matches Phase 3 test focus (mapper fixtures) | **PASS** |
| UI manual smoke | **DEFERRED** — plan allows; not evidenced in this review |
| No concurrent prompts (disable while streaming) | **PASS** happy path; **SHOULD-FIX** race during preflight awaits |

---

## Detailed review

### 1. `StreamingJSONEventMapper` (§2.4 / test contract)

**Public surface:** `enum StreamingJSONEventMapper` + `static mapLine(_:) -> StreamEvent?`

| Behavior | Assessment |
|----------|------------|
| Trim whitespace/newlines | Correct |
| Non-JSON / blank / missing `type` → `nil` | Correct; never throws |
| `text` / `thought` require string `data` (incl. empty string) | Matches tests |
| `end` → `.turnComplete` (extra fields ignored) | Correct |
| Unknown types → `nil` | Forward-compatible |
| No `.turnStarted` | Correct (runtime/client) |

Documented wire shape for grok 0.2.93 in source comments — good; api-design §3 still lacks an explicit type table (test-review already noted). Implementation is a faithful pure mapper; no findings against the Phase 3 test contract.

---

### 2. `StreamingJSONClient` (§2.4 / api-design §3)

**Command assembly (`makeProcessConfiguration`):**

```text
grok -p <prompt> --output-format streaming-json --cwd <cwd>
  [--agent <name>] [--model <id>] [--always-approve]
```

Matches api-design §3. Prompt is a separate argv element (no shell interpolation). Optional flags omitted when empty/`false`. Environment inherits (no API keys). `currentDirectoryURL` left nil — cwd is passed via `--cwd`, which matches the documented flag table.

**`stream`:** pumps `ProcessRunner` events → mapper on stdout; collects stderr for failure detail; non-success exit → `BridgeError.processFailed`; cancellation finishes without throw; `onTermination` cancels the pump task (propagates to runner kill path from Phase 2).

Does **not** emit `.turnStarted` or synthesize `.turnComplete` — correctly delegated to `SessionRuntime` (documented).

No unit tests for client (plan test focus is mapper only). Acceptable for Phase 3; residual risk under SHOULD-FIX / NIT.

---

### 3. `SessionRuntime` + `SessionLaunchConfig` (§2.5 / api-design §4.1)

**Protocol:** Matches component-design exactly (`events`, `isBusy`, `start` / `send` / `stop` / `restart`).

**Phase 3 policy (documented in type):**

| Concern | Implementation |
|---------|----------------|
| Transport | Always streaming-json; emits `.transport(.streamingJson)` on `start` |
| `preferACP` | Not used for selection; if `true`, non-fatal `.warning` about limited fallback |
| Process lifetime | No long-lived process on `start`; one-shot process per `send` |
| Busy | Set under lock before spawn; cleared after task completes / stop |
| Turn lifecycle | Yield `.turnStarted` then client events; synthesize `.turnComplete` if no `end` or on cancel; errors → `.failed` (not thrown from `send` after task start) |
| `stop` | Cancel `activeTask`, await, clear busy |
| `restart` | `stop` + `start` |

**api-design `start` postcondition “Process running”:** Not literally true in Phase 3 (process starts on `send`). Appropriate for “minimal runtime wired to fallback only”; full long-lived process is Phase 4/5 ACP.

**Concurrency:** Unfair lock + `@unchecked Sendable`; event `AsyncStream` continuation used from the send task. Reasonable for a thin facade. `BridgeError` gained `.busy` with localized description — good for UI mapping.

**Minor taxonomy:** “Session not started” uses `.processFailed` rather than a dedicated case — see NIT.

---

### 4. App composition (`AppServices` / `AppSessionCoordinator` / `AppModel`)

| Piece | Role | Assessment |
|-------|------|------------|
| `AppServices` | Resolver + coordinator composition root | Clear; Phase 3 comment accurate |
| `resolveGrokPath()` | `preferredPath: nil` auto-detect | Meets “hard-coded or settings or detect”; settings path deferred |
| `AppSessionCoordinator` | Single `SessionRuntime`; lazy `ensureStarted`; config equality short-circuit | Enforces “one runtime” rule; stop/restart helpers present |
| `AppModel` | Owns services + chat; banner/toast callbacks | Clean chrome binding for RootView |

Coordinator does not recreate the runtime instance (stable `events` stream for the chat model) — correct.

---

### 5. Chat UI (`ChatSessionModel` + views)

**Streaming model mapping vs data-model / StreamEvent:**

| Event | UI mutation |
|-------|-------------|
| `.turnStarted` | `isStreaming = true`; ensure assistant placeholder |
| `.agentMessageChunk` | Append to streaming assistant `Message.content` |
| `.agentThoughtChunk` | Append `thinkingText`; show strip |
| `.turnComplete` | End streaming; finalize assistant |
| `.failed` | End streaming; finalize (placeholder text if empty); toast |
| `.warning` | Banner |
| `.transport` | Ignored (static “Fallback” badge in context bar) |
| tools / plan / permission | Intentionally ignored (Phase 5) |

Aligns with data-model’s event → mutation intent for message/thought/complete/error (`failed`).

**Product rules:**

- cwd required before send; FolderPicker; locked after first prompt with toast — **PASS**  
- Empty/whitespace blocked — **PASS**  
- Composer disabled while `isStreaming`; send button affordance — **PASS**  
- Return path via `onSubmit` + Cmd+Return menu command — present (SwiftUI multi-line Return vs Shift+Return fidelity is platform-fragile — NIT)  
- Markdown: inline-only attributed parse — partial vs ui-ux “code blocks/lists” (acceptable Phase 3 polish gap)

**Visual shell:** Floating composer (~640pt), context bar with project path, transcript empty state, streaming cursor, banner/toast in RootView — matches Phase 3 “basic chat” and much of ui-ux canvas intent without three-pane/activity panel (later phases).

---

### 6. Package boundaries & security

| Rule | Result |
|------|--------|
| Bridge depends only on Domain | **PASS** |
| No Bridge → Storage/AgentFiles/UI | **PASS** |
| UI imports Bridge + Domain | **PASS** |
| Explicit absolute-ish grok path from resolver | **PASS** (relative-path residual is Phase 2 debt) |
| No API key injection | **PASS** |
| Prompt via argv not shell | **PASS** |
| Non-sandboxed entitlements | Intentional; process spawn OK |

---

### 7. Maintainability

**Strengths:** Clear `Fallback/` + `Runtime/` layout matching plan; mapper pure and documented; client/runtime split; app composition root; StreamEvent-only UI consumption; Phase 3 limitations called out in comments (`preferACP`, activity deferred).

**Frictions:** No automated tests for client/runtime/UI; concurrent preflight not gated; thinking `DisclosureGroup` non-interactive (`.constant(true)`); duplicated unfair-lock helper vs ProcessRunner (private copy — fine).

---

## Findings

### Finding 1 — Concurrent `send` during preflight can corrupt transcript

- **Severity:** SHOULD-FIX (high)  
- **Location:** `ChatSessionModel.send()`  
- **Description:** `isStreaming` (and thus `canSend == false`) is set only **after** `await resolveGrokPathIfNeeded()` and `await ensureStarted`. Those awaits release the main actor. First resolve can take noticeable time (multi-candidate version checks). If the user types a new draft and sends again during that window, a second `send()` passes `canSend`, appends another user/assistant pair, and may hit `BridgeError.busy`. The catch path sets `isStreaming = false` and `finalizeStreamingAssistant` using the **second** placeholder id, while the first turn may still be running — chunks can attach to a new placeholder and the first assistant row can remain stuck `isStreaming`.  
- **Suggestion:** Set an in-flight flag / `isStreaming = true` immediately after accepting the prompt (before any `await`), or use a single-flight `send` gate; include `runtime.isBusy` in `canSend`. On catch, do not clear streaming if another turn owns the runtime.

### Finding 2 — Draft cleared before preflight succeeds

- **Severity:** SHOULD-FIX  
- **Location:** `ChatSessionModel.send()` (`draft = ""` before resolve/start)  
- **Description:** If binary resolve or `ensureStarted` fails, the user’s text is already wiped and only a toast remains. Common on first launch when grok is missing.  
- **Suggestion:** Clear draft only after preflight succeeds (or restore draft in `catch` when no user message was appended).

### Finding 3 — UI `isStreaming` vs runtime `isBusy` desync on terminal events

- **Severity:** SHOULD-FIX  
- **Location:** `ChatSessionModel.handle` (`.failed` / `.turnComplete`) vs `SessionRuntime.send` busy flag  
- **Description:** Terminal stream events clear `isStreaming` as soon as the event is handled, which can precede `send` finishing and clearing `_isBusy`. A fast follow-up can then hit `.busy` (“Still streaming”) even though the composer looks idle. Conversely, `canSend` does not consult `runtime.isBusy`.  
- **Suggestion:** Keep composer disabled until `await runtime.send` returns, and/or `canSend = !isStreaming && !runtime.isBusy`; clear busy before yielding terminal events if the protocol should allow immediate re-send after `.failed`.

### Finding 4 — Limited fallback warning only when `preferACP == true`

- **Severity:** SHOULD-FIX (soft)  
- **Location:** `SessionRuntime.start`; api-design §3  
- **Description:** §3 says to surface “Using limited fallback mode” for emergency fallback multi-turn. Phase 3 always uses fallback but emits `.warning` only if `preferACP` is true. App hard-codes `preferACP: false`, so the banner never appears; context bar “Fallback” label is the only cue.  
- **Suggestion:** Either emit a one-shot warning on first Phase 3 bind, or document that the persistent “Fallback” badge satisfies §3 for this phase. When Phase 5 adds ACP switch, keep warning on actual fallback.

### Finding 5 — No unit tests for `StreamingJSONClient` / `SessionRuntime`

- **Severity:** SHOULD-FIX (quality; not plan green-gate)  
- **Location:** `Packages/GrokBridge/Tests` (mapper only)  
- **Description:** Plan test focus is fixture → `StreamEvent` (+ UI manual smoke). Client flag assembly, busy throw, turnStarted/transport/warning, exit→failed, and synthetic turnComplete are untested. Regression green does not prove CLI argv or runtime lifecycle.  
- **Suggestion:** Add a small suite with a fake/injected runner (or record `ProcessConfiguration`) and a fake event source; keep mapper fixtures as the wire SoT.

### Finding 6 — Thinking strip not collapsible / not auto-collapsed

- **Severity:** NIT (Phase 3 “light” thinking; full activity is Phase 5)  
- **Location:** `TranscriptView.thinkingStrip` (`DisclosureGroup(isExpanded: .constant(true))`)  
- **Description:** ui-ux wants collapsible thinking that auto-collapses on turn complete. Phase 3 keeps the strip expanded whenever text exists.  
- **Suggestion:** Bind expansion to `@State` / model; set expanded on first thought chunk, collapse on `.turnComplete` unless user pinned open.

### Finding 7 — Markdown rendering is inline-only

- **Severity:** NIT  
- **Location:** `MessageBubbleView.assistantBody`  
- **Description:** `interpretedSyntax: .inlineOnlyPreservingWhitespace` skips fenced code blocks and block lists called out in ui-ux. Fine for early streaming; may flash plain vs attributed as incomplete markdown parses.  
- **Suggestion:** Later phase: full markdown or deferred reparse on turn complete for assistant messages.

### Finding 8 — “Session not started” mapped to `processFailed`

- **Severity:** NIT  
- **Location:** `SessionRuntime.send`  
- **Description:** Precondition failure uses `BridgeError.processFailed(detail:)` — works but confuses telemetry/UI copy (“Process failed” vs “Start session first”).  
- **Suggestion:** Dedicated `BridgeError` case or reuse a clearer existing case when expanding the error enum.

### Finding 9 — Return vs Shift+Return send semantics

- **Severity:** NIT  
- **Location:** `ComposerView` `TextField` + `onSubmit`  
- **Description:** Requirements: Return = send, Shift+Return = newline. SwiftUI multi-line `TextField` behavior varies; app also provides Cmd+Return. Manual smoke should confirm.  
- **Suggestion:** Verify on macOS; if Return inserts newline only, add explicit key handling or document Cmd+Return as the send shortcut.

### Finding 10 — api-design §3 wire table still undocumented in architecture

- **Severity:** NIT (docs; called out in phase-3-test-review)  
- **Location:** `docs/architecture/api-design.md` §3 vs mapper comments/tests  
- **Description:** Concrete `type` → `StreamEvent` mapping lives in tests + mapper header only.  
- **Suggestion:** Fold the v1 table into api-design §3 after green (observed grok 0.2.93).

---

## MUST-FIX

_None._

---

## SHOULD-FIX

1. **Single-flight send / early busy UI:** Gate concurrent `send` across resolve/`ensureStarted` awaits; don’t let a second send finalize the wrong assistant placeholder.  
2. **Preserve draft on preflight failure:** Clear composer only after user message is committed / preflight OK.  
3. **Align `isStreaming` with `isBusy`:** Avoid idle composer while runtime still busy (or clear busy before terminal events).  
4. **Fallback warning policy:** Clarify/implement §3 “limited fallback mode” cue for always-fallback Phase 3 (banner vs badge).  
5. **Optional client/runtime unit tests:** Flag assembly, busy, turnStarted/complete/failed synthesis with a fake runner.

---

## NIT

1. Collapsible / auto-collapse thinking strip.  
2. Richer markdown (code blocks) when not mid-broken-fence.  
3. Dedicated error for “session not started”.  
4. Confirm Return/Shift+Return vs Cmd+Return on macOS.  
5. Document streaming-json wire table in api-design §3.

---

## Summary for orchestrator

| Field | Value |
|-------|--------|
| **Path** | `docs/progress/phase-3-impl-review.md` |
| **MUST-FIX** | None |
| **Verdict** | **APPROVE-WITH-NOTES** |
| **Regression** | PASS (80 Domain + 55 Bridge + app build) |
| **Phase 3 outcome** | Met in code: streaming-json path + chat UI ready for manual smoke |
