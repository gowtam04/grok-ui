# Phase 1 Implementation Review — Domain models & state machine

**Reviewer:** reviewer (Phase 1 implementation)  
**Date:** 2026-07-10  
**Scope:** `Packages/GrokDomain/Sources/GrokDomain/**`, tests under `Packages/GrokDomain/Tests/GrokDomainTests/**`  
**Criteria:** Correctness of transition matrix vs tests/architecture; validators vs rules; models vs data-model; `StreamEvent` vs component-design; pure domain (no I/O); security/edge cases; maintainability  
**Architecture sources:** `docs/architecture/data-model.md`, `docs/architecture/component-design.md` (GrokDomain + StreamEvent), Phase 1 in `docs/architecture/implementation-plan.md`  
**Do not fix code** — findings only

**Reviewed production files:**

| Area | Absolute path |
|------|----------------|
| Enums | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/Enums.swift` |
| Session | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/Session.swift` |
| Message | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/Message.swift` |
| ToolCallRecord | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/ToolCallRecord.swift` |
| PlanSnapshot / PlanItem | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/PlanSnapshot.swift` |
| AgentProfile | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/AgentProfile.swift` |
| AppSettings | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/AppSettings.swift` |
| AuthSnapshot | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/AuthSnapshot.swift` |
| PermissionRequest | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Models/PermissionRequest.swift` |
| StreamEvent | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Events/StreamEvent.swift` |
| SessionStateMachine | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/State/SessionStateMachine.swift` |
| AgentNameValidator | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Validation/AgentNameValidator.swift` |
| SessionTitleValidator | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Validation/SessionValidators.swift` |
| DomainError | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Errors/DomainError.swift` |
| Placeholder (compat) | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/GrokDomainPlaceholder.swift` |
| Package | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Package.swift` |

**Test contract (cross-check):** `SessionStateMachineTests`, `ValidatorTests`, `StreamEventTests`, `ModelCodableTests`  
**Regression signal (external):** Phase 1 regression reported **80 tests, 0 failures** + app build green (`docs/progress/phase-1-regression.md`).

---

## Verdict

**APPROVE-WITH-NOTES**

Phase 1 delivers a complete, architecture-aligned pure domain layer: models match data-model fields, `StreamEvent` matches component-design, the state-machine matrix matches the Phase 1 test contract (and documents that matrix in-source), and validators implement the documented agent-name / session-title rules. No MUST-FIX blockers. Notes cover a trim-inconsistency in agent-name leading-dot checks and a few maintainability nits.

---

## Checklist

| Requirement | Result |
|-------------|--------|
| Transition matrix matches tests | **PASS** |
| Transition matrix reasonable vs architecture lifecycle | **PASS** (test-defined edges; documented in machine header) |
| Validators match data-model rules (agent name, title) | **PASS** with SHOULD-FIX edge (trim + leading `.`) |
| Models match data-model fields | **PASS** |
| Enums match data-model cases / string tags | **PASS** (`PlanItemStatus.in_progress` raw value correct) |
| `StreamEvent` matches component-design | **PASS** (11 cases; `failed` not informal `error`) |
| Pure domain: no Process / SwiftUI / package I/O deps | **PASS** (Foundation only; `Package.swift` has zero deps) |
| `DomainError` covers validation + illegal transitions | **PASS** |
| Security / path-ish agent names | **PASS** for `/` and leading `.` on unpadded input; see SHOULD-FIX |
| Maintainability | **PASS** (clear layout, matrix table, small APIs) |
| Public surface vs component-design | **PASS** (+ `PermissionRequest` required by StreamEvent) |

---

## Detailed review

### 1. Transition matrix (`SessionStateMachine`)

Documented and implemented adjacency:

| from \ to | draft | active | streaming | idle | error | archived |
|-----------|-------|--------|-----------|------|-------|----------|
| draft | ✗ | ✓ | ✓ | ✗ | ✗ | ✓ |
| active | ✗ | ✗ | ✓ | ✓ | ✓ | ✓ |
| streaming | ✗ | ✗ | ✗ | ✓ | ✓ | ✗ |
| idle | ✗ | ✓ | ✓ | ✗ | ✓ | ✓ |
| error | ✗ | ✓ | ✓ | ✓ | ✗ | ✓ |
| archived | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |

- Self-transitions always illegal (`from == to` early reject).  
- `transition(from:to:)` throws `DomainError.invalidTransition` when `canTransition` is false; returns `to` when allowed.  
- Matches every legal/illegal assertion and happy-path sequence in `SessionStateMachineTests`, including full cartesian `canTransition` ↔ throwing `transition` consistency.  
- Aligns with architecture narratives: `draft→streaming→idle`, multi-turn, error recovery, archive terminal, optional `active` for process-ready-before-prompt.  
- Interpretive edges from Phase 1 test review remain intentional and encoded: **`draft` ↛ `error`**, **`streaming` ↛ `archived`**. Acceptable as Phase 1 contract; product can expand later with paired test + matrix updates.

**No findings on matrix correctness.**

---

### 2. Validators

#### `AgentNameValidator`

Rules implemented:

1. Non-empty after trim → else `invalidAgentName`  
2. Must not contain `/` → else `invalidAgentName`  
3. Must not have leading `.` → else `invalidAgentName`

Matches data-model save validation items 1 (name shape). Uniqueness / YAML frontmatter are correctly out of scope (AgentFiles Phase 6).

#### `SessionTitleValidator`

- Non-empty after trim → else `invalidSessionTitle`  
- Matches data-model rename rule; padded non-empty cores accepted (consistent with tests).

#### cwd validation

data-model: “cwd non-empty absolute path when leaving draft with intent to chat.”  
component-design public surface lists only `AgentNameValidator` and `SessionTitleValidator`. **No cwd validator in Phase 1 is expected.** Defer to UI / session create path.

---

### 3. Models vs data-model

| Entity | Fields | Notes |
|--------|--------|-------|
| `Session` | All 14 columns | `id`, `grokSessionId`, `title`, `cwd`, `agentName`, `model`, `transport`, `status`, `messages`, `toolCalls`, `thoughtText`, `plan`, `createdAt`, `updatedAt`, `hasSentFirstPrompt` |
| `Message` | All 5 | Including `isStreaming` (runtime; storage can force false later) |
| `ToolCallRecord` | All 10 | Summaries, subagent, parent id, timestamps, duration |
| `PlanSnapshot` / `PlanItem` | Match | Plan replace-whole semantics left to consumers |
| `AgentProfile` | All 11 | `extraFrontmatter: [String: String]` acceptable v1 of “or YAML map” |
| `AppSettings` | All 9 keys | Defaults applied by callers / PreferencesStore, not forced in type |
| `AuthSnapshot` | All 4 | No secrets; hint fields only |
| `PermissionRequest` | `id`, `toolName`, `detail` | Minimal; not field-specified in architecture; matches StreamEvent tests |

Enums: `SessionStatus` (6), `MessageRole` (3), `ToolCallStatus` (4), `PlanItemStatus` (4 with `in_progress`), `AgentSource` (3), `AuthStatus` (4), `TransportKind` (2). All `String`/`Codable`/`Equatable`/`Sendable`/`CaseIterable` as appropriate.

Types are `Codable` + `Equatable` + `Sendable` with public memberwise inits — matches Codable-readiness goal without hard-coding `CodingKeys` (good restraint; GrokStorage owns on-disk DTO keys/version).

---

### 4. `StreamEvent` vs component-design

```swift
// component-design Interface detail — implementation matches exactly
case agentMessageChunk(String)
case agentThoughtChunk(String)
case toolCall(ToolCallRecord)
case toolCallUpdate(ToolCallRecord)
case plan(PlanSnapshot)
case turnStarted
case turnComplete
case permissionRequest(PermissionRequest)
case transport(TransportKind)
case warning(String)
case failed(String)
```

- Uses **`failed`**, not data-model mapping table’s informal `error(message)` — correct source of truth is component-design.  
- Exhaustiveness exercised by `StreamEventTests` (11 cases + Equatable smoke).

---

### 5. Pure domain / package boundary

- `Package.swift`: library target with **no dependencies**.  
- Sources import **Foundation only** (placeholder has no imports).  
- No `Process`, file I/O, network, SwiftUI, or cross-package imports.  
- `GrokDomainPlaceholder` retained as deprecated compat alias — fine for scaffold consumers; not required long-term.

---

### 6. Security / edge cases

| Topic | Assessment |
|-------|------------|
| Agent name path separators | Rejected via `contains("/")` |
| Hidden / relative-style names (`.hidden`, `./x`, `..`) | Rejected when leading `.` is at string start |
| Padded leading-dot (`"  .hidden"`) | **Accepted today** — see SHOULD-FIX 1 |
| Session title empty / whitespace | Rejected |
| Auth secrets in domain | Not modeled (correct) |
| Illegal state transitions | Hard-rejected with typed error |
| Force-close while streaming | Not allowed directly; must go idle/error first (test contract) |

---

### 7. Maintainability

**Strengths:**

- Package layout matches implementation-plan paths (`Models/`, `Events/`, `State/`, `Validation/`, `Errors/`).  
- State machine embeds the full transition matrix as a comment — excellent implementer/reviewer affordance.  
- Dual API (`canTransition` + throwing `transition`) is small and testable.  
- Errors are closed enum, `Equatable`/`Sendable`.  
- Validators are free functions on enums — pure, side-effect free.

**Minor frictions:** noted under NIT (unused `validationFailed`, placeholder retention, no `AppSettings` factory).

---

## Findings

### Finding 1 — Agent name leading-`.` check does not use trimmed string

- **Severity:** SHOULD-FIX  
- **Location:** `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Sources/GrokDomain/Validation/AgentNameValidator.swift`  
- **Description:** Emptiness uses `trimmed`, but leading-dot uses `name.hasPrefix(".")`. Input like `"  .hidden"` is non-empty after trim and does not start with `.` on the raw string, so it **passes** validation. That weakens the documented rule “no leading `.`” and can allow hidden-style filenames if callers do not pre-trim. Slash check on raw `name` is fine (`/` cannot hide only in whitespace).  
- **Suggestion:** Apply prefix (and ideally slash) checks to `trimmed` (or trim once and validate/return the canonical name). Add a unit test for `"  .hidden"` and optionally `"  my-agent  "` (accept-after-trim policy).

### Finding 2 — Interpretive transition edges are code-defined, not architecture-tabled

- **Severity:** NIT (docs / product awareness; already accepted in test review)  
- **Location:** `SessionStateMachine.swift` matrix; illegal `draft→error`, `streaming→archived`  
- **Description:** Architecture describes statuses and sample flows but not a full table. Implementation correctly implements the Phase 1 **test contract** and documents it in-source.  
- **Suggestion:** Optional one-line cross-link in data-model lifecycle section. Change force-close / draft-error product rules only with paired test + matrix edits.

### Finding 3 — `DomainError.validationFailed` unused

- **Severity:** NIT  
- **Location:** `DomainError.swift`  
- **Description:** Specific cases cover transitions, agent name, and title; `validationFailed(String)` is spare capacity. Not harmful.  
- **Suggestion:** Keep for future generic validation, or drop if preferring a closed set of only used cases.

### Finding 4 — data-model StreamEvent mapping still says `error`

- **Severity:** NIT (architecture drift; implementation correct)  
- **Location:** `docs/architecture/data-model.md` stream mapping table  
- **Description:** Table row `error(message)` vs component-design / impl `failed(String)`.  
- **Suggestion:** Doc pass later; do **not** rename enum case to match the outdated table.

### Finding 5 — Deprecated placeholder still in module

- **Severity:** NIT  
- **Location:** `GrokDomainPlaceholder.swift`  
- **Description:** Deprecated compat surface for Phase 0 link smoke. Fine short-term.  
- **Suggestion:** Remove once app/package consumers no longer reference it.

### Finding 6 — `AppSettings` has no default factory

- **Severity:** NIT  
- **Location:** `AppSettings.swift`  
- **Description:** data-model lists defaults (`autoApproveTools: true`, etc.). Type requires explicit init args; PreferencesStore can own defaults in Phase 8.  
- **Suggestion:** Optional `AppSettings.default` / `static var defaults` when storage lands; not required for Phase 1 green.

### Finding 7 — `AgentProfile.isEditable` not derived from `source`

- **Severity:** NIT  
- **Location:** `AgentProfile.swift`  
- **Description:** data-model notes `isEditable` is `source == user`. Domain stores both independently; inconsistent pairs are representable.  
- **Suggestion:** Optional computed property later, or document that inventory layer is responsible for consistency.

### Finding 8 — Misnamed state-machine test retained from test phase

- **Severity:** NIT (tests, not production)  
- **Location:** `SessionStateMachineTests.testErrorCannotTransitionToArchivedViaStreamingWithoutRestart`  
- **Description:** Asserts `error` ↛ `error` only; name is misleading. Called out in phase-1-test-review.  
- **Suggestion:** Rename or fold into `testSelfTransitionsAreRejected`.

---

## MUST-FIX

_None._

---

## SHOULD-FIX

1. **`AgentNameValidator`:** validate leading `.` (and prefer all name rules) against the **trimmed** name so `"  .hidden"` is rejected; add a focused test.

---

## NIT

1. Document or leave as-is the test-defined matrix edges (`draft↛error`, `streaming↛archived`).  
2. Align data-model StreamEvent mapping `error` → `failed`.  
3. Unused `DomainError.validationFailed` — keep or prune.  
4. Remove `GrokDomainPlaceholder` when unused.  
5. Optional `AppSettings` defaults factory when PreferencesStore lands.  
6. Optional `isEditable` consistency with `source`.  
7. Rename misnamed self-loop test in `SessionStateMachineTests`.

---

## Over-scope / under-scope

| Item | Assessment |
|------|------------|
| Extra: `PermissionRequest`, StreamEvent/Model Codable tests | Appropriate for Phase 1 |
| Missing cwd validator | Out of component-design Phase 1 surface — OK |
| No bridge/storage/UI code in package | Correct purity |
| No JSON key pinning | Correct (storage owns documents) |

---

## Final

| Item | Value |
|------|--------|
| **Verdict** | **APPROVE-WITH-NOTES** |
| **MUST-FIX** | _(none)_ |
| **SHOULD-FIX** | Agent name leading-`.` on trimmed input |
| **Report path** | `docs/progress/phase-1-impl-review.md` |
