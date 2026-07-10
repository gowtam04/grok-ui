# Grok Agent Manager — Architecture Overview

Mode: **PM**  
Budget Tier: **hobby / prototype**  
Backend Topology: **modular monolith** (single Xcode macOS app + local Swift packages)

## Vision

Grok Agent Manager is a native macOS desktop app that replaces the Grok Build terminal TUI as the primary interface for solo developers. It wraps the locally installed `grok` CLI — never calling xAI APIs directly — and provides:

1. Streaming chat with project-folder and agent-profile context  
2. Live visibility into tool calls, thinking streams, and plans  
3. In-app agent profile CRUD over `~/.grok/agents/*.md`  
4. Local session persistence and guided setup / auth via `grok login`

## Requirements Reference

| Document | Path |
|----------|------|
| Overview & stories | `docs/requirements/overview.md` |
| Chat & sessions | `docs/requirements/chat-and-sessions.md` |
| Agent management | `docs/requirements/agent-management.md` |
| Auth & settings | `docs/requirements/authentication-and-settings.md` |
| UI/UX vision | `docs/requirements/ui-ux.md` |
| Constraints & scope | `docs/requirements/constraints-and-scope.md` |

## Tech Stack

| Layer | Choice |
|-------|--------|
| Platform | macOS 14+ (Sonoma), Apple Silicon + Intel via universal build when convenient |
| Language | Swift 5.9+ |
| UI | SwiftUI, SF Symbols, system typography (SF Pro / SF Mono) |
| App shape | Single macOS app target + local SPM packages (modular monolith) |
| Xcode project | **XcodeGen** — `project.yml` is source of truth; run `xcodegen generate` (tool preinstalled) |
| Process I/O | Foundation `Process` + async/await; actors for stdout/stderr pumps |
| Primary protocol | ACP JSON-RPC over stdio (`grok agent stdio`) |
| Fallback protocol | Headless `grok -p … --output-format streaming-json` |
| Session store | JSON files under Application Support |
| Preferences | `UserDefaults` / `@AppStorage` |
| Agent frontmatter | [Yams](https://github.com/jpsim/Yams) (SPM) |
| Chat markdown | SwiftUI `Markdown` / `AttributedString` markdown |
| Tests | XCTest (unit tests per package; app UI lightly covered) |
| Distribution (v1) | Local Xcode build only — no App Store, no paid infra |

## High-Level System Diagram

```
┌──────────────────────────────────────────────────────────────────────────┐
│                     GrokAgentManager.app (SwiftUI)                         │
│  Sidebar │ Main (Chat | Agents | Settings | Setup) │ Right Activity Panel  │
│                              │                                             │
│                    AppServices (composition root)                          │
└──────────────┬────────────────┴──────────────────┬─────────────────────────┘
               │                                   │
               ▼                                   ▼
     ┌─────────────────┐                 ┌─────────────────┐
     │  GrokStorage    │                 │ GrokAgentFiles  │
     │  SessionStore   │                 │ CRUD + inventory│
     │  Preferences    │                 │ Yams frontmatter│
     └─────────────────┘                 └────────┬────────┘
                                                  │ read/write
                                                  ▼
                                         ~/.grok/agents/*.md
               │
               ▼
     ┌─────────────────────────────────────────────────────┐
     │                    GrokBridge                         │
     │  BinaryResolver │ ProcessRunner │ AuthService         │
     │  InspectClient  │ ACPClient     │ StreamingFallback   │
     └───────────────────────────┬─────────────────────────┘
                                 │ spawn stdin/stdout
                                 ▼
                          local `grok` binary
                     (OAuth, models, ACP, tools)
                                 │
                                 ▼
                            auth.x.ai / xAI
                      (owned entirely by grok CLI)
```

**Data flow (happy path chat turn):**

1. User submits message in Chat UI.  
2. `ChatSessionController` ensures an active ACP session (or fallback).  
3. `ACPClient.session/prompt` writes JSON-RPC to grok stdin.  
4. stdout notifications (`session/update`) map to domain stream events.  
5. UI appends message chunks; right panel updates tools / thinking / plan.  
6. On turn complete, `SessionStore` persists session JSON (debounced).

## Package / Module Map

| Package | Responsibility |
|---------|----------------|
| `GrokDomain` | Pure models, session state machine, stream event types, validation — no I/O |
| `GrokBridge` | Resolve/spawn `grok`, ACP client, streaming-json fallback, auth check, inspect |
| `GrokStorage` | Session JSON persistence + preferences facade |
| `GrokAgentFiles` | User agent file CRUD, frontmatter parse/serialize, inventory merge |
| `GrokAgentManager` (app) | SwiftUI views, view models, navigation shell, composition root |

## Document Map

| File | Contents |
|------|----------|
| `data-model.md` | Entities, fields, file schemas, state machines |
| `component-design.md` | Modules, interfaces, dependencies, ownership |
| `api-design.md` | Internal service contracts + grok CLI / ACP surface |
| `implementation-plan.md` | File tree + phased build plan |
| `decisions.md` | ADRs |
| `deployment.md` | Runtime, build, cost ($0 hobby tier) |

*(PM mode: `conventions.md` and `testing-strategy.md` omitted; builders use package defaults and phase test focus.)*

## Product Phase Alignment

| Product phase (requirements) | Architecture implementation phases |
|------------------------------|-------------------------------------|
| 1 — Headless chat + streaming | Phases 0–3 |
| 2 — ACP + right panel | Phases 4–5 |
| 3 — Agent CRUD + inspect | Phase 6 |
| 4 — Auth, settings, setup, persistence polish | Phases 7–9 |

## Explicit Non-Goals (Architecture)

- Direct xAI HTTP client  
- Mac App Store / sandbox  
- Cloud sync, multi-user, multi-window concurrent sessions  
- MCP / skills authoring UIs  
- Windows/Linux  
- Embedding `grok dashboard` webview  
