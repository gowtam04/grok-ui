# Phase 2 Test Review — Process runner & binary resolver

**Reviewer:** reviewer (Phase 2 tests only)  
**Date:** 2026-07-10  
**Scope:** `Packages/GrokBridge/Tests/GrokBridgeTests/*.swift`  
**Criteria:** Phase 2 in `docs/architecture/implementation-plan.md`; `component-design.md` §2.1–2.2; `api-design.md` §1; `docs/requirements/authentication-and-settings.md` (detection order / validation); no implementation fix

**Reviewed files:**

| File | Absolute path |
|------|----------------|
| Binary resolver | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/GrokBinaryResolverTests.swift` |
| Process runner | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Tests/GrokBridgeTests/ProcessRunnerTests.swift` |

**Architecture sources:**

- `docs/architecture/component-design.md` §2.1 `GrokBinaryResolver`, §2.2 `ProcessRunner`
- `docs/architecture/api-design.md` §1 (grok CLI surface / environment / errors)
- `docs/architecture/implementation-plan.md` (Phase 2)
- Cross-check: `docs/requirements/authentication-and-settings.md` (detection order + validation)

---

## Verdict

**APPROVE-WITH-NOTES**

Phase 2 tests match the stated plan focus (detection order with injected FS stubs; reject non-executable paths) and lock a clear, injectable public contract for `GrokBinaryResolver` plus a pure configuration / event surface for `ProcessRunner`. No MUST-FIX items. Notes below call out intentional gaps (spawn/IO integration, stdin writer API shape) and a few over- or under-specified edges that implementers should treat as contract or as deferred work.

---

## Checklist

| Requirement | Result |
|-------------|--------|
| Phase 2 deliverable: locate grok + run `grok --version` | **PASS** (resolver + version factories / exit interpretation) |
| Detection order unit tests with injected file-exists stubs | **PASS** |
| Reject non-executable paths | **PASS** (`validate` + resolve fall-through) |
| Settings / preferred path first when valid | **PASS** |
| `~/.grok/bin/grok` → `/usr/local/bin/grok` → `/opt/homebrew/bin/grok` | **PASS** |
| Login-shell `which` last resort (`/bin/zsh -l -c 'which grok'`) | **PASS** (factory args + resolver last-resort behavior) |
| `validate(path) → GrokVersion` via version check | **PASS** |
| Explicit executable URL (never PATH alone) | **PASS** (`ProcessConfiguration.executableURL`; version-check factory) |
| `AsyncThrowingStream<ProcessEvent, Error>` surface | **PASS** (type smoke; behavior deferred) |
| stdin writer actor / kill on cancel | **DEFERRED** — documented as integration; not unit-tested (see notes) |
| Tests do not wrongly over-constrain implementation | **PASS** (minor notes only) |
| Phase scope: no ACP / SessionRuntime / Auth | **PASS** — only resolver + process contract |

---

## Coverage summary

### 1. `GrokBinaryResolverTests` — detection order & validation

Prescribed public surface (reasonable DI for GUI PATH-less resolution):

| Symbol | Role |
|--------|------|
| `FileSystemChecking` | `fileExists` / `isExecutableFile` |
| `VersionChecking` | `version(at:) async throws → GrokVersion` |
| `GrokBinaryResolver` | `resolve(preferredPath:)`, `validate(path:)` |
| `GrokVersion` / `ResolvedGrokBinary` | value results |
| `BridgeError` | `.binaryNotFound`, `.binaryMissing`, `.binaryNotExecutable`, `.versionCheckFailed` |

**Detection order asserted (matches requirements + component-design §2.1):**

| Priority | Candidate | Coverage |
|----------|-----------|----------|
| 1 | Preferred / settings path when **valid** | Uses preferred; short-circuits version checks |
| 1 fail | Preferred missing / not executable / version fails | Fall-through to later candidates |
| 1 absent | `nil` / `""` / whitespace preferred | Treated as absent |
| 2 | `homeDirectory + /.grok/bin/grok` | Preferred over usr/local + homebrew |
| 3 | `/usr/local/bin/grok` | Used when default install missing |
| 4 | `/opt/homebrew/bin/grok` | Used when earlier missing |
| 5 | Injected `shellWhich` | Last resort; not called when earlier valid |
| none | All candidates fail / shell nil-blank-invalid-throws | `.binaryNotFound` |

**`validate(path:)` asserted:**

| Condition | Expected | Aligns with architecture? |
|-----------|----------|---------------------------|
| Missing file | `.binaryMissing` | Yes — binary missing / invalid path |
| Exists, not executable | `.binaryNotExecutable` | Yes — requirements: must be executable |
| Executable, version fails | `.versionCheckFailed` | Yes — non-zero / failed `grok --version` |
| Good path | returns `GrokVersion` | Yes — component-design `validate → GrokVersion` |
| Missing / non-executable | no version probe | Good — avoid spurious process work |

**Valid path definition in tests:** exists + executable + `version(at:)` succeeds — matches authentication-and-settings Validation + api-design version exit 0.

### 2. `ProcessRunnerTests` — configuration, events, factories

Prescribed public surface:

| Symbol | Role |
|--------|------|
| `ProcessEvent` | `.stdoutLine`, `.stderrLine`, `.exited(code:)` |
| `ProcessConfiguration` | executable URL, args, cwd, optional environment |
| Factories | `.versionCheck(executableURL:)`, `.loginShellWhichGrok(shellURL:)` |
| `ProcessRunner.run` | `AsyncThrowingStream<ProcessEvent, Error>` |
| `ProcessExitInterpretation.isSuccess` | `code == 0` only |

**api-design §1 alignment:**

| CLI concern | Test coverage |
|-------------|----------------|
| `grok --version` | `versionCheck` → args `["--version"]`, absolute `executableURL` |
| Login-shell which | args `["-l", "-c", "which grok"]`, default shell `/bin/zsh` |
| Inherit environment / no injected API keys | factories leave `environment == nil` |
| Exit 0 for successful version | `ProcessExitInterpretation.isSuccess` |

**Explicitly not unit-tested (file header + comments):** real `Process` spawn, line splitting, kill-on-cancel, stdin write path. Consistent with Phase 2 plan emphasis on resolver stubs; spawn is integration/manual smoke.

---

## Findings

### Finding 1 — `ProcessRunner` behavioral contract is smoke-only

- **Severity:** SHOULD-FIX (document / optional follow-up; not a rewrite gate)
- **Location:** `ProcessRunnerTests.swift` — constructibility + `run` type smoke; comments L6–8, L55–57, L181–198
- **Description:** component-design §2.2 requires: spawn with explicit executable URL, line streams for stdout/stderr, stdin writer actor, termination + kill on cancel. Tests lock event/config shapes and that `run` returns `AsyncThrowingStream<ProcessEvent, Error>`, but do not exercise spawn, line emission, cancel/kill, or stdin. Implementation-plan Phase 2 test focus prioritizes resolver stubs; this gap is intentional but leaves ProcessRunner behavior unverified by unit tests.
- **Suggestion:** Keep unit tests pure. Implementer must still deliver kill-on-cancel and line streaming. Optional later: one integration smoke with `/bin/echo` or `/usr/bin/true` under a separate test target/flag — not required to approve this suite.

### Finding 2 — stdin writer actor API is unspecified by tests

- **Severity:** SHOULD-FIX (implementer freedom for Phase 2)
- **Location:** component-design §2.2 vs `ProcessRunnerTests` public surface block
- **Description:** Architecture mentions a stdin writer actor; tests prescribe only `run(_:) → AsyncThrowingStream`. Phase 2 product outcome (locate binary + `--version`) does not need stdin. ACP (Phase 4) will.
- **Suggestion:** For Phase 2 green, implement `run` + config/events as tested. Add a small stdin write surface (e.g. actor or stream continuation) when wiring ACP without forcing a premature public shape in these tests. Do not invent untested stdin APIs just to match the design bullet if unused.

### Finding 3 — Eager `run` may spawn during type-smoke test

- **Severity:** SHOULD-FIX (implementer hazard)
- **Location:** `ProcessRunnerTests.testProcessRunnerRunMethodExistsAndReturnsStreamType` (~L188–198)
- **Description:** Test calls `runner.run(versionCheck(executableURL: /opt/homebrew/bin/grok))` without iterating. In Swift, `AsyncThrowingStream` build closures often run at stream creation. An eager `Process` start would touch a real path during unit tests (fail, hang, or side-effect) on machines without that binary.
- **Suggestion:** Implement lazy start (spawn on first consumer / task) **or** inject a process factory for tests. Prefer not relying on homebrew path existing. Optional test hardening: pass a nonexistent path and cancel without iterating if stream is lazy-by-design — document the laziness expectation in the runner header.

### Finding 4 — `VersionChecking` is decoupled from `ProcessRunner`

- **Severity:** NIT (positive flexibility; integration is implementer duty)
- **Location:** `GrokBinaryResolverTests` DI; no joint test
- **Description:** Resolver validates via injected `VersionChecking`, not `ProcessRunner` directly. Production should wire a default checker that runs `ProcessConfiguration.versionCheck` and maps exit/stdout → `GrokVersion` / `.versionCheckFailed`. That wiring is Phase 2 “version check integration” but is not forced by a single unit test.
- **Suggestion:** Implement `DefaultVersionChecker` (or similar) using `ProcessRunner` + `ProcessExitInterpretation.isSuccess`; keep resolver pure and testable.

### Finding 5 — `BridgeError` case set is test-defined

- **Severity:** NIT
- **Location:** `GrokBinaryResolverTests` contract comment + assertions
- **Description:** Architecture describes behaviors (missing binary, invalid path, non-zero version) without a named error enum. Tests fix `.binaryNotFound` / `.binaryMissing` / `.binaryNotExecutable` / `.versionCheckFailed(path:detail:)` and allow “…other cases”. Reasonable and user-message-friendly. `validate` fails fast with specific cases; `resolve` ultimately surfaces `.binaryNotFound` after fall-through — coherent UX split.
- **Suggestion:** Implement those cases; extra cases OK. Preserve distinguishability for Settings CTA copy (missing vs not executable vs version fail on explicit validate).

### Finding 6 — Shell `which` failure collapses to `.binaryNotFound`

- **Severity:** NIT
- **Location:** `testResolveThrowsBinaryNotFoundWhenShellWhichThrows`, invalid shell path tests
- **Description:** Shell resolution is best-effort last resort; plumbing errors do not surface as primary user-facing conditions. Aligns with “block chat; Settings CTA” rather than leaking shell diagnostics.
- **Suggestion:** Keep; log detail at debug level in production if useful.

### Finding 7 — Absolute path / URL discipline only partially locked

- **Severity:** NIT
- **Location:** Resolver uses `String` paths; `ProcessConfiguration` uses `URL`
- **Description:** api-design §1: executable path always absolute URL from resolver. Tests use absolute-looking string paths and `URL(fileURLWithPath:)` but do not assert “reject relative preferred path” or “ResolvedGrokBinary.path is absolute.”
- **Suggestion:** Implementer should normalize to absolute file URLs before spawn. Optional later test: relative preferred either rejected or resolved against a base — not required for Phase 2 approve.

### Finding 8 — `ProcessEvent` has no stdin / signal cases

- **Severity:** NIT
- **Location:** `testProcessEventExhaustiveness` (3 cases)
- **Description:** Exhaustive switch pins three cases. Sufficient for line-oriented CLI + exit. stdin is write-side, not an event. No over-constraint.
- **Suggestion:** None; extend cases only if real Process needs (e.g. non-line binary chunks) — prefer line framing for NDJSON/ACP.

---

## Over-constraint assessment

| Constraint in tests | Over-constrained? |
|---------------------|-------------------|
| Injectable `FileSystemChecking` / `VersionChecking` / `homeDirectory` / `shellWhich` | No — required for GUI-safe unit tests |
| Exact detection order 1→5 | No — matches requirements |
| Preferred fall-through on invalid (not hard fail of resolve) | No — “first **valid** match wins” |
| Blank preferred treated as absent | No — sensible settings UX |
| `BridgeError` four named cases | Mild — acceptable provisional surface |
| `ProcessConfiguration` field set + factories | No — matches api-design §1 |
| `environment == nil` means inherit | No — matches “do not inject API keys” |
| `ProcessExitInterpretation.isSuccess` only for 0 | No — matches version exit policy |
| No real subprocess in unit tests | Good restraint for Phase 2 unit focus |
| Equality on value types | No — normal for domain-like bridge types |

---

## MUST-FIX

_None._

---

## SHOULD-FIX

1. **Document ProcessRunner behavioral obligations** for implementers even though unit tests only smoke the type: explicit `executableURL`, line-oriented stdout/stderr → `ProcessEvent`, terminate/kill child on consumer cancel. Spawn/IO remains integration/manual smoke.
2. **Avoid eager real spawn** in `testProcessRunnerRunMethodExistsAndReturnsStreamType` — implement lazy start or inject a process factory so unit tests never depend on `/opt/homebrew/bin/grok` existing.
3. **Defer stdin writer API shape** until ACP needs it, or add a minimal write path in implementation without expanding these tests beyond Phase 2 scope.
4. **Wire production `VersionChecking` through `ProcessRunner` + `versionCheck` factory + exit 0 policy** so “version check integration” is real, not only stubs.

---

## NIT

1. `BridgeError` detail strings are free-form; equality on `detail` only where tests control the thrown value.
2. Relative preferred paths / absolute normalization not asserted.
3. Shell which returning a relative path not covered.
4. Optional convenience `GrokBinaryResolver` init with system defaults is implementer choice (tests always inject).

---

## Implementation guidance (for Phase 2 builder)

Implement so these tests pass without broadening scope:

1. **`GrokBinaryResolver`** — detection order and `validate` rules exactly as tests; inject FS + version + home + optional `shellWhich`.
2. **`GrokVersion` / `ResolvedGrokBinary` / `BridgeError`** — cases and equality as used by tests.
3. **`ProcessConfiguration`** — stored fields; `versionCheck` → `["--version"]`; `loginShellWhichGrok` → `/bin/zsh` + `["-l", "-c", "which grok"]` (customizable shell URL).
4. **`ProcessEvent`** — three cases; `Equatable` + `Sendable`.
5. **`ProcessRunner.run`** — returns `AsyncThrowingStream<ProcessEvent, Error>`; use absolute `executableURL`; prefer lazy spawn or DI so unit smoke stays safe.
6. **`ProcessExitInterpretation.isSuccess`** — true iff `code == 0`.
7. **Production defaults** — real FS checks; version via runner + `--version`; shell which via login-shell factory. Do not inject API keys into environment.

Do not add Phase 3+ ACP / streaming-json / SessionRuntime tests here.

---

## Final

| Item | Value |
|------|--------|
| **Verdict** | **APPROVE-WITH-NOTES** |
| **MUST-FIX** | _(none)_ |
| **Report path** | `docs/progress/phase-2-test-review.md` |
