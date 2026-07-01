# Architecture Decision Records

Budget Tier: hobby

---

## ADR-001: SwiftUI + @Observable over TCA/Combine

**Context:** Greenfield macOS app; solo developer persona; PM mode handoff to `/build-orchestrator`.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| SwiftUI + `@Observable` | Minimal boilerplate, Apple-native, fast to ship | Less structured than TCA for complex flows |
| TCA (The Composable Architecture) | Excellent testability, explicit effects | Heavy dependency, steeper learning curve |
| AppKit + MVVM | Mature macOS patterns | Conflicts with SwiftUI requirements |

**Decision:** SwiftUI with `@Observable` view models and coordinator services.

**Consequences:** Accept that complex session state lives in `SessionCoordinator` rather than a global store. Revisit TCA only if session/orchestration complexity exceeds ~500 lines in one type.

---

## ADR-002: SwiftData for session persistence

**Context:** Requirements need locally persisted, resumable sessions with message history. User selected SwiftData in architecture interview.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| SwiftData | Native ORM, relationships, queries | macOS 14+ only; migration tooling immature |
| JSON files per session | Trivial to debug | No query/index; manual relationship management |
| Grok-native only | Minimal app storage | No offline chat history in app UI without grok running |

**Decision:** SwiftData in `~/Library/Application Support/GrokAgentManager/default.store`.

**Consequences:** Store `grokSessionId` on `ChatSession` for ACP `session/load`. Mirror streamed content into SwiftData for fast UI render; grok remains source of truth for tool rewind/compaction.

---

## ADR-003: Resume via ACP `session/load`

**Context:** Requirements need session resume after relaunch. User selected `session/load` over replay.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| `session/load` | Official grok path; preserves tool state, plan, rewind | Requires grok session files intact |
| Replay history | Works if grok files deleted | Expensive; loses tool/plan state |
| Hybrid | Resilient | More code paths |

**Decision:** Primary resume via `session/load` using stored `grokSessionId`. On load failure, show error with "Start fresh session" — no silent replay in v1.

**Consequences:** App must capture and persist `sessionId` from `session/new` or `session/load` response. Deleting `~/.grok/sessions/` breaks resume (expected).

---

## ADR-004: Custom ACPClient over Swift ACP SDK

**Context:** Requirements explicitly state "no Swift SDK — write a thin ACPClient." No official Swift ACP package in grok docs.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| Custom `ACPClient` | Full control; matches grok JSON-RPC quirks | Must maintain protocol parsing |
| Kotlin/Java bridge | Reuse kotlin-sdk | Absurd for macOS Swift app |
| Shell out to Node/Python SDK | Faster prototype | Extra runtime dependency |

**Decision:** Custom `ACPClient` using `Process` + `FileHandle` line reader + `Codable` message types.

**Consequences:** Unit-test message serialization/parsing against fixtures from grok docs. Permission handling implemented incrementally when auto-approve is off.

---

## ADR-005: Headless streaming-json as fallback transport

**Context:** Product build order starts with `grok -p` + streaming-json; ACP is target. ACP init may fail on older grok versions.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| ACP only | Simpler codebase | Blocks v1 if ACP regresses |
| Headless only | Simpler | No tool/thinking/plan panel data |
| Dual transport behind protocol | Meets build order + resilience | Two parsers to maintain |

**Decision:** `SessionTransport` protocol with `ACPTransport` (primary) and `HeadlessTransport` (fallback). Settings toggle `useACP` defaults to `true`.

**Consequences:** Activity panel shows limited data in headless mode (thought chunks from streaming-json `type: "thought"`; no structured tool_call events). UI shows "Limited mode" badge when on fallback.

---

## ADR-006: Agent files on disk, inventory via grok inspect

**Context:** Agents live as `~/.grok/agents/*.md`. Requirements use `grok inspect --json` as authoritative inventory.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| File-only (scan directory) | No subprocess | Misses built-in/plugin agents |
| inspect-only | Complete inventory | Read-only for built-ins; subprocess cost |
| Both (inspect + file write) | CRUD + complete list | Two sources to reconcile |

**Decision:** **Write** user agents directly to `~/.grok/agents/<name>.md`. **Read** full inventory via `GrokInspectService` (`grok inspect --json`, parse `agents` array). After CRUD, re-run inspect to refresh.

**Consequences:** `AgentStore` does not maintain its own agent index file. Project-scoped agents appear when inspect runs with session `cwd`.

---

## ADR-007: Non-sandboxed local distribution

**Context:** Requirements exclude Mac App Store. Budget is hobby ($0). User undecided on DMG.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| Unsigned local Xcode run | Zero friction for developer | Gatekeeper warnings if copied |
| Developer ID signed + notarized DMG | Shareable | Requires Apple dev account ($99/yr) |
| Homebrew cask | Easy updates | Packaging overhead |

**Decision:** v1 targets **unsigned local Xcode build**. Architecture leaves `CODE_SIGN_IDENTITY` optional; no sandbox entitlements.

**Consequences:** App can spawn subprocesses, read `~/.grok/`, write agent files without entitlement workarounds. Hardened Runtime disabled for dev builds.

---

## ADR-008: Auto-approve via grok CLI flag

**Context:** Default tool behavior should match grok CLI (auto-approve on). Setting allows requiring approval.

**Options:**
| Option | Pros | Cons |
|--------|------|------|
| `--always-approve` on `grok agent stdio` spawn | Simple; matches grok | Global per process |
| ACP permission UI only | Fine-grained | Complex; must handle permission RPCs |
| Both | Flexible | Two code paths |

**Decision:** Pass `--always-approve` to `grok agent stdio` when `AppSettings.autoApproveTools == true` (default). When false, omit flag and implement `ACPPermissionHandler` to respond to grok permission requests (Phase 6).

**Consequences:** Permission UI is v1 scope only when user disables auto-approve. Default path requires no permission handling.