# Phase 1 Test Review — Domain models & state machine

**Reviewer:** reviewer (Phase 1 tests only)  
**Date:** 2026-07-10  
**Scope:** `Packages/GrokDomain/Tests/GrokDomainTests/*.swift`  
**Criteria:** Phase 1 in `docs/architecture/implementation-plan.md`; `data-model.md` (lifecycle, validators, entities, enums); `component-design.md` (GrokDomain surface, `StreamEvent`); no implementation fix

**Reviewed files:**

| File | Absolute path |
|------|----------------|
| Session state machine | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Tests/GrokDomainTests/SessionStateMachineTests.swift` |
| Validators | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Tests/GrokDomainTests/ValidatorTests.swift` |
| Stream events | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Tests/GrokDomainTests/StreamEventTests.swift` |
| Models / Codable | `/Users/gowtam/Projects/grok-ui/Packages/GrokDomain/Tests/GrokDomainTests/ModelCodableTests.swift` |

**Architecture sources:**

- `docs/architecture/data-model.md`
- `docs/architecture/component-design.md` (GrokDomain + Interface detail: `StreamEvent`)
- `docs/architecture/implementation-plan.md` (Phase 1)
- Cross-check: `docs/requirements/chat-and-sessions.md`, `docs/requirements/agent-management.md`

---

## Verdict

**APPROVE-WITH-NOTES**

Phase 1 tests are architecture-aligned, appropriately scoped, and suitable as the executable contract for implementers. No MUST-FIX items. Notes below refine transition edge cases and a few underspecified public types without blocking implementation.

---

## Checklist

| Requirement | Result |
|-------------|--------|
| Phase 1 test focus: illegal transitions rejected | **PASS** |
| Phase 1 test focus: agent name validation | **PASS** |
| Phase 1 test focus: enum exhaustiveness | **PASS** (enums + `StreamEvent` switch) |
| Session lifecycle coverage matches data-model / chat requirements | **PASS** (with documented matrix notes) |
| Validator rules match data-model (agent name, title) | **PASS** |
| `StreamEvent` cases match component-design | **PASS** (11 cases; uses `failed`, not data-model mapping’s informal `error`) |
| Tests do not over-constrain implementation wrongly | **PASS** (minor notes only) |
| Extra coverage beyond plan file list (`StreamEvent`, Codable) | **PASS** — appropriate for “Codable-ready” + enum exhaustiveness |

---

## Coverage summary

### 1. `SessionStateMachineTests` — transition matrix

Prescribed public surface (reasonable for pure domain):

- `SessionStateMachine.canTransition(from:to:) -> Bool`
- `SessionStateMachine.transition(from:to:) throws -> SessionStatus`
- Illegal moves throw `DomainError.invalidTransition(from:to:)`

**Legal transitions asserted:**

| From | To | Aligns with architecture? |
|------|-----|----------------------------|
| `draft` → `streaming` | Yes — matches component-design example `draft→streaming→idle` and lazy first-send (ADR-007) |
| `draft` → `active` | Yes — process ready before first prompt |
| `draft` → `archived` | Yes — discard unused draft |
| `active` → `streaming` / `idle` / `error` / `archived` | Yes |
| `streaming` → `idle` / `error` | Yes — turn complete / failure |
| `idle` → `streaming` / `error` / `archived` / `active` | Yes — multi-turn, re-attach, close |
| `error` → `streaming` / `idle` / `active` / `archived` | Yes — restart / close |

**Illegal transitions asserted:**

- `archived` is terminal (all outbound, including self)
- No return to `draft` from `active` / `streaming` / `idle` / `error`
- `draft` ↛ `idle` (no skip of first turn)
- `draft` ↛ `error` (interpretation — see notes)
- `streaming` ↛ `active` / `archived` / `draft`
- All self-transitions rejected

**Sequences:** happy path `draft→streaming→idle→streaming→idle`; `draft→active→streaming→idle`; recovery `streaming→error→idle`; archive terminality.

**Consistency:** full cartesian product of `canTransition` vs throwing `transition` — strong contract without hard-coding every illegal pair in prose.

### 2. `ValidatorTests` — data-model rules

| Rule (data-model / agent-management) | Coverage |
|--------------------------------------|----------|
| Agent name non-empty | Empty + whitespace-only rejected |
| No `/` | Path, leading slash, mid-name slash rejected |
| No leading `.` | `.hidden`, `.`, `./sneaky` rejected |
| Valid names | `my-agent`, alphanumerics, underscores, non-leading dots, single char |
| Title non-empty after trim (rename) | Empty / whitespace / tabs-newlines rejected; padded core accepted |
| Uniqueness of agent name | Correctly **not** tested here (repository / Phase 6) |

Public surface matches component-design: `AgentNameValidator`, `SessionTitleValidator`. File may still live in `SessionValidators.swift` per implementation-plan path list.

### 3. `StreamEventTests` — component-design cases

All component-design cases present and exercised:

1. `agentMessageChunk`
2. `agentThoughtChunk`
3. `toolCall`
4. `toolCallUpdate`
5. `plan`
6. `turnStarted`
7. `turnComplete`
8. `permissionRequest`
9. `transport`
10. `warning`
11. `failed`

Exhaustive `switch` (compile-time guard) + `samples.count == 11` + `Equatable` smoke. Correctly uses **`failed`**, not the informal `error(message)` row in data-model’s mapping table (component-design is the StreamEvent source of truth).

### 4. `ModelCodableTests` — entities & enums

| Area | Result |
|------|--------|
| `SessionStatus` (6) | Matches data-model |
| `MessageRole` (3) | Matches |
| `ToolCallStatus` (4) | Matches |
| `PlanItemStatus` (4, `.inProgress`) | Matches `in_progress` |
| `AgentSource` (3, `.builtIn`) | Matches |
| `AuthStatus` (4) | Matches |
| `TransportKind` (2, `.streamingJson`) | Matches |
| `Session` / `Message` / `ToolCallRecord` / `PlanSnapshot` / `AgentProfile` / `AppSettings` / `AuthSnapshot` field construction | Matches data-model columns |
| Codable round-trip | Present; **does not** pin JSON key names (good — storage keys belong to GrokStorage Phase 7) |

Implementation plan listed only state-machine + validator test files; adding StreamEvent + Codable tests is correct for Phase 1 “Codable-ready domain types” and “enum exhaustiveness.”

---

## Findings

### Finding 1 — Transition matrix edges are test-defined, not architecture-explicit

- **Severity:** SHOULD-FIX (docs / implementer awareness; not a test rewrite gate)
- **Location:** `SessionStateMachineTests.swift` (illegal: `draft→error`, `streaming→archived`; legal set overall)
- **Description:** Architecture describes statuses and example flows (`draft→streaming→idle`, error on crash, archive when closed) but does not publish a full transition table. Tests encode a complete, reasonable matrix. Two edges are interpretive:
  1. **`draft` ↛ `error`** — process spawn may fail before `active`; UI can still show errors without `SessionStatus.error`, or implementers may later want `draft→error`. Current rule is coherent with the test comment (“failures after process involved”).
  2. **`streaming` ↛ `archived`** — force-close while streaming may want a direct kill → `archived`; tests require stop/fail first (`idle`/`error` → `archived`).
- **Suggestion:** Keep matrix as Phase 1 contract. If product wants force-close-from-streaming or draft-level status=`error`, update tests and machine together. Optional: one-line table in data-model or state machine file header mirroring the tests.

### Finding 2 — `PermissionRequest` shape is prescribed only by tests

- **Severity:** SHOULD-FIX (specify lightly, do not invent extra fields)
- **Location:** `StreamEventTests.swift` (~L118–119): `PermissionRequest(id:toolName:detail:)`
- **Description:** component-design names `PermissionRequest` but does not define fields. Tests fix a minimal `(id, toolName, detail)` API. Reasonable for v1 permission UI; not contradicted by architecture.
- **Suggestion:** Implement that minimal type. Defer richer ACP payload fields until Phase 4/5 unless bridge needs them.

### Finding 3 — Misnamed self-loop test

- **Severity:** NIT
- **Location:** `SessionStateMachineTests.swift` — `testErrorCannotTransitionToArchivedViaStreamingWithoutRestart`
- **Description:** Body asserts `error` ↛ `error` (self-loop), already covered by `testSelfTransitionsAreRejected`. Name mentions archived/streaming incorrectly.
- **Suggestion:** Rename to `testErrorRejectsSelfTransition` or drop as redundant.

### Finding 4 — Agent name trim / interior whitespace underspecified

- **Severity:** NIT
- **Location:** `ValidatorTests.swift` (agent name section)
- **Description:** Whitespace-only names are rejected (good). No case for `"  my-agent  "` (trim-then-accept vs reject) or interior spaces (`"my agent"`). data-model only requires non-empty, no `/`, no leading `.`.
- **Suggestion:** Optional tests: trim-and-accept padded names **or** document “no trim, only reject empty after trim” consistently with title validator. Do not invent filesystem rules beyond architecture (e.g. forbidding spaces) without a requirements update.

### Finding 5 — Validator assertions do not pin `DomainError` case payload

- **Severity:** NIT (positive flexibility)
- **Location:** `ValidatorTests.swift` — `assertValidationError`
- **Description:** Checks `DomainError` and rejects misuse of `invalidTransition`; does not require a specific `.invalidAgentName` / `.invalidTitle` case shape. Leaves room for `DomainError` design.
- **Suggestion:** Keep as-is unless implementers want stronger message assertions later.

### Finding 6 — data-model `StreamEvent` mapping row says `error`

- **Severity:** NIT (architecture doc drift, not a test defect)
- **Location:** `docs/architecture/data-model.md` mapping table vs `component-design.md` / `StreamEventTests`
- **Description:** Mapping table uses `error(message)`; component-design and tests use `failed(String)`. Tests chose the correct source of truth.
- **Suggestion:** Align data-model table to `failed` in a later doc pass. Do **not** rename the enum case to `error` to match the table.

### Finding 7 — Codable tests assume `Equatable` + full inits

- **Severity:** NIT
- **Location:** `ModelCodableTests.swift`
- **Description:** Round-trip helper requires `Codable & Equatable`; construction tests imply public memberwise (or equivalent) inits with full field sets. Normal for domain value types; does not pin JSON keys, coding strategies for production, or default values beyond `AppSettings` “defaults shape” as explicit arguments.
- **Suggestion:** Implement types as `Equatable` value models. Prefer not adding tests that hard-code `CodingKeys` in Phase 1.

### Finding 8 — Incomplete illegal-pair documentation (mitigated)

- **Severity:** NIT
- **Location:** `SessionStateMachineTests.swift`
- **Description:** Not every illegal pair has a dedicated test name (e.g. `active→…` beyond draft/self). Mitigated by `testCanTransitionMatchesThrowingTransitionForAllPairs` plus explicit allow-list tests for legal edges.
- **Suggestion:** None required; optional snapshot of allowed adjacency list in a comment.

---

## Over-constraint assessment

| Constraint in tests | Over-constrained? |
|---------------------|-------------------|
| `canTransition` + throwing `transition` dual API | No — small pure API |
| Reject all self-transitions | No — clear default |
| `archived` terminal | No — matches “closed / persisted only” |
| Skip `active` on first send (`draft→streaming`) | No — matches lazy start |
| No JSON key names in Codable tests | Good restraint |
| `PermissionRequest` three fields | Mild — acceptable provisional surface |
| `extraFrontmatter: [String: String]` | Mild — data-model allows “or YAML map”; String map fine for v1 |
| Agent uniqueness | Correctly out of scope |

---

## MUST-FIX

_None._

---

## SHOULD-FIX

1. Treat the **transition matrix in `SessionStateMachineTests`** as the Phase 1 contract; optionally document `draft↛error` and `streaming↛archived` in architecture or code comments if product wants different force-close / spawn-failure semantics later.
2. Implement **`PermissionRequest`** with at least `id`, `toolName`, `detail` as used by `StreamEventTests` (or adjust tests only if ACP spike proves a different minimal shape — prefer keep stable for UI).
3. Rename or remove misnamed **`testErrorCannotTransitionToArchivedViaStreamingWithoutRestart`**.

---

## NIT

1. Optional agent-name trim / interior-space cases.
2. Align data-model StreamEvent mapping row `error` → `failed`.
3. Validator `DomainError` case specificity remains intentionally loose.
4. `Equatable` + full inits for models are expected, not over-specified.

---

## Implementation guidance (for Phase 1 builder)

Implement so these tests pass without broadening scope:

1. **Enums** — all cases named as in `ModelCodableTests` / data-model.
2. **Models** — field sets from data-model; `Codable` + `Equatable`; `Sendable` where natural.
3. **`StreamEvent`** — exact 11 cases from component-design; associated `PermissionRequest` type.
4. **`SessionStateMachine`** — allow-list matching tests; `DomainError.invalidTransition`.
5. **Validators** — agent name & session title rules above; throw `DomainError` (non-transition).

Do not add Phase 2+ process/bridge tests here.

---

## Final

| Item | Value |
|------|--------|
| **Verdict** | **APPROVE-WITH-NOTES** |
| **MUST-FIX** | _(none)_ |
| **Report path** | `docs/progress/phase-1-test-review.md` |
