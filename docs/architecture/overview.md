# Grok Agent Manager — Architecture Overview

Mode: PM
Budget Tier: hobby
Backend Topology: local desktop monolith (single macOS process + grok child processes)

## Vision

Grok Agent Manager is a native macOS SwiftUI application that wraps the Grok Build CLI (`grok`) and provides a developer dashboard for chatting with agents, monitoring tool activity, and managing agent profiles. The app never calls xAI APIs directly — all intelligence flows through locally spawned `grok` subprocesses communicating via stdio.

The architecture separates three concerns:

1. **UI shell** — SwiftUI views bound to `@Observable` view models.
2. **Domain + persistence** — SwiftData models for sessions/messages; file I/O for agent profiles.
3. **Grok integration layer** — thin adapters (`ACPClient`, `HeadlessGrokClient`) over `Process` stdio.

## Requirements Reference

- `docs/requirements/overview.md`
- `docs/requirements/chat-and-sessions.md`
- `docs/requirements/agent-management.md`
- `docs/requirements/authentication-and-settings.md`
- `docs/requirements/ui-ux.md`
- `docs/requirements/constraints-and-scope.md`

## Tech Stack

| Layer | Choice | Rationale |
|-------|--------|-----------|
| Language | Swift 5.9+ | Native macOS, first-class SwiftUI |
| UI | SwiftUI (macOS 14+) | Requirements specify native macOS, dark-mode-first |
| State | `@Observable` (Observation framework) | PM-mode default; lightweight, no TCA boilerplate |
| Persistence | SwiftData | User chose SwiftData; fits session/message relationships |
| Preferences | `@AppStorage` / `UserDefaults` | Settings (grok path, defaults, flags) |
| Subprocess | `Foundation.Process` + pipes | Spawn `grok agent stdio` and one-shot commands |
| JSON | `Codable` + `JSONDecoder` | Parse ACP JSON-RPC, `grok inspect --json`, streaming-json |
| Markdown | Attributed string / lightweight renderer | Chat message rendering (avoid heavy WebView in v1) |
| YAML | Yams (SPM) | Parse/write agent frontmatter |
| Tests | XCTest | Unit tests on parsers, ACP client, path resolver |

No cloud services, no backend server, no third-party analytics in v1.

## High-Level System Diagram

```
┌─────────────────────────────────────────────────────────────────────────┐
│                     GrokAgentManager.app (SwiftUI)                    │
│                                                                         │
│  ┌──────────────┐  ┌─────────────────┐  ┌──────────────────────────┐   │
│  │  UI Layer    │  │  View Models    │  │  Domain Services         │   │
│  │  MainWindow  │──│  ChatVM         │──│  SessionCoordinator        │   │
│  │  Sidebar     │  │  AgentsVM       │  │  AgentStore                │   │
│  │  ChatView    │  │  SettingsVM     │  │  GrokAuthService           │   │
│  │  ActivityPanel│  │  OnboardingVM   │  │  GrokInspectService        │   │
│  └──────────────┘  └─────────────────┘  └───────────┬──────────────┘   │
│                                                       │                  │
│  ┌────────────────────────────────────────────────────┴──────────────┐   │
│  │                    Grok Integration Layer                        │   │
│  │  ┌─────────────────┐  ┌──────────────────┐  ┌───────────────┐ │   │
│  │  │ ACPClient       │  │ HeadlessGrokClient│  │ GrokProcess   │ │   │
│  │  │ (JSON-RPC stdio)│  │ (streaming-json)  │  │ Runner        │ │   │
│  │  └────────┬────────┘  └────────┬─────────┘  └───────┬───────┘ │   │
│  └───────────┼────────────────────┼────────────────────┼─────────┘   │
│              │                    │                    │               │
│  ┌───────────┴────────────────────┴────────────────────┴─────────┐     │
│  │  SwiftData (~/Library/Application Support/GrokAgentManager/)   │     │
│  │  Sessions · Messages · ToolEvents · PlanEntries                │     │
│  └───────────────────────────────────────────────────────────────┘     │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ stdin/stdout (JSON-RPC or streaming-json)
                                ▼
                    ┌───────────────────────┐
                    │  grok (child process)  │
                    │  agent stdio | -p ...  │
                    └───────────┬───────────┘
                                │
              ┌─────────────────┼─────────────────┐
              ▼                 ▼                 ▼
      ~/.grok/auth.json   ~/.grok/agents/   ~/.grok/sessions/
```

### Runtime Model

- **One active `GrokSessionRuntime` at a time** — switching sidebar sessions tears down the previous child `Process`.
- **ACP primary, headless fallback** — `SessionCoordinator` selects transport based on `AppSettings.useACP` and init success.
- **Dual persistence** — SwiftData stores app-facing history and metadata; grok stores authoritative session state under `~/.grok/sessions/`. Resume uses ACP `session/load` with the grok `sessionId`.

## Document Map

| File | Contents |
|------|----------|
| `data-model.md` | SwiftData entities, enums, relationships |
| `component-design.md` | Modules, interfaces, file ownership |
| `implementation-plan.md` | Phased build plan with dependencies |
| `decisions.md` | ADRs for key choices |
| `deployment.md` | Local build, entitlements, cost ($0) |

## Key Architectural Invariants

1. **No direct xAI HTTP calls** from the app target.
2. **Grok binary path is always explicit** — resolved via `GrokPathResolver`, never bare `grok` on PATH.
3. **Integration layer is transport-agnostic** — `SessionTransport` protocol abstracts ACP vs headless.
4. **File ownership is strict** — each source file has one owning phase; no cross-phase edits to the same file.
5. **Child process isolation** — grok crashes surface as recoverable `SessionRuntimeState.error`, never `fatalError`.