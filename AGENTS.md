# AGENTS.md

Guidance for AI coding agents working in this repository.

## What this is

Native macOS app (Swift + SwiftUI) that wraps the [Grok Build CLI](https://x.ai/cli). Chat with agents, monitor tool/thinking/plan activity, and manage agent profiles. **The app never calls xAI APIs directly** — all intelligence flows through locally spawned `grok` child processes over stdio.

- macOS 14+, Xcode 15+, Swift 5.9+
- Non-sandboxed (spawns `grok`, reads/writes `~/.grok/`)
- Xcode project generated from `project.yml` via [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- SPM dependency: **Yams** (agent frontmatter YAML)

## Build & test

```sh
# Build
xcodebuild -project GrokAgentManager.xcodeproj -scheme GrokAgentManager \
  -destination 'platform=macOS' build

# Full test suite
xcodebuild -project GrokAgentManager.xcodeproj -scheme GrokAgentManager \
  -destination 'platform=macOS' test

# Single test class
xcodebuild ... test -only-testing:GrokAgentManagerTests/ACPClientTests

# Regenerate Xcode project after adding/removing source files
xcodegen generate
```

Baseline: **188/188 tests pass** (see `docs/progress/build-progress.md`).

## Architecture — the pieces that span files

**Three layers, one integration seam.**

1. **UI shell** — SwiftUI views bound to `@Observable` view models (`@MainActor` where UI-bound).
2. **Domain + persistence** — SwiftData (`ChatSession`, `ChatMessage`, `ToolCallEvent`, `PlanEntry`) in `~/Library/Application Support/GrokAgentManager/`; agent profiles as `~/.grok/agents/*.md`.
3. **Grok integration** — `GrokProcessRunner` (one-shot commands), `ACPClient` (JSON-RPC stdio), `HeadlessGrokClient` (streaming-json fallback).

**`SessionTransport` abstracts ACP vs headless.** `SessionCoordinator` owns the active transport, fans `StreamEvent`s to SwiftData and view models, and tears down the previous child `Process` when switching sessions. Only **one active `GrokSessionRuntime` at a time**.

**Grok binary path is always explicit.** `GrokPathResolver` resolves the configured path — never assume bare `grok` on PATH (GUI apps lack shell PATH). Settings stores the user-configured path.

**Dual persistence for sessions.** SwiftData mirrors streamed content for fast UI render; grok stores authoritative session state under `~/.grok/sessions/`. Resume uses ACP `session/load` with the stored `grokSessionId`.

**Agent inventory is read-only from grok.** `GrokInspectService` runs `grok inspect --json`; `AgentStore` CRUDs `~/.grok/agents/*.md` with Yams frontmatter parsing.

## Critical invariants

1. **No direct xAI HTTP calls** from the app target.
2. **Child process crashes are recoverable** — surface as `SessionRuntimeState.error`, never `fatalError`.
3. **Integration layer stays transport-agnostic** — new transports implement `SessionTransport`, don't fork `SessionCoordinator`.
4. **Grok path always via `GrokPathResolver`** — detection order documented in requirements.
5. **No credential storage** — auth is `~/.grok/auth.json` + `grok login` subprocess; no API key UI.

## Project conventions

- **State:** `@Observable` (Observation framework), not TCA/Combine. Complex session state lives in `SessionCoordinator`.
- **Concurrency:** `actor` for subprocess I/O (`GrokProcessRunner`, `ACPClient`, `GrokAuthService`); `@MainActor` on view models and `SessionStore`.
- **Tests:** XCTest with fixture-based parsing tests (ACP messages, streaming JSON, agent files). Prefer unit tests over UI tests.
- **File ownership:** Each source file has one owning implementation phase — see `docs/architecture/component-design.md`. Don't cross-edit files across phase boundaries without reason.
- **Scope discipline:** Only modify code required by the task. Match existing naming, types, and import style.

## Before merging a change

1. `xcodebuild … test` passes locally.
2. If you added/removed Swift source files, run `xcodegen generate` and commit any `project.pbxproj` changes.
3. No direct xAI API calls, no credential storage, no sandbox entitlements.
4. Read `docs/architecture/decisions.md` before reversing any ADR.
5. Grok child process failures must remain recoverable (no `fatalError` on transport errors).

## Where to read next

- `README.md` — setup, signing, first-launch onboarding
- `docs/architecture/overview.md` — system diagram, invariants
- `docs/architecture/component-design.md` — per-file ownership and interfaces
- `docs/architecture/decisions.md` — ADRs (SwiftUI+@Observable, SwiftData, ACP client, headless fallback)
- `docs/architecture/implementation-plan.md` — phased build history
- `docs/requirements/` — product requirements (chat, agents, auth, UI/UX)
- `docs/progress/build-progress.md` — phase completion log and verification status