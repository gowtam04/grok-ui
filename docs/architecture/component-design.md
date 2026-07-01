# Component Design

Strict file ownership — each file is owned by exactly one implementation phase (see `implementation-plan.md`).

---

## Layer 1: App Entry & Shell

### `GrokAgentManagerApp.swift`
- **Responsibility:** App lifecycle, SwiftData container injection, initial auth check.
- **Interface:** `@main struct GrokAgentManagerApp: App`
- **Dependencies:** `PersistenceController`, `AppState`
- **Owner:** Phase 1

### `AppState` (`App/AppState.swift`)
- **Responsibility:** Global navigation selection, auth state mirror, onboarding flag.
- **Interface:**
  ```swift
  @Observable final class AppState {
      var selectedSidebarItem: SidebarItem  // sessions, agents, settings
      var authState: AuthState
      var showOnboarding: Bool
  }
  ```
- **Dependencies:** `GrokAuthService`, `SettingsStore`
- **Owner:** Phase 1

### `MainWindowView` (`UI/Shell/MainWindowView.swift`)
- **Responsibility:** Three-column `NavigationSplitView` — sidebar, content, activity panel.
- **Dependencies:** `AppState`, `SessionCoordinator`, feature views
- **Owner:** Phase 1

### `SidebarView` (`UI/Shell/SidebarView.swift`)
- **Responsibility:** Sessions list + nav to Agents/Settings; New Session button.
- **Dependencies:** `SessionStore`, `SessionCoordinator`
- **Owner:** Phase 4

---

## Layer 2: Grok Integration (critical seam)

### `GrokPathResolver` (`Services/Grok/GrokPathResolver.swift`)
- **Responsibility:** Resolve and validate grok binary path per detection order in requirements.
- **Interface:**
  ```swift
  struct GrokPathResolver {
      func resolve(configuredPath: String?) -> URL?
      func validate(at url: URL) async throws -> String  // returns version string
      func detectDefault() -> URL?
  }
  ```
- **Dependencies:** `FileManager`, optional login-shell `which`
- **Owner:** Phase 2

### `GrokProcessRunner` (`Services/Grok/GrokProcessRunner.swift`)
- **Responsibility:** Spawn one-shot grok commands (`login`, `logout`, `inspect`, `models`, `-p`).
- **Interface:**
  ```swift
  actor GrokProcessRunner {
      init(grokURL: URL, debugLogging: Bool)
      func run(arguments: [String], cwd: URL?) async throws -> ProcessResult
      func runStreaming(arguments: [String], cwd: URL?) -> AsyncThrowingStream<String, Error>
  }
  struct ProcessResult { let exitCode: Int32; let stdout: String; let stderr: String }
  ```
- **Dependencies:** `Process`, `Pipe`
- **Owner:** Phase 2

### `SessionTransport` protocol (`Services/Session/SessionTransport.swift`)
- **Responsibility:** Abstract ACP vs headless behind one streaming interface.
- **Interface:**
  ```swift
  protocol SessionTransport: AnyObject {
      var grokSessionId: String? { get }
      func connect() async throws
      func createSession(cwd: URL, agentName: String?, model: String) async throws -> String
      func loadSession(grokSessionId: String, cwd: URL) async throws
      func sendPrompt(_ text: String) async throws
      var events: AsyncStream<StreamEvent> { get }
      func disconnect()
  }
  ```
- **Owner:** Phase 3

### `ACPClient` (`Services/ACP/ACPClient.swift`)
- **Responsibility:** JSON-RPC 2.0 over stdio; request/response correlation; notification dispatch.
- **Interface:**
  ```swift
  actor ACPClient {
      init(process: Process)
      func initialize() async throws -> InitializeResult
      func request<T: Decodable>(method: String, params: Encodable) async throws -> T
      func sendPrompt(sessionId: String, text: String) async throws
      var notifications: AsyncStream<ACPNotification> { get }
      func shutdown()
  }
  ```
- **Key RPC methods:**
  - `initialize` — `{ protocolVersion: 1, clientCapabilities: { fs: { readTextFile, writeTextFile }, terminal: true } }`
  - `session/new` — `{ cwd, mcpServers: [], _meta: { agentProfile?: String } }`
  - `session/load` — `{ sessionId, cwd, mcpServers: [] }`
  - `session/prompt` — `{ sessionId, prompt: [{ type: "text", text }] }`
- **Notifications:** `session/update` → map `update.sessionUpdate` to `StreamEvent`
- **Owner:** Phase 5

### `ACPTransport` (`Services/ACP/ACPTransport.swift`)
- **Responsibility:** Implements `SessionTransport` using long-lived `grok agent stdio` process.
- **Spawn args:** `[grokURL, "agent", "--always-approve"? , "--model", model?, "stdio"]`
- **Owner:** Phase 5

### `HeadlessGrokClient` + `HeadlessTransport` (`Services/Headless/`)
- **Responsibility:** One-shot `grok -p` with `--output-format streaming-json`.
- **Streaming JSON events:**
  ```json
  {"type":"text","data":"chunk"}
  {"type":"thought","data":"chunk"}
  {"type":"end"}
  ```
- **Maps to:** `messageChunk`, `thoughtChunk`, `turnComplete`
- **Spawn args:** `["-p", prompt, "--cwd", cwd, "--output-format", "streaming-json", "--agent", name?, "--model", model, "--always-approve"?]`
- **Owner:** Phase 3

### `StreamingJSONParser` (`Services/Headless/StreamingJSONParser.swift`)
- **Responsibility:** Line-delimited JSON parse for headless mode.
- **Owner:** Phase 3

### `ACPPermissionHandler` (`Services/ACP/ACPPermissionHandler.swift`)
- **Responsibility:** When auto-approve off, respond to grok permission request notifications.
- **Interface:** `func handle(_ request: PermissionRequest) async -> PermissionOutcome`
- **Owner:** Phase 6 (stub in Phase 5)

---

## Layer 3: Domain Services

### `SessionCoordinator` (`Services/Session/SessionCoordinator.swift`)
- **Responsibility:** Owns active `SessionTransport`; orchestrates prompt send, event fan-out to SwiftData + view models.
- **Interface:**
  ```swift
  @Observable final class SessionCoordinator {
      var activeSession: ChatSession?
      var liveToolEvents: [ToolCallEvent] = []
      var liveThought: String = ""
      var livePlan: [PlanEntry] = []
      func selectSession(_ session: ChatSession) async
      func sendMessage(_ text: String) async throws
      func createNewSession(cwd: URL, agent: String?, model: String) async throws
  }
  ```
- **Event routing:**
  - `messageChunk` → append to current `ChatMessage` + `ChatViewModel`
  - `thoughtChunk` → `liveThought`
  - `toolCall` / `toolCallUpdate` → `ToolCallEvent` in SwiftData + `liveToolEvents`
  - `plan` → replace `PlanEntry` rows
  - `turnComplete` → persist, set `runtimeState = .idle`
- **Owner:** Phase 5 (bootstrap in Phase 3 with headless only)

### `SessionStore` (`Core/Persistence/SessionStore.swift`)
- **Responsibility:** SwiftData CRUD for sessions and messages.
- **Interface:**
  ```swift
  @MainActor final class SessionStore {
      func fetchAll() throws -> [ChatSession]
      func save() throws
      func delete(_ session: ChatSession) throws
      func appendMessage(to session: ChatSession, role: MessageRole, content: String) -> ChatMessage
  }
  ```
- **Owner:** Phase 4

### `PersistenceController` (`Core/Persistence/PersistenceController.swift`)
- **Responsibility:** SwiftData `ModelContainer` setup.
- **Owner:** Phase 4

### `GrokAuthService` (`Services/Grok/GrokAuthService.swift`)
- **Responsibility:** Auth check, login/logout subprocess orchestration.
- **Interface:**
  ```swift
  actor GrokAuthService {
      func checkAuth() async -> AuthState
      func login() async throws
      func logout() async throws
  }
  ```
- **Check strategy:** `auth.json` exists AND `grok models` exits 0.
- **Owner:** Phase 8

### `GrokInspectService` (`Services/Grok/GrokInspectService.swift`)
- **Responsibility:** Run `grok inspect --json` for agent inventory.
- **Interface:** `func fetchAgents(cwd: URL?) async throws -> [AgentProfile]`
- **Owner:** Phase 7

### `AgentStore` (`Services/Agent/AgentStore.swift`)
- **Responsibility:** CRUD for `~/.grok/agents/*.md`; delegates inventory to `GrokInspectService`.
- **Interface:**
  ```swift
  final class AgentStore {
      func listAgents(cwd: URL?) async throws -> [AgentProfile]
      func loadForEdit(name: String) throws -> AgentFileDocument
      func save(_ doc: AgentFileDocument) throws
      func delete(name: String) throws
      func duplicate(name: String) throws -> AgentFileDocument
  }
  ```
- **Owner:** Phase 7

### `AgentFileParser` / `AgentValidator` (`Services/Agent/`)
- **Responsibility:** YAML frontmatter parse/serialize (Yams); validation rules.
- **Owner:** Phase 7

### `SettingsStore` (`Core/Settings/SettingsStore.swift`)
- **Responsibility:** `UserDefaults` wrapper for `AppSettings`.
- **Owner:** Phase 2

---

## Layer 4: Feature UI

| Component | ViewModel | Owner Phase |
|-----------|-----------|-------------|
| `ChatView` + `ChatInputView` + `MessageListView` | `ChatViewModel` | Phase 3 (basic), Phase 5 (streaming polish) |
| `ActivityPanelView` + subviews | reads `SessionCoordinator` | Phase 6 |
| `SessionListView` | — | Phase 4 |
| `AgentsGridView` + `AgentEditorView` | `AgentsViewModel` | Phase 7 |
| `SettingsView` | `SettingsViewModel` | Phase 8 |
| `OnboardingView` (multi-step) | `OnboardingViewModel` | Phase 8 |

### `ChatViewModel` (`Features/Chat/ChatViewModel.swift`)
```swift
@Observable final class ChatViewModel {
    var inputText: String = ""
    var messages: [ChatMessage] = []
    var canSend: Bool { !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isStreaming }
    var isStreaming: Bool = false
    var banner: ChatBanner?  // auth, grok missing, error
    func send() async
}
```

### UI Components (`UI/Components/`)
- `FolderPickerField` — `NSOpenPanel` wrapper
- `AgentPicker` — searchable menu from `AgentStore`
- `StatusBanner` — auth/error CTAs
- `MarkdownText` — lightweight markdown → `Text`/`AttributedString`

---

## Complete File Tree

```
GrokAgentManager/
├── GrokAgentManager.xcodeproj
├── Package.swift                          # SPM: Yams dependency (or Xcode SPM)
├── GrokAgentManager/
│   ├── GrokAgentManagerApp.swift
│   ├── App/
│   │   └── AppState.swift
│   ├── Core/
│   │   ├── Models/
│   │   │   ├── ChatSession.swift          # @Model
│   │   │   ├── ChatMessage.swift
│   │   │   ├── ToolCallEvent.swift
│   │   │   ├── PlanEntry.swift
│   │   │   ├── Enums.swift
│   │   │   ├── AgentProfile.swift
│   │   │   ├── StreamEvent.swift
│   │   │   └── InspectModels.swift
│   │   ├── Persistence/
│   │   │   ├── PersistenceController.swift
│   │   │   └── SessionStore.swift
│   │   └── Settings/
│   │       ├── AppSettings.swift
│   │       └── SettingsStore.swift
│   ├── Services/
│   │   ├── Grok/
│   │   │   ├── GrokPathResolver.swift
│   │   │   ├── GrokProcessRunner.swift
│   │   │   ├── GrokAuthService.swift
│   │   │   └── GrokInspectService.swift
│   │   ├── ACP/
│   │   │   ├── ACPMessage.swift
│   │   │   ├── ACPClient.swift
│   │   │   ├── ACPTransport.swift
│   │   │   ├── ACPStreamParser.swift
│   │   │   └── ACPPermissionHandler.swift
│   │   ├── Headless/
│   │   │   ├── HeadlessGrokClient.swift
│   │   │   ├── HeadlessTransport.swift
│   │   │   └── StreamingJSONParser.swift
│   │   ├── Session/
│   │   │   ├── SessionTransport.swift
│   │   │   ├── SessionCoordinator.swift
│   │   │   └── SessionRuntime.swift
│   │   └── Agent/
│   │       ├── AgentStore.swift
│   │       ├── AgentFileParser.swift
│   │       └── AgentValidator.swift
│   ├── Features/
│   │   ├── Chat/
│   │   │   ├── ChatView.swift
│   │   │   ├── ChatViewModel.swift
│   │   │   ├── MessageListView.swift
│   │   │   ├── MessageBubbleView.swift
│   │   │   └── ChatInputView.swift
│   │   ├── ActivityPanel/
│   │   │   ├── ActivityPanelView.swift
│   │   │   ├── ToolCallLogView.swift
│   │   │   ├── ThinkingStreamView.swift
│   │   │   └── PlanChecklistView.swift
│   │   ├── Sessions/
│   │   │   ├── SessionListView.swift
│   │   │   └── SessionRowView.swift
│   │   ├── Agents/
│   │   │   ├── AgentsGridView.swift
│   │   │   ├── AgentCardView.swift
│   │   │   ├── AgentEditorView.swift
│   │   │   └── AgentsViewModel.swift
│   │   ├── Settings/
│   │   │   ├── SettingsView.swift
│   │   │   └── SettingsViewModel.swift
│   │   └── Onboarding/
│   │       ├── OnboardingView.swift
│   │       └── OnboardingStepViews.swift
│   ├── UI/
│   │   ├── Shell/
│   │   │   ├── MainWindowView.swift
│   │   │   ├── SidebarView.swift
│   │   │   └── ContentRouterView.swift
│   │   ├── Components/
│   │   │   ├── FolderPickerField.swift
│   │   │   ├── AgentPicker.swift
│   │   │   ├── StatusBanner.swift
│   │   │   └── MarkdownText.swift
│   │   └── Theme/
│   │       ├── AppColors.swift
│   │       └── AppTypography.swift
│   └── Resources/
│       ├── Assets.xcassets
│       └── Info.plist
└── GrokAgentManagerTests/
    ├── GrokPathResolverTests.swift
    ├── StreamingJSONParserTests.swift
    ├── ACPMessageTests.swift
    ├── AgentFileParserTests.swift
    └── AgentValidatorTests.swift
```

---

## ACP Message Shapes (reference for implementer)

### Request envelope
```json
{"jsonrpc":"2.0","id":1,"method":"session/new","params":{"cwd":"/path","mcpServers":[],"_meta":{"agentProfile":"my-agent"}}}
```

### `session/update` notification
```json
{
  "jsonrpc": "2.0",
  "method": "session/update",
  "params": {
    "sessionId": "uuid",
    "update": {
      "sessionUpdate": "tool_call",
      "tool": "Read",
      "title": "Reading file",
      "status": "pending",
      "arguments": {}
    }
  }
}
```

### Prompt response (turn end)
```json
{"jsonrpc":"2.0","id":1,"result":{"stopReason":"end_turn"}}
```

Implementer should capture real stdout fixtures during Phase 5 integration tests against live `grok agent stdio`.