# Implementation Plan

Granular phases aligned with product build order. Each phase has strict file ownership — `/build-orchestrator` subagents must not edit files outside their phase scope.

**Target:** macOS 14+, Xcode 15+, Swift 5.9+

---

## Phase 1: Xcode Scaffolding & App Shell

- **What gets built:**
  - `GrokAgentManager.xcodeproj` (macOS App, non-sandboxed)
  - `GrokAgentManagerApp.swift`, `AppState.swift`
  - `MainWindowView.swift`, `SidebarView.swift`, `ContentRouterView.swift`
  - `AppColors.swift`, `AppTypography.swift`, `Assets.xcassets`
  - Empty placeholder views: Chat, Agents, Settings
- **Depends on:** Nothing
- **Produces:** Runnable app with three-column shell, sidebar navigation, dark appearance default
- **Parallel opportunities:** Theme + Shell views in parallel
- **Test focus:** App launches without crash; sidebar selection switches placeholder content

---

## Phase 2: Grok Path Resolution & Settings Foundation

- **What gets built:**
  - `GrokPathResolver.swift`, `GrokProcessRunner.swift`
  - `AppSettings.swift`, `SettingsStore.swift`
  - `SettingsView.swift` (grok path picker, test button, version label)
  - Wire `AppState` to surface "grok not found" banner stub
- **Depends on:** Phase 1
- **Produces:** User can configure and validate grok binary path; `grok --version` displayed
- **Parallel opportunities:** Path resolver tests + Settings UI in parallel
- **Test focus:** `GrokPathResolverTests` — detection order, invalid path, mock executable

---

## Phase 3: Headless Chat (streaming-json bootstrap)

- **What gets built:**
  - `SessionTransport.swift` (protocol only)
  - `StreamingJSONParser.swift`, `HeadlessGrokClient.swift`, `HeadlessTransport.swift`
  - `SessionCoordinator.swift` (headless-only path initially)
  - `ChatView.swift`, `ChatViewModel.swift`, `MessageListView.swift`, `MessageBubbleView.swift`, `ChatInputView.swift`
  - `FolderPickerField.swift`, `MarkdownText.swift`
  - `StatusBanner.swift` (grok missing)
- **Depends on:** Phase 2
- **Produces:** User can pick cwd, type prompt, see streaming text + thought chunks in chat (thoughts inline or stub panel)
- **Parallel opportunities:** Parser tests || Chat UI
- **Test focus:** `StreamingJSONParserTests` with fixture lines; manual E2E: `grok -p` streams into UI

**Note:** No SwiftData yet — messages held in `ChatViewModel` memory for this phase.

---

## Phase 4: SwiftData Persistence & Session Sidebar

- **What gets built:**
  - `@Model` entities: `ChatSession`, `ChatMessage`, `ToolCallEvent`, `PlanEntry`, `Enums.swift`
  - `PersistenceController.swift`, `SessionStore.swift`
  - `SessionListView.swift`, `SessionRowView.swift`
  - Integrate `SessionCoordinator` to read/write SwiftData
  - Capture `grokSessionId` from headless JSON output if available (`sessionId` field)
- **Depends on:** Phase 3
- **Produces:** Sessions appear in sidebar; messages persist across app restart (headless mode)
- **Parallel opportunities:** SwiftData models || Session list UI
- **Test focus:** Create session, add messages, relaunch app, verify sidebar count and message content

---

## Phase 5: ACP stdio Integration

- **What gets built:**
  - `ACPMessage.swift`, `ACPClient.swift`, `ACPStreamParser.swift`, `ACPTransport.swift`
  - Extend `SessionCoordinator` to prefer ACP when `SettingsStore.useACP == true`
  - `session/new` with `_meta.agentProfile`, `session/prompt` streaming
  - Store `grokSessionId` from ACP `session/new` response
  - `AgentPicker.swift` stub (wired in Phase 7)
- **Depends on:** Phase 4
- **Produces:** Multi-turn ACP chat with streaming `agent_message_chunk`; fallback to headless on ACP init failure
- **Parallel opportunities:** `ACPMessageTests` (fixtures) || `ACPClient` actor || transport wiring
- **Test focus:** `ACPMessageTests` encode/decode; manual E2E: `grok agent stdio` multi-turn conversation

**ACP spawn command:**
```swift
[grokPath, "agent", modelFlag?, alwaysApproveFlag?, "stdio"]
// e.g. ["/Users/me/.grok/bin/grok", "agent", "--always-approve", "stdio"]
```

---

## Phase 6: Activity Panel (tools, thinking, plan)

- **What gets built:**
  - `ActivityPanelView.swift`, `ToolCallLogView.swift`, `ThinkingStreamView.swift`, `PlanChecklistView.swift`
  - `SessionCoordinator` event routing for `tool_call`, `tool_call_update`, `plan`
  - Persist `ToolCallEvent` + `PlanEntry` to SwiftData per turn
  - `ACPPermissionHandler.swift` stub (approve-all passthrough when auto-approve on)
  - Collapsible right panel toggle in `MainWindowView`
- **Depends on:** Phase 5
- **Produces:** Right panel shows live tool calls, thinking stream, plan checklist during ACP sessions
- **Parallel opportunities:** Three panel subviews in parallel
- **Test focus:** Simulate `StreamEvent` sequence in unit test; verify SwiftData tool event status transitions

---

## Phase 7: Agent Management

- **What gets built:**
  - `GrokInspectService.swift`, `InspectModels.swift`, `AgentProfile.swift`
  - `AgentStore.swift`, `AgentFileParser.swift`, `AgentValidator.swift`
  - `AgentsGridView.swift`, `AgentCardView.swift`, `AgentEditorView.swift`, `AgentsViewModel.swift`
  - `AgentPicker.swift` (full wiring in chat header)
  - Add Yams SPM dependency
  - "Chat with this agent" → new session with `agentName` preset
- **Depends on:** Phase 5 (ACP `agentProfile`), Phase 2 (process runner for inspect)
- **Produces:** Full agent CRUD; inspect-driven card list; chat sessions launch with selected agent
- **Parallel opportunities:** File parser tests || Agents grid UI || Inspect service
- **Test focus:** `AgentFileParserTests`, `AgentValidatorTests`; create agent → verify file on disk → appears in inspect list

---

## Phase 8: Auth, Login UI & Guided Onboarding

- **What gets built:**
  - `GrokAuthService.swift`
  - Extend `SettingsView` — login status, sign in/out buttons
  - `OnboardingView.swift`, `OnboardingStepViews.swift`, `OnboardingViewModel.swift`
  - Chat `StatusBanner` — not authenticated, login CTA
  - Block chat send when `authState != .authenticated`
  - `hasCompletedSetup` flag in `SettingsStore`
- **Depends on:** Phase 2, Phase 3
- **Produces:** First-run guided setup; `grok login` / `grok logout` from UI; auth gating on chat
- **Parallel opportunities:** Auth service || Onboarding UI
- **Test focus:** Mock auth.json presence; login subprocess spawn (manual E2E with real OAuth)

---

## Phase 9: Session Resume via `session/load`

- **What gets built:**
  - `SessionRuntime.swift` — reconnect logic
  - On session select: if `grokSessionId` present → `ACPTransport.loadSession()` instead of `session/new`
  - Load historical messages from SwiftData into `ChatViewModel` on select
  - Error state when load fails: banner + "Start Fresh" action (clears `grokSessionId`, new `session/new`)
  - Session rename/delete context menu in sidebar
- **Depends on:** Phase 5, Phase 4
- **Produces:** v1 launch bar item — resume session after relaunch with grok context intact
- **Parallel opportunities:** Resume logic || Sidebar context menu
- **Test focus:** Create session → send messages → quit app → relaunch → select session → send follow-up; verify grok remembers context

---

## Phase 10: Polish, Error States & Launch Readiness

- **What gets built:**
  - Complete `SettingsView` — default cwd, model dropdown (`grok models`), auto-approve toggle, useACP toggle, debug logging
  - `ACPPermissionHandler` full implementation when auto-approve off
  - Error recovery: process crash → reconnect banner
  - Keyboard shortcuts: Cmd+N (new session), Return/Shift+Return in input
  - Empty states for sessions, agents
  - `Info.plist` — bundle ID, minimum macOS 14
  - README in repo root (setup instructions only)
- **Depends on:** Phases 6–9
- **Produces:** v1 launch checklist complete (see `constraints-and-scope.md`)
- **Parallel opportunities:** Settings polish || Error banners || Shortcuts
- **Test focus:** Full manual E2E against v1 launch checklist

---

## Phase Dependency Graph

```
Phase 1 (Shell)
    └── Phase 2 (Grok path + settings)
            ├── Phase 3 (Headless chat)
            │       └── Phase 4 (SwiftData + sidebar)
            │               └── Phase 5 (ACP)
            │                       └── Phase 6 (Activity panel)
            │                               └── Phase 9 (Resume)
            │                                       └── Phase 10 (Polish)
            ├── Phase 7 (Agents) ← needs Phase 5
            └── Phase 8 (Auth + onboarding) ← needs Phase 3
```

**Parallel tracks after Phase 5:**
- Track A: Phase 6 → 9 → 10
- Track B: Phase 7 (can start after Phase 5)
- Track C: Phase 8 (can start after Phase 3, ideally after Phase 2)

---

## /build-orchestrator Handoff Notes

| Phase | Suggested subagent split | Files exclusively owned |
|-------|-------------------------|-------------------------|
| 1 | 1 agent | `App/`, `UI/Shell/`, `UI/Theme/`, `GrokAgentManagerApp.swift` |
| 2 | 1 agent | `Services/Grok/GrokPathResolver`, `GrokProcessRunner`, `Core/Settings/`, `Features/Settings/` (partial) |
| 3 | 2 agents | Agent A: `Services/Headless/`, `SessionTransport`, `SessionCoordinator` (partial). Agent B: `Features/Chat/`, `UI/Components/` (chat-related) |
| 4 | 1 agent | `Core/Models/`, `Core/Persistence/`, `Features/Sessions/` |
| 5 | 1 agent | `Services/ACP/` |
| 6 | 1 agent | `Features/ActivityPanel/`, `ACPPermissionHandler`, coordinator event routing |
| 7 | 2 agents | Agent A: `Services/Agent/`, `GrokInspectService`. Agent B: `Features/Agents/` |
| 8 | 1 agent | `GrokAuthService`, `Features/Onboarding/`, settings auth section |
| 9 | 1 agent | `SessionRuntime`, sidebar menus, resume logic in coordinator |
| 10 | 1 agent | Cross-cutting polish (touch only files from prior phases for bugfixes) |

**Regression gate:** After each phase, app must build and prior phases' manual smoke tests must still pass.