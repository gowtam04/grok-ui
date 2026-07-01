# Message Send Bug — Investigation Log

**Symptom:** User sends a chat message (e.g. "test", "Hi"). Message appears briefly (streaming indicator / user bubble flash), then disappears. Main chat area returns to empty state. Sidebar shows session title updated (e.g. "Hi", "test") with "Streaming" or "in 0s". Activity panel may show Thinking.

**Status:** Unresolved as of 2026-07-01. User confirmed both fix attempts failed.

---

## Confirmed facts (from investigation)

| Finding | Detail |
|---------|--------|
| Persistence works | SwiftData at `~/Library/Application Support/GrokAgentManager/default.store` contains messages |
| Session `test` | 6 rows: 3× user `"test"`, 3× empty assistant |
| Session `Hi` | 2 rows: user `"Hi"`, empty assistant |
| Transport | ACP enabled (`useACP = 1`), grok `0.2.77` at `~/.grok/bin/grok` |
| defaultCwd | `/Users/gowtam/Documents/Grok` |
| App logs | No log files on disk; only `print()` behind Settings → Debug logging |
| Assistant content | Always empty in DB — thought chunks may arrive (activity panel) but `agent_message_chunk` never persisted |
| No error toast | User reported no visible error toast on failure (may be related to `loadMessages` clearing banners) |

---

## Architecture (send flow)

```
ChatInputView → ChatView.sendMessage()
  → SessionCoordinator.sendMessage()
    → SessionStore.appendMessage (user + assistant) + save()
    → chatViewModel.messages.append (optimistic UI)
    → transport.sendPrompt() [ACP: blocking RPC; Headless: async stream]
  → StreamEvents → SessionCoordinator.handleEvent → ChatViewModel
```

**UI reads from:** `ChatViewModel.messages` (in-memory), not SwiftData directly.

**Session selection:** `AppState.selectedSessionID` (not persisted) vs `SessionCoordinator.activeSession`.

---

## Approach 1 — First fix pass (plan + implementation)

### Hypothesis
`abortPendingSend` in `ChatView.sendMessage()` catch block rolls back in-memory messages after `sendPrompt` throws, while SwiftData already persisted them. Re-selecting same session blocked by guard in `SessionListView.selectSession`.

### Changes made

| File | Change |
|------|--------|
| `SessionCoordinator.swift` | Catch `sendPrompt` errors internally; `finishStreamingWithError` + `showError`; don't rethrow |
| `ChatView.swift` | Replace `abortPendingSend` with `reloadMessagesFromActiveSession()` + restore input |
| `ChatView.swift` | `syncStaleMessagesIfNeeded()` on appear + `onChange(selectedSessionID)` |
| `SessionListView.swift` | Allow re-select when `chatViewModel.messages` empty |
| `AppRuntimeCoordinator.swift` | Add `sessionEpoch`; `replaceSessionDependencies()` |
| `GrokAgentManagerApp.swift` | `.id(runtimeCoordinator.sessionEpoch)` on `MainWindowView` |
| `AppRuntimeCoordinator.swift` | Restore session via `selectedSessionID ?? priorActiveSessionID` after grok resolve |
| Tests | `testSendMessagePromptFailureKeepsPersistedMessagesInViewModel`, `testLoadMessagesRestoresPersistedMessagesAfterEmptyViewModel` |

### Bug found during testing
`finishStreamingWithError` did not clear `chatViewModel.isStreaming` — fixed by adding `receiveStreamEvent(.turnComplete)` in catch block.

### Result
**Tests passed (189+). User reported: still broken.**

---

## Approach 2 — Second fix pass (after user screenshot with "Hi")

### Hypothesis
Stale `@Environment(ChatViewModel.self)` / `@Environment(SessionCoordinator.self)` — coordinator updates one instance, UI displays another from environment injection. Also: launch `.task` cancelled when `sessionEpoch` rebuilds view; `loadMessages` clears error banner; `MessageListView` layout collapse; `selectedSessionID` set without `activeSession` loaded.

### Changes made

| File | Change |
|------|--------|
| `ChatView.swift` | Remove `@Environment(ChatViewModel/SessionCoordinator)`; read from `runtimeCoordinator.sessionDependencies` |
| `ChatView.swift` | Add `@Environment(SessionStore)`; `loadSelectedSessionIfNeeded()` via `.task(id: selectedSessionID)` and `.task(id: sessionEpoch)` |
| `ChatView.swift` | `reloadMessagesFromActiveSession()` fetches fresh from `SessionStore` by ID |
| `MessageListView.swift` | `.frame(maxWidth: .infinity, maxHeight: .infinity)` |
| `ChatView.swift` | Message list wrapper also gets `maxHeight: .infinity` |
| `SessionCoordinator.swift` | `ensureSessionLoaded(sessionID:)` — select or reload if active |
| `SessionCoordinator.swift` | `syncViewModelMessagesFromSession()` after every `sendMessage` |
| `ChatViewModel.swift` | `loadMessages(clearingErrors:)` — sync path uses `clearingErrors: false` |
| `SessionListView.swift` | Use `runtimeCoordinator.sessionDependencies` for coordinator/viewModel |
| `ActivityPanelView.swift` | Same runtimeCoordinator binding |
| `GrokAgentManagerApp.swift` | `AppRootView` + `LaunchTaskView` sibling to avoid launch task cancellation on epoch rebuild |
| Tests | `testEnsureSessionLoadedReloadsPersistedMessagesForActiveSession` |

### Result
**Tests passed. User reported: still broken.**

---

## Theories considered but not fully validated

### A. ACP `sendPrompt` throws after partial streaming
- Thought chunks arrive; `agent_message_chunk` never in DB
- Would explain empty assistant rows
- **Not confirmed:** debug logging not captured from live repro

### B. Environment / instance desync
- `GrokAgentManagerApp` injects nested `.environment(sessionDependencies.chatViewModel)`
- `@State runtimeCoordinator` in App may not re-propagate environment on `sessionDependencies` replace
- Approach 2 routed views through `runtimeCoordinator` — **still failed**

### C. `sessionEpoch` + `.id()` rebuild wipes state at bad time
- Launch task race: `applyGrokResolved` bumps epoch before `restoreOrCreateSessionIfNeeded`
- Approach 2 added `LaunchTaskView` sibling — **still failed**

### D. `selectSession` never called for selected session
- `syncStaleMessagesIfNeeded` required `activeSession` — empty if never loaded
- Approach 2 added `ensureSessionLoaded` + tasks — **still failed**

### E. MessageListView layout
- ScrollView without `maxHeight: .infinity` — single bubble floating in wrong place
- Approach 2 added frame — **still failed** (user may still see empty or flash)

### F. `loadMessages` clearing error banner
- `syncViewModelMessagesFromSession` after `showError` wiped toast
- Fixed with `clearingErrors: false` — user had reported no toast before this fix too

### G. SwiftData `sortedMessages` empty on fetch
- Relationship not faulted in when reloading
- Approach 2 fetches by ID from `SessionStore` — **still failed**

### H. Headless vs ACP semantics
- Headless: `sendPrompt` returns immediately, errors as stream events
- ACP: `sendPrompt` blocks and throws
- User has ACP on — throw path was primary suspect

---

## Files modified (cumulative, uncommitted)

```
GrokAgentManager/Features/Chat/ChatView.swift
GrokAgentManager/Features/Chat/ChatViewModel.swift
GrokAgentManager/Features/Chat/MessageListView.swift
GrokAgentManager/Features/Sessions/SessionListView.swift
GrokAgentManager/Features/ActivityPanel/ActivityPanelView.swift
GrokAgentManager/Services/Session/SessionCoordinator.swift
GrokAgentManager/App/AppRuntimeCoordinator.swift
GrokAgentManager/GrokAgentManagerApp.swift
GrokAgentManagerTests/SessionCoordinatorTests.swift
GrokAgentManagerTests/ChatViewModelTests.swift
```

(Also pre-existing sidebar/grouper changes from earlier session in git status.)

---

## What was NOT tried

1. **Live repro with Debug logging enabled** — capture `[SessionCoordinator] sendPrompt failed`, `[ACPClient]`, stderr
2. **Manual ACP session** — stdin/stdout probe of `grok agent stdio` for actual `sessionUpdate` keys in grok 0.2.77
3. **Disable ACP** (`useACP = false`) — test if headless mode shows messages correctly
4. **Runtime UI instrumentation** — os_log or file log on every `messages` mutation, `loadMessages`, `selectSession`, `sessionEpoch` bump
5. **Convert `SessionDependencies` to `@Observable` class** — single environment object instead of nested injection
6. **Remove `sessionEpoch` / `.id()` entirely** — test if rebuild causes regression
7. **UI test** — automated send + assert message visible
8. **Check if `@Bindable var chatViewModel = runtimeCoordinator.sessionDependencies.chatViewModel` in body** still snapshots stale reference under Observation
9. **Verify built app** — user may be running old build without Cmd+R / clean build
10. **ACP message chunk parser** — grok may emit different `sessionUpdate` string than `agent_message_chunk`
11. **Permission handler / overlay** blocking or resetting view state
12. **SwiftData ModelContext** — multiple contexts or save timing

---

## Recommended next session steps

### 1. Confirm repro environment
- Clean build: `xcodebuild clean build`
- Run from Xcode with **Debug logging ON**
- Note transport: ACP vs headless toggle test

### 2. Add temporary diagnostic logging (high value)
Instrument in `SessionCoordinator.sendMessage`, `loadMessages`, `selectSession`, `syncViewModelMessagesFromSession`, `ChatView.loadSelectedSessionIfNeeded`:
- `chatViewModel` object identifier
- `messages.count`
- `activeSession?.id` vs `selectedSessionID`
- `sessionEpoch`

Write to `~/Library/Application Support/GrokAgentManager/debug.log` (not just print).

### 3. ACP transport probe
- Run `grok agent --model "..." stdio` manually
- `session/new` → `session/prompt` with "Hi"
- Log all `session/update` notification `sessionUpdate` values

### 4. Quick isolation test
- Settings → disable ACP (headless mode) → new session → send "Hi"
- If headless works, focus on ACP `sendPrompt` + chunk parsing

### 5. Nuclear UI test
- In `MessageListView`, show debug overlay: `messages.count`, `activeSession ID` — confirms whether data exists but doesn't render vs truly empty

### 6. Consider reverting `sessionEpoch` / `.id()` if logging shows rebuild during send

---

## Key code references

| Concern | Path |
|---------|------|
| Send entry | `GrokAgentManager/Features/Chat/ChatView.swift` — `sendMessage()` |
| Persist + transport | `GrokAgentManager/Services/Session/SessionCoordinator.swift` — `sendMessage()`, `ensureSessionLoaded()` |
| Message display | `GrokAgentManager/Features/Chat/MessageListView.swift` |
| Environment injection | `GrokAgentManager/GrokAgentManagerApp.swift` — `AppRootView` |
| Session restore | `GrokAgentManager/App/AppRuntimeCoordinator.swift` |
| ACP send | `GrokAgentManager/Services/ACP/ACPTransport.swift` — `sendPrompt()` |
| Chunk parsing | `GrokAgentManager/Services/ACP/ACPStreamParser.swift` |
| Rollback (legacy) | `GrokAgentManager/Features/Chat/ChatViewModel.swift` — `abortPendingSend()` (no longer used on send catch) |

---

## User screenshots timeline

1. **First report:** Empty chat + "test" session; brief streaming/thinking state then blank
2. **After fix 1:** Same behavior
3. **Second report ("Hi"):** Empty chat, sidebar "Hi" selected, small blue "Hi" pill floating in main area (likely user bubble with broken layout or flash), composer ready

---

*Log created for handoff to next debugging session.*