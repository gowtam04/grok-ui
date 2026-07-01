# Grok Agent Manager

Native macOS app (Swift + SwiftUI) that wraps the [Grok Build CLI](https://x.ai/cli) and provides a dashboard for chatting with agents and managing agent profiles.

## Status

Phase 1 complete — runnable app shell with sidebar navigation and placeholder views. See `docs/progress/build-progress.md`.

## Requirements

- macOS 14+
- Xcode 15+
- Grok CLI installed (`grok login` for chat features in later phases)

## Build & Run

```bash
cd /Users/gowtam/Projects/grok-ui

# Build
xcodebuild -project GrokAgentManager.xcodeproj -scheme GrokAgentManager -destination 'platform=macOS' build

# Test
xcodebuild -project GrokAgentManager.xcodeproj -scheme GrokAgentManager -destination 'platform=macOS' test
```

Or open `GrokAgentManager.xcodeproj` in Xcode and press ⌘R.

## Code Signing

The project uses automatic signing with an empty development team by default. For local development:

1. Open the project in Xcode.
2. Select the **GrokAgentManager** target → **Signing & Capabilities**.
3. Choose your **Team** (Personal Team works for local runs).

The app is **non-sandboxed** (`ENABLE_APP_SANDBOX = NO`) so it can spawn `grok` child processes and read `~/.grok/`. Hardened Runtime is disabled for local dev builds; enable before notarized distribution.

## Docs

- [`docs/requirements/`](docs/requirements/) — product requirements (PRD)
- [`docs/architecture/`](docs/architecture/) — technical design and implementation plan

## Next step

Run `/build-orchestrator phase 2` for Grok path resolution and settings foundation.