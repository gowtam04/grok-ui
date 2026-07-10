# Phase 3 Test Review — Streaming-json event mapper & fixtures

**Reviewer:** reviewer (Phase 3 tests only)  
**Date:** 2026-07-10  
**Scope:** `StreamingJSONEventMapperTests` + `Fixtures/*.ndjson`  
**Criteria:** Phase 3 test focus in `docs/architecture/implementation-plan.md`; `api-design.md` §3 (streaming-json fallback); domain `StreamEvent` (`GrokDomain` / component-design interface detail); no implementation fix

**Reviewed files:**

| File | Absolute path |
|------|----------------|
| Mapper tests | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/StreamingJSONEventMapperTests.swift` |
| Fixture: text + end | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/Fixtures/text_end.ndjson` |
| Fixture: multi-chunk | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/Fixtures/multi_chunk_thought_text.ndjson` |
| Fixture: unknown types | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/Fixtures/unknown_types_mixed.ndjson` |
| Fixture: noise / edge | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/Fixtures/noise_and_edge.ndjson` |
| Fixture: live sample | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/Fixtures/live_sample_hi.ndjson` |

**Architecture / domain sources:**

- `docs/architecture/api-design.md` §3 (streaming-json fallback)
- `docs/architecture/implementation-plan.md` (Phase 3)
- `docs/architecture/component-design.md` §2.4 `StreamingJSONFallbackClient` + Interface detail: `StreamEvent`
- `Packages/GrokDomain/Sources/GrokDomain/Events/StreamEvent.swift` (11 cases)
- Cross-check: `docs/requirements/chat-and-sessions.md` Tier 1; ADR-003 (ACP primary / streaming-json fallback)

**Note:** `StreamingJSONEventMapper` is not implemented yet (RED). This review evaluates the test contract only.

---

## Verdict

**APPROVE-WITH-NOTES**

Phase 3 unit tests match the plan’s stated test focus (**fixture NDJSON → correct `StreamEvent` sequence**). They pin a clear, pure mapper surface (`mapLine` → optional `StreamEvent`), a live-observed grok **0.2.93** wire shape (`thought` / `text` / `end`), and forward-compatible ignore of unknown types. Fixtures are consistent with asserted sequences. No MUST-FIX blockers.

Notes cover intentional scope (no `StreamingJSONClient` / `SessionRuntime` unit tests), the thinness of api-design §3 (tests correctly become the wire-format source of truth), and a few untested parse edges.

---

## Checklist

| Requirement | Result |
|-------------|--------|
| Phase 3 test focus: fixture NDJSON → `StreamEvent` sequence | **PASS** |
| Pure mapper (no process I/O in unit tests) | **PASS** |
| Known wire types map to domain events | **PASS** (`text` / `thought` / `end`) |
| Unknown types ignored without failing the stream | **PASS** |
| Bad / blank / non-JSON lines ignored (`nil`) | **PASS** |
| Live-captured sample from grok 0.2.93 included | **PASS** (`live_sample_hi.ndjson`) |
| Maps only onto existing `StreamEvent` cases | **PASS** (no invented cases) |
| Does not emit `.turnStarted` from wire lines | **PASS** (runtime/client responsibility — aligns with api-design §4.1 `send`) |
| UI manual smoke | **DEFERRED** — plan allows manual smoke; not in this suite |
| `StreamingJSONClient` / minimal `SessionRuntime` unit tests | **OUT OF SCOPE** for this file (see notes) |
| Tests do not wrongly over-constrain implementation | **PASS** (minor notes only) |
| Phase scope: no ACP JSON-RPC mapper | **PASS** |

---

## Coverage summary

### 1. Prescribed public surface

| Symbol | Role |
|--------|------|
| `StreamingJSONEventMapper` | Pure enum namespace (no instance state) |
| `mapLine(_ line: String) -> StreamEvent?` | One stdout NDJSON line → domain event or `nil` |

**Contract locked by file header + tests:**

- Trim surrounding whitespace, then parse JSON.
- Returns `nil` for blank/whitespace, non-JSON, missing `type`, unknown `type`, or `text`/`thought` without a usable string `data`.
- Does **not** throw; one bad line must not fail the stream.
- Does **not** emit `.turnStarted`.
- `end` always → `.turnComplete` (extra fields ignored).

Aligns with component-design §2.4 (“Parses NDJSON events → same `StreamEvent` stream”) and api-design §3 (“Mapper converts known event types to `StreamEvent`”).

### 2. Wire mapping table (v1, grok 0.2.93)

api-design §3 does **not** list concrete JSON `type` names. Tests fill that gap from live observation:

| JSON `type` | → `StreamEvent` | Tests / fixtures |
|-------------|-----------------|------------------|
| `"text"` | `.agentMessageChunk(data)` | unit + `text_end`, multi-chunk, live |
| `"thought"` | `.agentThoughtChunk(data)` | unit + multi-chunk, live |
| `"end"` | `.turnComplete` | unit (incl. `MaxTokens` / minimal) + all fixtures ending in `end` |
| other (`tool_call`, `status`, …) | ignore (`nil`) | unit + `unknown_types_mixed` |

**Not produced by the mapper (correctly):**

| `StreamEvent` case | Why not |
|--------------------|---------|
| `.turnStarted` | api-design §4.1: emitted by `SessionRuntime.send` at prompt send |
| `.transport` / `.warning` | Runtime / fallback selection, not a wire line |
| `.failed` | Process exit / client errors — not a mapped NDJSON type in v1 observation |
| `.toolCall` / `.toolCallUpdate` / `.plan` / `.permissionRequest` | Not observed as streaming-json line types; unknown `type`s ignored (forward-compatible) |

### 3. Unit cases (`mapLine`)

| Area | Coverage |
|------|----------|
| `text` / `thought` happy path | Exact equality to chunk cases |
| Leading space in `data` | Preserved (`" user"`) — matches live word pieces |
| `end` with full metadata | → `turnComplete` |
| `end` stopReason variants | `EndTurn`, `MaxTokens`, minimal `{"type":"end"}` all → `turnComplete` |
| Empty-string `data` | Still emits chunk (fidelity); missing/non-string → `nil` |
| Unknown types | `tool_call`, `status`, `custom_future` → `nil` |
| Blank / whitespace | `""`, spaces, `\t\n` → `nil` |
| Invalid JSON | plain text, `{`, unterminated string → `nil` |
| Missing `type` | object with only `foo`/`data` → `nil` |
| Bad `data` shape | missing, `null`, number, object → `nil` |
| Trim line padding | leading/trailing spaces + trailing `\n` still map |
| No `.turnStarted` | text+end sequence assertion |
| Multi-chunk order | text×3+end; thought×2+text+end |
| Interleaved unknown | known events preserved in order; unknowns dropped |

### 4. Fixtures vs expected sequences

| Fixture | Lines of interest | Expected events | Match? |
|---------|-------------------|-----------------|--------|
| `text_end.ndjson` | text `hi`, end | message `"hi"`, complete | **Yes** |
| `multi_chunk_thought_text.ndjson` | 3 thought + 3 text + end | 3 thought + 3 message + complete | **Yes** |
| `unknown_types_mixed.ndjson` | thought, tool_call, text, status, end, custom | thought `"plan"`, message `"ok"`, complete | **Yes** |
| `noise_and_edge.ndjson` | blanks, invalid, incomplete text, thought, missing type, end MaxTokens | message `"a"`, thought `"b"`, complete | **Yes** |
| `live_sample_hi.ndjson` | 17 thought + text `Hi` + end (real capture) | 17 thought + 1 text + 1 complete; last is complete; joined thoughts mention greeting | **Yes** (counts 17/1/1/total 19 verified against file) |

Fixture loader: `#filePath` → sibling `Fixtures/<name>.ndjson`, split on `\n` with empty subsequences kept, `compactMap(mapLine)`. Appropriate for SPM without bundling resources.

### 5. Alignment with domain `StreamEvent`

```swift
// StreamEvent.swift — cases used by Phase 3 mapper tests
.agentMessageChunk(String)
.agentThoughtChunk(String)
.turnComplete
// explicitly excluded from mapper output:
.turnStarted
// never asserted as mapper output:
// toolCall, toolCallUpdate, plan, permissionRequest, transport, warning, failed
```

Exhaustiveness of the full 11-case enum remains Phase 1’s job (`StreamEventTests`). Phase 3 correctly exercises only the fallback wire subset.

### 6. api-design §3 alignment

| §3 concern | Test coverage |
|------------|----------------|
| stdout NDJSON objects | Yes — line-oriented mapping |
| Mapper → `StreamEvent` | Yes — mapping table + fixtures |
| Command / flags (`-p`, `--cwd`, `--agent`, …) | **No** — client concern, not mapper |
| Multi-turn = new process | **No** — client/runtime |
| Surface “limited fallback mode” warning | **No** — runtime/UI (`.warning`) |

Thin §3 is a **doc gap**, not a test defect: tests document the real wire format from grok 0.2.93, which is the right place to pin behavior until api-design is updated.

---

## Findings

### Finding 1 — Phase 3 product surface beyond the mapper is untested here

- **Severity:** SHOULD-FIX (document for implementers / orchestrator; not a rewrite of this suite)
- **Location:** implementation-plan Phase 3 vs single test file
- **Description:** Phase 3 also builds `StreamingJSONClient`, minimal `SessionRuntime` (fallback only), and Chat UI. Plan **test focus** is explicitly fixture → `StreamEvent` plus UI manual smoke. This suite correctly owns the pure mapper. Client concerns (spawn `grok -p … --output-format streaming-json`, flag assembly, line pump → mapper, process exit → `.failed`, emit `.turnStarted` / `.transport` / `.warning`) are not unit-tested.
- **Suggestion:** Implementer must still deliver client + minimal runtime + UI. Treat this suite as the **mapper contract only**. Optional later: thin client tests with injected line sequences (no real process) if desired — not required to approve Phase 3 red tests.

### Finding 2 — api-design §3 lacks a wire-type table; tests are source of truth

- **Severity:** SHOULD-FIX (docs)
- **Location:** `docs/architecture/api-design.md` §3 vs tests header mapping table
- **Description:** §3 says only “Mapper converts known event types to `StreamEvent`.” ACP §2.2 has an explicit update → `StreamEvent` table; streaming-json does not. Tests + live fixture correctly invent the v1 table from grok 0.2.93 (`thought`/`text`/`end`).
- **Suggestion:** After green, fold the tests’ mapping table into api-design §3 (and note “observed grok 0.2.93; adjust if CLI changes”). Keep domain `StreamEvent` stable.

### Finding 3 — `stopReason` is discarded; always `.turnComplete`

- **Severity:** NIT (acceptable for v1)
- **Location:** `testMapLineEndIgnoresStopReasonVariants`; `noise_and_edge` uses `MaxTokens`
- **Description:** Domain has no stop-reason associated value. Mapping every `end` to `.turnComplete` matches domain shape and avoids inventing cases. UI cannot distinguish max-tokens vs normal end via events alone.
- **Suggestion:** Keep for mapper. Optional later: client maps non-`EndTurn` stop reasons to `.warning` **in addition to** complete — only if product wants it; do not change tests without product decision.

### Finding 4 — Empty-string chunks are emitted

- **Severity:** NIT
- **Location:** `testMapLineEmptyStringDataStillEmitsChunk`
- **Description:** Empty `data` still produces `.agentMessageChunk("")` / thought equivalent. Correct for “preserve fidelity”; UI append of empty string is a no-op for display but still fires handlers.
- **Suggestion:** Implement as tested. Filter empty chunks only at UI if they prove noisy — not in mapper.

### Finding 5 — Live sample locks exact event counts

- **Severity:** NIT
- **Location:** `testFixtureLiveSampleEventCounts` (17 thoughts, 1 text, 1 complete, total 19)
- **Description:** Hard counts freeze the captured transcript. Regenerating the fixture after a model/CLI change will fail until counts update. Intentional regression lock on a real capture.
- **Suggestion:** Keep; when re-capturing, update counts and soft semantic checks together. Prefer not loosening to “≥1 thought” only — the exact fixture is the point.

### Finding 6 — Parse edges not covered

- **Severity:** NIT
- **Location:** suite gaps
- **Description:** No cases for: JSON string escapes in `data` (`\n`, `\"`, unicode); CRLF line endings; BOM; top-level non-object JSON; non-string `type`; `end` with extra unknown fields beyond those already present.
- **Suggestion:** Optional follow-up tests. Implementer should use normal `JSONSerialization`/`JSONDecoder` so escapes work without special cases. Trim already covers trailing `\n` on a single line; CRLF may leave `\r` if not trimmed — prefer trimming the whole line (as contracted) so `\r` is removed if present as whitespace, or strip `\r` explicitly if needed.

### Finding 7 — Fixture loading via `#filePath` (no SPM resources)

- **Severity:** NIT
- **Location:** `fixtureURL(named:)`; `Package.swift` test target has no `resources`
- **Description:** Fixtures load relative to the test source file. Works for local SPM / Xcode package tests; does not use `Bundle.module`.
- **Suggestion:** Keep for simplicity. If packaging ever breaks path resolution, switch to `.copy("Fixtures")` resources — not required now.

---

## Over-constraint assessment

| Constraint in tests | Over-constrained? |
|---------------------|-------------------|
| `mapLine` static API returning `StreamEvent?` | No — minimal pure surface |
| Exact wire types `text` / `thought` / `end` | No — grounded in live 0.2.93 sample |
| Unknown types → `nil` (not `.warning`/`.failed`) | No — matches ACP “unknown → ignore” spirit; keeps stream alive |
| Empty `data` still maps | Mild — explicit fidelity choice; OK |
| `end` ignores all extra fields | No — domain has no stop-reason field |
| No `.turnStarted` from mapper | No — matches SessionRuntime contract |
| Exact multi-chunk order equality | No — core streaming correctness |
| Live sample exact counts | Mild — fixture lock, not API lock |
| No real `Process` / CLI flags | Good restraint for mapper unit focus |

---

## MUST-FIX

_None._

---

## SHOULD-FIX

1. **Implementer scope beyond this suite:** Deliver `StreamingJSONClient` + minimal fallback `SessionRuntime` + Chat UI per Phase 3 plan. This suite only locks the pure mapper. Runtime must emit `.turnStarted` on send, pump stdout lines through `mapLine`, and handle process failure (`.failed`) / fallback warning separately.
2. **Update api-design §3** after implementation with the wire mapping table from the tests (and “observed on grok 0.2.93”).
3. **Optional parse hardening tests** (unicode escapes, CRLF/`\r`) if implementer does not use stock JSON parsing — only if custom parsing is introduced.

---

## NIT

1. Empty-string chunks emitted; UI may ignore.
2. All `stopReason` values → `.turnComplete` only.
3. Live sample exact counts are brittle under re-capture (by design).
4. No coverage for non-object JSON, non-string `type`, or duplicate `end` lines.
5. Fixture discovery via `#filePath` rather than package resources.

---

## Implementation guidance (for Phase 3 builder)

Implement so these tests pass without broadening mapper scope:

1. **`StreamingJSONEventMapper.mapLine`** — pure; no I/O; never throws.
2. **Trim** the line; blank → `nil`.
3. **Parse** as JSON object; failure → `nil`.
4. **Read `type` as String**; missing/non-string → `nil`.
5. **Switch:**
   - `"text"` → require string `data` → `.agentMessageChunk` (including `""`)
   - `"thought"` → require string `data` → `.agentThoughtChunk` (including `""`)
   - `"end"` → `.turnComplete` (ignore other keys)
   - default → `nil`
6. **Do not** emit `.turnStarted`, `.transport`, `.warning`, `.failed`, or tool/plan/permission from this type in v1.
7. **Place file** at `Packages/GrokBridge/Sources/GrokBridge/Fallback/StreamingJSONEventMapper.swift` (as test header documents).
8. **Client/runtime (out of these tests but Phase 3 product):** spawn per api-design §3 command pattern; split stdout by lines; `compactMap(mapLine)`; emit `.turnStarted` at send; surface process errors as `.failed`.

Do not add ACP JSON-RPC mapper tests here (Phase 4).

---

## Final

| Item | Value |
|------|--------|
| **Verdict** | **APPROVE-WITH-NOTES** |
| **MUST-FIX** | _(none)_ |
| **Report path** | `docs/progress/phase-3-test-review.md` |
