# Decisions (ADRs)

Mode: PM · Budget: hobby/prototype · Topology: modular monolith

---

## ADR-001: Modular monolith with local SPM packages

**Context:** Greenfield macOS app with distinct domains (process bridge, persistence, agents, UI). `/build-orchestrator` needs clear file ownership.

**Options:**

| Option | Pros | Cons |
|--------|------|------|
| Single-target folders | Fastest scaffold | Weak boundaries; agents collide on files |
| **SPM packages + one app** | Testable units, clear deps | Slightly more Package.swift setup |
| Multi-process / XPC helper | Isolation | Overkill for v1 |

**Decision:** Single Xcode macOS app target depending on local packages `GrokDomain`, `GrokBridge`, `GrokStorage`, `GrokAgentFiles`.

**Consequences:** Implementation phases can own packages independently. App target owns only SwiftUI + composition. No microservices or XPC in v1.

---

## ADR-002: All network/auth via local `grok` binary

**Context:** Requirements forbid API keys and direct xAI calls. Auth is Grok OAuth via CLI.

**Decision:** App only spawns `grok` and reads `~/.grok/auth.json` for status. No URLSession calls to xAI.

**Consequences:** GUI must resolve binary without shell PATH. Login UX is “run CLI + wait.” Version skew with grok is a real risk — pin compatibility notes in Settings (show `grok --version`).

---

## ADR-003: ACP stdio primary; streaming-json fallback

**Context:** Requirements define Tier 1 (headless) and Tier 2 (ACP). v1 ships ACP as primary.

**Decision:**

- Default: `grok agent stdio` long-lived process + JSON-RPC.  
- Fallback: `grok -p "<prompt>" --output-format streaming-json` when ACP init fails or Settings “Use ACP stdio” is off.  
- Both produce the same domain `StreamEvent` enum for the UI.

**Consequences:** Thin adapter layer in `GrokBridge`. Product phases can build UI against fallback first, then swap transport.

---

## ADR-004: Custom thin Swift ACP client (no third-party ACP SDK)

**Context:** Requirements explicitly prefer a thin `ACPClient` in Swift.

**Decision:** Implement JSON-RPC 2.0 framing over newline-delimited JSON on stdin/stdout inside `GrokBridge`. Support methods/notifications needed for v1 only: `initialize`, `session/new`, `session/prompt`, `session/update` (notification), optional cancel if available.

**Consequences:** Smaller dependency surface. Must track grok ACP changes manually. Keep protocol types in one file set for easy updates.

---

## ADR-005: JSON file session persistence

**Context:** Sessions must survive relaunch. Hobby tier — avoid Core Data/SwiftData complexity.

**Decision:** Store under:

```
~/Library/Application Support/GrokAgentManager/
  preferences are UserDefaults (not here)
  sessions/
    index.json          # lightweight list metadata
    {sessionId}.json    # full session document
  logs/                 # optional debug logs when enabled
```

**Consequences:** Easy to inspect and fix. No multi-process locking beyond atomic writes. Large transcripts grow files — acceptable for v1; truncate tool results in storage if needed later.

---

## ADR-006: Resume = app history + fresh grok process

**Context:** Requirements leave resume strategy as architecture decision.

**Options:** grok `--resume` / session ID; replay N messages; app-native history only.

**Decision:** On resume:

1. Load session JSON (messages + metadata).  
2. Show full UI history.  
3. Spawn new `grok agent stdio` and `session/new` with same `cwd`, agent, model.  
4. Do **not** replay prior turns into the model in v1.  
5. Store grok session id if returned (for future v1.1 resume) but do not depend on it.

**Consequences:** Agent does not “remember” prior turns after relaunch unless user pastes context. Simple, reliable, matches app-native session scope. Document in UI with subtle session badge “History restored · new agent context” if needed (nice-to-have).

---

## ADR-007: One active child process at a time

**Context:** Requirements: one active grok process per app; switching sidebar sessions terminates/backgrounds previous.

**Decision:** `SessionRuntime` holds at most one live `GrokProcessHandle`. Switching sessions: stop current process, load other session, start on demand when user sends a message (or immediately on select if desired — prefer **lazy start on first send** for draft/idle resumes to save resources).

**Consequences:** No concurrent multi-session streaming. Simpler lifecycle and less CPU/RAM.

---

## ADR-008: Agent lock and cwd lock after first prompt

**Context:** Open questions #2 and chat business rules.

**Decision:** After first successful prompt in a session, `cwd` and `agentProfile` are immutable. UI disables controls; user starts a new session to change. Draft sessions may still edit both.

**Consequences:** Aligns with grok session semantics; avoids mid-stream context corruption.

---

## ADR-009: Agent inventory via `grok inspect --json` + filesystem for CRUD

**Context:** List sources: user, project, built-in.

**Decision:**

- **Read inventory:** `grok inspect --json` with session cwd when available.  
- **CRUD user agents:** direct filesystem R/W on `~/.grok/agents/<name>.md`.  
- **Project agents:** discover via inspect and/or `<cwd>/.grok/agents/`; read-only.  
- **Built-in:** inspect only; read-only.

**Consequences:** After save/delete, re-run inspect (or merge local file list) to refresh UI. Cache last successful inspect for offline failure UI.

---

## ADR-010: Settings in UserDefaults; secrets never in app storage

**Context:** Preferences vs credentials.

**Decision:** Store path, default cwd, model, toggles, setup-complete flag in `UserDefaults` suite `com.xai.GrokAgentManager` (or reverse-DNS chosen at scaffold). Never store tokens; only read auth presence from `~/.grok/auth.json` / CLI checks.

**Consequences:** Settings are machine-local and easy to reset. Auth remains grok-owned.

---

## ADR-011: macOS 14+, SwiftUI-only UI kit

**Context:** Open question #4 default; modern NavigationSplitView / Observation.

**Decision:** Deployment target macOS 14. Use `@Observable` view models where practical. No third-party UI frameworks. Markdown via system APIs unless rendering proves insufficient (revisit ADR).

**Consequences:** Drops older macOS. Faster UI development for hobby v1.

---

## ADR-012: Hobby deployment — local build only

**Context:** Budget tier hobby; requirements defer distribution.

**Decision:** No CI requirement for v1, no notarization pipeline in architecture. Optional future: GitHub Actions macos-14 for `xcodebuild test`. Cost target **$0/month**.

**Consequences:** Users build from Xcode. Document open steps in README during implementation (build-orchestrator phase).

---

## ADR-013: XcodeGen for the Xcode project

**Context:** Need a reproducible macOS app project that links four local SPM packages. Hand-edited `.pbxproj` merges poorly and is hard for `/build-orchestrator` agents. User has XcodeGen installed and wants it as the standard.

**Options:**

| Option | Pros | Cons |
|--------|------|------|
| Hand-made `.xcodeproj` | No extra tool | Painful merges; agents break pbxproj easily |
| Pure SPM executable | Simple for CLI | Weak fit for polished SwiftUI macOS app lifecycle |
| **XcodeGen + `project.yml`** | Declarative, regenerate anytime, agent-friendly | Requires XcodeGen on the machine |

**Decision:** **XcodeGen is required.** `project.yml` is the source of truth. Builders run `xcodegen generate` to produce `GrokAgentManager.xcodeproj`. Do not hand-edit the pbxproj.

**Consequences:** Phase 0 owns `project.yml`. README documents `xcodegen generate`. Adding new source roots or targets means editing yaml then regenerating. Local packages remain standard SPM `Package.swift` trees under `Packages/`.

---

## Adopted product open-question defaults

| # | Decision |
|---|----------|
| 1 | Show user + project + built-in agents; project/built-in read-only |
| 2 | Agent locked after first message |
| 3 | App-native sessions only (no `grok sessions list` in v1) |
| 4 | macOS 14+ |
| 5 | Subagent tool calls appear in activity log with parent/child badge |
