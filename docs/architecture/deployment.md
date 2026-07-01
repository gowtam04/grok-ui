# Deployment & Infrastructure

Budget Tier: **hobby**

## Hosting / Runtime

| Item | Choice |
|------|--------|
| Runtime | Local macOS process — no server |
| Distribution (v1) | Xcode `⌘R` run or Archive → `.app` on developer machine |
| Minimum OS | macOS 14 Sonoma |
| Architectures | `arm64` + `x86_64` (Universal binary via Xcode standard settings) |

No cloud hosting. No containers. No edge functions.

## Database

| Store | Location | Purpose |
|-------|----------|---------|
| SwiftData | `~/Library/Application Support/GrokAgentManager/default.store` | Sessions, messages, tool events, plans |
| UserDefaults | `~/Library/Preferences/<bundle-id>.plist` | App settings |
| Grok sessions | `~/.grok/sessions/` | Authoritative grok state (read via ACP `session/load`) |
| Agent files | `~/.grok/agents/*.md` | User-created agent profiles |

No Postgres, SQLite (app-managed), Redis, or cloud DB.

## Background Jobs / Queues

None. All work is:
- Main-thread SwiftUI + `@MainActor` view models
- `actor`-isolated `ACPClient` and `GrokProcessRunner` on background concurrency
- `AsyncStream` for grok stdout lines

## Object Storage

None. Local filesystem only.

## Caching

| Cache | Strategy |
|-------|----------|
| Agent inventory | In-memory; refresh on Agents screen appear + after CRUD |
| `grok inspect` response | TTL 30s in-memory (optional, v1.1) |
| Auth state | In-memory; re-check on app foreground |

## Observability

| Item | v1 Choice |
|------|-----------|
| Logging | `os.Logger` per subsystem; optional debug file when `debugLogging` setting on |
| Crash reporting | None (hobby tier) |
| Analytics | None |
| Grok debug | Pass `--debug-file` to grok subprocess when debug setting enabled |

Log subsystems:
- `com.grokagentmanager.grok` — subprocess spawn/exit
- `com.grokagentmanager.acp` — JSON-RPC (redact no tokens — app doesn't handle tokens)
- `com.grokagentmanager.ui` — navigation errors

## Secrets Management

| Secret | Handling |
|--------|----------|
| Grok OAuth tokens | **Not in app** — `~/.grok/auth.json` managed by grok CLI |
| API keys | **Not supported** — out of scope |
| App secrets | None |

App reads `auth.json` existence only; never parses or logs token contents.

## Entitlements & Permissions

```xml
<!-- GrokAgentManager.entitlements (non-sandboxed dev build) -->
<!-- No App Sandbox -->
<!-- com.apple.security.cs.allow-unsigned-executable-memory: not needed -->
```

Required capabilities:
- **Outgoing network** — inherited by grok child process (not app directly)
- **User-selected folder access** — via `NSOpenPanel` for cwd picker (no entitlement needed for non-sandbox)
- **Full disk read for ~/.grok/** — non-sandboxed app has user-level access

**Hardened Runtime:** Disabled for local dev builds. Enable before notarized distribution.

## Environments & CI/CD

| Environment | Setup |
|-------------|-------|
| Local dev | Xcode 15+, grok CLI installed, `grok login` completed |
| CI (optional v1.1) | `xcodebuild test -scheme GrokAgentManager` on macOS runner; mock grok binary for unit tests |

No staging/production servers. "Production" = developer's signed `.app`.

## Build Commands

```bash
# Create project (Phase 1 — done by build-orchestrator)
cd /Users/gowtam/Projects/grok-ui

# Build
xcodebuild -scheme GrokAgentManager -configuration Debug build

# Test
xcodebuild -scheme GrokAgentManager -destination 'platform=macOS' test

# Run
open ~/Library/Developer/Xcode/DerivedData/.../GrokAgentManager.app
```

## Rough Monthly Cost Estimate

**$0 / month**

| Item | Cost |
|------|------|
| Cloud hosting | $0 |
| Database | $0 |
| Grok subscription | User's existing X/Grok subscription (not app infrastructure) |
| Apple Developer Program | $0 for local dev; $99/yr if signing/notarizing later |

Fits hobby tier. No revision needed.