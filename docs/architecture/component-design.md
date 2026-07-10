# Component Design

Mode: PM · Topology: modular monolith (SPM packages + app)

Design rule: **two `/build-orchestrator` workers must never need the same file.** Packages expose small public surfaces; app owns UI only.

---

## Dependency Graph

```
GrokAgentManager (app)
    ├── GrokDomain
    ├── GrokBridge        → GrokDomain
    ├── GrokStorage       → GrokDomain
    └── GrokAgentFiles    → GrokDomain
         └── (Yams)

GrokBridge must not import GrokStorage or GrokAgentFiles.
GrokStorage must not import GrokBridge.
UI may import all packages; packages must not import UI.
```

---

## 1. `GrokDomain`

**Responsibility:** Pure domain types and rules with zero I/O.

**Location:** `Packages/GrokDomain/`

**Public surface:**

- Models: `Session`, `Message`, `ToolCallRecord`, `PlanSnapshot`, `AgentProfile`, `AppSettings`, enums  
- `StreamEvent` — transport-agnostic UI events  
- `SessionStateMachine` — valid transitions (`draft`→`streaming`→`idle`, etc.)  
- Validators: `AgentNameValidator`, `SessionTitleValidator`  
- Errors: `DomainError` (validation only)

**Dependencies:** None (Foundation only).

**Ownership:** Domain package files only; no Process, no SwiftUI.

---

## 2. `GrokBridge`

**Responsibility:** Thin integration with the local `grok` binary — process lifecycle, ACP, fallback streaming, auth check, inspect.

**Location:** `Packages/GrokBridge/`

### 2.1 `GrokBinaryResolver`

- Detection order per requirements (settings path → `~/.grok/bin/grok` → `/usr/local/bin/grok` → `/opt/homebrew/bin/grok` → login shell `which`).  
- `validate(path) async throws -> GrokVersion` via `grok --version`.

### 2.2 `ProcessRunner`

- Spawns `Process` with explicit executable URL (never rely on PATH alone).  
- Provides `AsyncThrowingStream<ProcessEvent, Error>` for stdout/stderr lines.  
- stdin writer actor.  
- Termination handling; kill on cancel.

### 2.3 `ACPClient`

- Long-lived `grok agent stdio` (+ flags: cwd, always-approve, model as applicable).  
- JSON-RPC 2.0: requests with id; notifications without.  
- Methods used in v1:
  - `initialize`
  - `session/new` (params: `cwd`, `_meta.agentProfile?`, …)
  - `session/prompt` (user content blocks)
- Handles `session/update` notifications → `StreamEvent`.  
- Maps tool approval: when auto-approve off, surface permission requests if grok emits them (wire-compatible extension point).

### 2.4 `StreamingJSONFallbackClient`

- One-shot or sequential: `grok -p "…" --output-format streaming-json --cwd … --agent …`.  
- Parses NDJSON events → same `StreamEvent` stream.  
- Used when ACP fails or preference disables ACP.

### 2.5 `SessionRuntime` (facade)

**This is the main API the app uses for chat.**

```swift
public protocol SessionRuntimeProtocol: AnyObject {
    var events: AsyncStream<StreamEvent> { get }
    var isBusy: Bool { get }

    func start(config: SessionLaunchConfig) async throws
    func send(prompt: String) async throws
    func stop() async
    func restart(config: SessionLaunchConfig) async throws
}

public struct SessionLaunchConfig: Sendable {
    public var grokPath: String
    public var cwd: String
    public var agentName: String?
    public var model: String?
    public var autoApproveTools: Bool
    public var preferACP: Bool
}
```

**Rules:**

- At most one active runtime process globally (enforced by app-level `AppSessionCoordinator`).  
- On ACP init failure with `preferACP == true`, automatically try fallback once and emit a non-fatal warning event.

### 2.6 `AuthService`

```swift
public protocol AuthServiceProtocol {
    func check() async -> AuthSnapshot
    func login() async throws   // runs `grok login`
    func logout() async throws  // runs `grok logout`
}
```

### 2.7 `InspectClient`

```swift
public protocol InspectClientProtocol {
    func inspect(cwd: String?) async throws -> GrokInspectSnapshot
}
// GrokInspectSnapshot: agents, models, auth hints as available from JSON
```

**Dependencies:** `GrokDomain`, Foundation.

---

## 3. `GrokStorage`

**Responsibility:** Persist sessions and expose preferences.

**Location:** `Packages/GrokStorage/`

### 3.1 `SessionStore`

```swift
public protocol SessionStoreProtocol {
    func list() async throws -> [SessionSummary]
    func load(id: UUID) async throws -> Session
    func save(_ session: Session) async throws
    func delete(id: UUID) async throws
    func rename(id: UUID, title: String) async throws
}
```

- Paths under `~/Library/Application Support/GrokAgentManager/sessions/`.  
- Atomic writes; index maintenance.

### 3.2 `PreferencesStore`

```swift
public protocol PreferencesStoreProtocol {
    var settings: AppSettings { get set }
    func bindable stream or publisher optional
}
```

- Backed by `UserDefaults`.

### 3.3 `DebugLogWriter` (optional)

- When `debugLogging`, append grok stderr/stdout to `logs/`.

**Dependencies:** `GrokDomain`, Foundation.

---

## 4. `GrokAgentFiles`

**Responsibility:** User agent markdown CRUD + merge with inspect inventory.

**Location:** `Packages/GrokAgentFiles/`

```swift
public protocol AgentRepositoryProtocol {
    func listMerged(inspect: GrokInspectSnapshot?, projectCwd: String?) async throws -> [AgentProfile]
    func loadUserAgent(name: String) async throws -> AgentProfile
    func saveUserAgent(_ profile: AgentProfile) async throws
    func deleteUserAgent(name: String) async throws
    func duplicateUserAgent(name: String, newName: String) async throws -> AgentProfile
}
```

- Uses Yams for frontmatter.  
- Write path only under `~/.grok/agents/`.  
- Preserve unknown frontmatter keys on round-trip.

**Dependencies:** `GrokDomain`, Yams, Foundation.

---

## 5. App target — `GrokAgentManager`

**Responsibility:** SwiftUI shell, navigation, view models, composition root, user interaction.

**Location:** `Apps/GrokAgentManager/` (or `GrokAgentManager/` at repo root — see implementation-plan file tree)

### 5.1 Composition root

`AppEnvironment` / `AppServices` constructed at launch:

- Builds `GrokBinaryResolver`, `AuthService`, `InspectClient`, `SessionRuntime`, `SessionStore`, `PreferencesStore`, `AgentRepository`.  
- Injected via SwiftUI `Environment` or a single `@Observable` `AppModel`.

### 5.2 Coordinators / models

| Type | Role |
|------|------|
| `AppModel` | Auth status, settings, selected sidebar destination, global banners |
| `SessionListModel` | Load/index sessions, create/delete/rename |
| `ChatSessionModel` | Active session UI state, send/stop, bind to `SessionRuntime` + persist |
| `ActivityPanelModel` | Tool/thought/plan derived from events |
| `AgentsModel` | Inventory list, filter, CRUD navigation |
| `AgentEditorModel` | Form validation + save |
| `SettingsModel` | Path test, login/logout, toggles |
| `SetupWizardModel` | First-run steps |

### 5.3 Views (screens)

| View | Notes |
|------|-------|
| `RootView` | `NavigationSplitView` — sidebar + detail; right panel as third column or trailing `HSplit` |
| `SidebarView` | Sessions / Agents / Settings destinations + session list |
| `ChatView` | Transcript + floating composer + context bar |
| `ActivityPanelView` | Tools, thinking, plan |
| `AgentsGridView` | Cards |
| `AgentEditorView` | Form + markdown body |
| `SettingsView` | Grouped form |
| `SetupWizardView` | Sheet or full-window first run |
| `BannerView` / `ToastOverlay` | Auth and runtime errors |

### 5.4 UI process rules

- Send disabled while `streaming` or whitespace-only.  
- Lazy start runtime on first send for resumed sessions.  
- Switching selected session: `stop()` previous runtime, load other, clear panel.  
- Markdown render assistant messages; monospaced for tool details.

**Dependencies:** All packages; SwiftUI; AppKit only for `NSOpenPanel` folder pickers if needed.

---

## Cross-cutting patterns (PM defaults)

| Concern | Pattern |
|---------|---------|
| Concurrency | `async/await`; process I/O on background; UI updates on `MainActor` |
| Errors | Map to `UserFacingError` with recovery action (Settings, Sign in, Restart) |
| Logging | `os.Logger` subsystem `GrokAgentManager`; secrets redacted |
| Cancellation | `Task` cancel on session switch; terminate child process |
| Testing | Package unit tests with fake `Process` / fixture JSON; no UI tests required for v1 bar |

---

## Interface detail: `StreamEvent`

```swift
public enum StreamEvent: Sendable, Equatable {
    case agentMessageChunk(String)
    case agentThoughtChunk(String)
    case toolCall(ToolCallRecord)
    case toolCallUpdate(ToolCallRecord)
    case plan(PlanSnapshot)
    case turnStarted
    case turnComplete
    case permissionRequest(PermissionRequest) // when auto-approve off
    case transport(TransportKind)             // which transport bound
    case warning(String)                      // e.g. fell back to streaming-json
    case failed(String)
}
```

UI and persistence depend only on this enum — never on raw ACP payloads.

---

## File ownership summary (for orchestrator)

| Owner package | May edit |
|---------------|----------|
| GrokDomain | `Packages/GrokDomain/**` |
| GrokBridge | `Packages/GrokBridge/**` |
| GrokStorage | `Packages/GrokStorage/**` |
| GrokAgentFiles | `Packages/GrokAgentFiles/**` |
| App UI | `Apps/GrokAgentManager/**` |
| Scaffold | `project.yml` (XcodeGen), generated `GrokAgentManager.xcodeproj`, package shells, README |
