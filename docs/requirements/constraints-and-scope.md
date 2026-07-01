# Constraints, Preferences & Scope

## Platform Constraints

| Constraint | Detail |
|------------|--------|
| Platform | macOS native only (Swift + SwiftUI). Not a web app, not Electron. |
| Distribution | Not Mac App Store (no sandbox). Distribution method TBD for v1 — must run via local Xcode build. |
| CLI dependency | Requires Grok Build CLI (`grok`) installed locally. Minimum version TBD; target current stable (0.2.x). |
| Auth | Grok subscription OAuth only via `grok login`. No API key UI. No direct xAI API calls from app. |
| Network | App subprocess may use network (grok handles API); app itself only talks to local grok process. |
| Filesystem | Read/write `~/.grok/agents/*.md` for user agents. Read `~/.grok/auth.json` for auth status. Read project `.grok/agents/` read-only. |

## Technical Preferences (User-Stated — Not Architecture Decisions)

These are constraints from the product brief; architecture blueprint chooses implementation:

- Spawn `grok agent stdio` as child process; JSON-RPC over stdin/stdout.
- No Swift ACP SDK — write thin `ACPClient` in Swift.
- v0 fallback: `grok -p "..." --output-format streaming-json`.
- Resolve grok binary via Settings + common paths (GUI lacks shell PATH).
- Agent inventory via `grok inspect --json`.
- Session creation passes `_meta.agentProfile` for named agents.

## Build Phases (Product Priority Order)

| Phase | Deliverable | User Value |
|-------|-------------|------------|
| 1 | Chat via headless `grok -p` + streaming JSON | Prove subprocess + streaming UI |
| 2 | Upgrade to ACP stdio + right panel (tools/thinking/plan) | Full visibility; primary integration |
| 3 | Agent CRUD + `grok inspect --json` inventory | Agent management |
| 4 | Login UI, settings, error states, guided setup, session persistence | Production-ready v1 |

Phases 1–4 together meet the v1 launch bar.

## Non-Functional Requirements

| Category | Requirement |
|----------|-------------|
| Performance | First token visible within 2s of send under normal network (dominated by grok; app overhead < 100ms). UI remains responsive during streaming. |
| Reliability | grok child process crash does not crash app; recoverable error state. |
| Security | No credential storage in app; no API keys in preferences or logs. |
| Privacy | All data local; no telemetry in v1 unless user opts in (out of scope). |
| Maintainability | Thin grok integration layer isolating ACP vs fallback parsing. |
| Compatibility | macOS 14+ (assumed; confirm in architecture). Apple Silicon + Intel if Swift build targets both. |

## Explicitly Out of Scope

- Mac App Store distribution / sandbox entitlements.
- Multi-user cloud sync or collaboration.
- Direct xAI HTTP API client in the app.
- Replacing or reimplementing the Grok TUI feature-for-feature.
- Windows or Linux ports.
- API key authentication UI.
- MCP server configuration UI (managed via grok CLI/config).
- Skill authoring UI.
- Plugin marketplace.
- Embedded git UI, diff viewer, or IDE features.
- `grok dashboard` web view embedding.

## v1 Launch Checklist

- [ ] User completes guided setup (grok path, login, default folder).
- [ ] User chats with streaming assistant text in main pane.
- [ ] Tool calls, thinking, and plans visible in right panel during session.
- [ ] User creates a new agent in Agents screen.
- [ ] User starts a chat session with the created agent and receives agent-specific behavior.
- [ ] User closes app, reopens, and resumes a saved session.
- [ ] User signs out and is blocked from chat until re-authentication.

## Handoff

These requirements are ready for technical architecture. Next step: `/architecture-blueprint` (point at `docs/requirements/` or let it auto-discover).