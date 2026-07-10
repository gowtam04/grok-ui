# Phase 2 Implementation Review — Process runner & binary resolver

**Reviewer:** reviewer (Phase 2 implementation)  
**Date:** 2026-07-10  
**Scope:** `Packages/GrokBridge/Sources/GrokBridge/**`, tests under `Packages/GrokBridge/Tests/GrokBridgeTests/**`  
**Criteria:** Correctness vs `component-design.md` §2.1–2.2; detection order / validation vs requirements; version-check integration; process spawn/stream/cancel contract; package boundaries; security/edge cases; maintainability; Phase 2 test contract  
**Architecture sources:** `docs/architecture/component-design.md` §2.1–2.2, `docs/architecture/api-design.md` §1, `docs/architecture/implementation-plan.md` Phase 2, `docs/requirements/authentication-and-settings.md`  
**Prior reviews:** `phase-2-test-review.md` (APPROVE-WITH-NOTES), `phase-2-red.md` (RED expected), `phase-2-regression.md` (**PASS** — 33/33 Bridge, 80/80 Domain, app build green)  
**Do not fix code** — findings only

**Reviewed production files:**

| Area | Absolute path |
|------|----------------|
| Binary resolver | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Binary/GrokBinaryResolver.swift` |
| Process runner | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Process/ProcessRunner.swift` |
| Process events / config | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Process/ProcessEvent.swift` |
| Errors | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/Errors/BridgeError.swift` |
| Placeholder (compat) | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Sources/GrokBridge/GrokBridgePlaceholder.swift` |
| Package | `/Users/gowtam/Projects/grok-ui/Packages/GrokBridge/Package.swift` |

**Test contract (cross-check):** `GrokBinaryResolverTests` (22), `ProcessRunnerTests` (11)  
**Regression signal:** Phase 2 regression **PASS** — Bridge 33/33, Domain 80/80, `xcodegen` + app build green (`docs/progress/phase-2-regression.md`).

---

## Verdict

**APPROVE-WITH-NOTES**

Phase 2 delivers the planned surface: injectable `GrokBinaryResolver` with the required detection order and strict `validate`, production wiring of `ProcessVersionChecker` + login-shell `which` through `ProcessRunner`, and a lazy, line-oriented `ProcessRunner` with terminate/SIGKILL-on-cancel. Unit tests and package/app regression are green. No MUST-FIX blockers for Phase 2 product outcome (locate grok + `grok --version`). Notes cover deferred stdin (needed for ACP later), directory-as-executable footgun, absolute-path discipline, and process-lifecycle belt-and-suspenders.

---

## Checklist

| Requirement | Result |
|-------------|--------|
| Phase 2 deliverable: locate grok + run `grok --version` | **PASS** (`resolve` / `validate` + `ProcessVersionChecker`) |
| Detection order: settings → `~/.grok/bin/grok` → `/usr/local/bin/grok` → `/opt/homebrew/bin/grok` → login-shell `which` | **PASS** |
| Preferred path only when **valid**; blank/`nil` treated absent | **PASS** |
| `validate(path) async throws → GrokVersion` | **PASS** (missing / not executable / version fail cases) |
| Valid path = exists + executable + version succeeds | **PASS** |
| Explicit `executableURL` (never PATH alone for grok spawn) | **PASS** |
| `AsyncThrowingStream<ProcessEvent, Error>` for stdout/stderr lines + exit | **PASS** |
| Termination handling; kill on cancel | **PASS** (SIGTERM then delayed SIGKILL) |
| stdin writer actor (§2.2) | **DEFERRED** — not needed for version check; Phase 4 ACP will need pipe + writer (SHOULD-FIX) |
| Lazy spawn (unit smoke must not touch real binary) | **PASS** (`LazyProcessEventSource` starts on first pull) |
| Production `VersionChecking` via `ProcessRunner` + `--version` + exit 0 | **PASS** (`ProcessVersionChecker`) |
| Login-shell factory: `/bin/zsh -l -c 'which grok'` | **PASS** |
| Environment: default inherit; no injected API keys | **PASS** (`environment == nil` on factories) |
| Package deps: GrokDomain only; no Storage/AgentFiles/UI | **PASS** |
| Phase scope: no ACP / SessionRuntime / Auth / Inspect | **PASS** |
| Matches Phase 2 test contract | **PASS** (33/33) |

---

## Detailed review

### 1. `GrokBinaryResolver` (§2.1)

**Public surface:**

| Symbol | Role | Assessment |
|--------|------|------------|
| `FileSystemChecking` | Injected exists/executable probes | Correct for GUI-safe unit tests |
| `VersionChecking` | Injected `version(at:)` | Decouples resolver from `Process` |
| `GrokVersion` / `ResolvedGrokBinary` | Value results | `Equatable` + `Sendable` |
| `resolve(preferredPath:)` | First valid candidate | Soft fall-through → `.binaryNotFound` |
| `validate(path:)` | Strict single-path check | Specific `BridgeError` cases |
| Convenience `init()` | FS + `ProcessVersionChecker` + real home + shell which | Production-ready |

**Detection order (implemented):**

1. Normalized preferred (trim; empty → absent) via soft `tryResolveCandidate`  
2. `homeDirectory + /.grok/bin/grok`  
3. `/usr/local/bin/grok`  
4. `/opt/homebrew/bin/grok`  
5. Injected / production `shellWhich` (best-effort; throws collapsed to `.binaryNotFound`)

Matches `authentication-and-settings.md` and component-design §2.1. Soft resolve (missing / non-executable / version fail → next candidate) vs strict `validate` is the right UX split (Settings CTA vs “auto-detect something usable”).

**`ProcessVersionChecker`:** runs `ProcessConfiguration.versionCheck`, collects stdout/stderr, requires exit 0 via `ProcessExitInterpretation.isSuccess`, maps failures to `.versionCheckFailed`. Empty stdout → raw `"unknown"` (acceptable; version string still “succeeds” for path acceptance).

**Production shell which:** `ProcessConfiguration.loginShellWhichGrok()` → exit 0 + non-empty stdout path, then soft-validated like any candidate.

**No findings on detection-order correctness or validate matrix vs tests.**

---

### 2. `ProcessRunner` (§2.2)

**Contract delivered:**

| Design bullet | Implementation |
|---------------|----------------|
| Explicit executable URL | `process.executableURL = configuration.executableURL` |
| `AsyncThrowingStream<ProcessEvent, Error>` | Unfolding stream over `LazyProcessEventSource.next()` |
| stdout/stderr lines | Pipe read loops; split on `0x0A`; strip trailing `\r` |
| `.exited(code:)` | Emitted after pipes + wait; skipped if cancelled |
| Kill on cancel | `terminate()` then `kill(pid, SIGKILL)` after 0.5s if still running |
| Lazy spawn | Child starts on first `next()` — unit type-smoke never launches |

**Supporting types (`ProcessEvent.swift`):**

- `ProcessEvent`: `.stdoutLine` / `.stderrLine` / `.exited(code:)`  
- `ProcessConfiguration`: URL, args, optional cwd/env; factories for version + login-shell which  
- `ProcessExitInterpretation.isSuccess` ↔ `code == 0`

**stdin:** `standardInput = FileHandle.nullDevice`. No stdin writer actor. Aligned with Phase 2 test review (defer until ACP); **not** a Phase 2 product blocker, but still a design-bullet gap — see SHOULD-FIX 1.

**Concurrency model:** unfair lock + waiter queue; cancellation via `withTaskCancellationHandler` → `cancel()` → resume waiters / terminate child. Reasonable Swift 6–oriented design for a thin process host. Residual lifecycle notes under SHOULD-FIX / NIT.

---

### 3. Errors & package boundary

`BridgeError` cases used by Phase 2:

- `.binaryNotFound`  
- `.binaryMissing(path:)`  
- `.binaryNotExecutable(path:)`  
- `.versionCheckFailed(path:detail:)`  
- `.processFailed(detail:)` (launch / I/O)

Matches test contract (+ extra process case allowed by tests). `Equatable` + `Sendable`.

`Package.swift`: depends only on `GrokDomain`. Binary/Process sources import Foundation only; placeholder retains GrokDomain link smoke. No Storage/AgentFiles/UI imports — graph rule satisfied.

Phase 3+ types (`ACPClient`, `SessionRuntime`, etc.) correctly **not** present.

---

### 4. Security / edge cases

| Topic | Assessment |
|-------|------------|
| GUI PATH-less resolution | Well-known paths + login-shell `which` only; grok spawn always absolute URL |
| No API key injection | Factories leave `environment == nil` (inherit) |
| Preferred path fall-through | Invalid settings path does not hard-fail auto-detect |
| Shell plumbing errors | Collapsed to `.binaryNotFound` (CTA-friendly) |
| Cancel mid-run | Process terminated; no spurious `.exited` after cancel |
| Directory path as “executable” | `FileManager.isExecutableFile` is true for directories — weak; version/spawn fails soft resolve (see SHOULD-FIX 2) |
| Relative preferred path | Not normalized to absolute (api-design expects absolute URL before spawn) — see SHOULD-FIX 3 |
| Process leak if stream dropped without cancel | No `deinit` kill; relies on consumer task cancellation (see SHOULD-FIX 4) |

---

### 5. Maintainability

**Strengths:**

- Clear layout: `Binary/`, `Process/`, `Errors/` matching implementation-plan paths.  
- DI seams (`FileSystemChecking`, `VersionChecking`, `shellWhich`, `homeDirectory`) keep resolver pure and testable.  
- Production defaults concentrated in convenience `init()` and `ProcessVersionChecker`.  
- Lazy runner design documents the unit-smoke hazard from the test review.  
- Line framing ready for NDJSON/ACP stdout later.

**Frictions:** stdin gap for later phases; no integration smoke for real `/usr/bin/true` or installed `grok`; residual placeholder.

---

## Findings

### Finding 1 — stdin writer actor not implemented

- **Severity:** SHOULD-FIX (Phase 4 prerequisite; not Phase 2 green gate)  
- **Location:** `ProcessRunner.swift` (`standardInput = FileHandle.nullDevice`); component-design §2.2  
- **Description:** Architecture lists a stdin writer actor alongside the event stream. Phase 2 only needs `--version` / `which` (stdin unused). Tests intentionally omitted stdin shape. Production runner hard-wires null stdin, so ACP cannot write JSON-RPC without a follow-up change.  
- **Suggestion:** Before Phase 4, add a pipe + small actor/API to write/close stdin while keeping the existing `run` stream. Do not invent an untested public shape only for Phase 2 docs checkbox if unused — but track as known §2.2 debt.

### Finding 2 — `isExecutableFile` accepts directories

- **Severity:** SHOULD-FIX  
- **Location:** `FoundationFileSystem.isExecutableFile`; soft/strict validate paths  
- **Description:** On macOS, directories are often “executable” (search bit). A directory at a candidate path can pass exists + executable, then fail only at process launch / version check. `validate` may surface `.versionCheckFailed` / `.processFailed` instead of a clear not-executable / not-a-file signal.  
- **Suggestion:** Require a regular file (e.g. `URL` resource values or `fileExists isDirectory` rejection) before treating a path as a binary candidate.

### Finding 3 — Absolute path discipline not enforced

- **Severity:** SHOULD-FIX  
- **Location:** `GrokBinaryResolver` / `ResolvedGrokBinary.path` (String); api-design §1 “always absolute URL”  
- **Description:** Resolver and preferred paths are free-form strings. Relative preferred values are not rejected or expanded against a base. Spawn uses `URL(fileURLWithPath:)` which resolves relative to process CWD — fragile for a GUI app.  
- **Suggestion:** Normalize candidates to absolute paths (or reject relative preferred in `validate` / soft-resolve). Ensure production spawn always gets an absolute file URL.

### Finding 4 — No `deinit` termination on process source

- **Severity:** SHOULD-FIX  
- **Location:** `LazyProcessEventSource` in `ProcessRunner.swift`  
- **Description:** Cancel path correctly terminates the child when the consuming task is cancelled. There is no `deinit { cancel() }` (or equivalent). If a consumer abandons the stream without cancellation propagating, a child could outlive the source. Unfolding `AsyncThrowingStream` usually cancels on iterator drop, but belt-and-suspenders is safer for a process host.  
- **Suggestion:** Call `cancel()` from `deinit`, or register stream `onTermination` if the API shape is revised to continuation-based construction.

### Finding 5 — ProcessRunner behavior is unit-smoke only

- **Severity:** NIT (accepted Phase 2 test strategy; implementer delivered behavior anyway)  
- **Location:** `ProcessRunnerTests` vs real spawn path  
- **Description:** Line splitting, exit emission, and kill-on-cancel are implemented but not exercised by automated tests. Regression green does not prove `/bin/echo` or real `grok --version` integration.  
- **Suggestion:** Optional later: one integration smoke (`/usr/bin/true`, `/bin/echo`) under a separate flag/target — not required to approve Phase 2.

### Finding 6 — Empty version stdout → `"unknown"`

- **Severity:** NIT  
- **Location:** `ProcessVersionChecker`  
- **Description:** Exit 0 with empty stdout still accepts the path with `GrokVersion(raw: "unknown")`. Unlikely for real `grok --version`; acceptable for path acceptance.  
- **Suggestion:** Keep; Settings UI can show raw string as-is.

### Finding 7 — Deprecated placeholder retained

- **Severity:** NIT  
- **Location:** `GrokBridgePlaceholder.swift`  
- **Description:** Phase 0 link smoke; deprecated with pointer to Phase 2 types. Fine short-term.  
- **Suggestion:** Remove when nothing references it.

### Finding 8 — Cancel vs last event race

- **Severity:** NIT  
- **Location:** `emit` / `cancel` locking in `LazyProcessEventSource`  
- **Description:** A waiter already claimed by `emit` can still receive one event after `cancel` begins (terminate still runs). Benign for version checks; document if consumers assume hard stop of all events on cancel.  
- **Suggestion:** Optional stricter “drop all after cancel” already mostly present via `cancelled` check; only the in-flight waiter path leaks one event.

### Finding 9 — `BridgeError` not `LocalizedError`

- **Severity:** NIT  
- **Location:** `BridgeError.swift`  
- **Description:** Typed cases are enough for app mapping to CTA copy (requirements table). No user-facing strings yet.  
- **Suggestion:** Add `errorDescription` when Settings/chat banners wire up, or map in UI layer only.

---

## MUST-FIX

_None._

---

## SHOULD-FIX

1. **stdin for later ACP:** plan pipe + writer (actor or equivalent) before Phase 4; null stdin is correct for Phase 2 only.  
2. **Reject non-file candidates:** do not treat directories as executable grok binaries.  
3. **Absolute path normalization:** enforce absolute paths/URLs before spawn (api-design §1).  
4. **Process source lifecycle:** `deinit`/termination safety so abandoned streams cannot leave orphan children.

---

## NIT

1. Optional real-process integration smoke (`true` / `echo` / installed grok).  
2. Empty `--version` stdout → `"unknown"`.  
3. Remove `GrokBridgePlaceholder` when unused.  
4. Possible single event delivered after cancel races.  
5. Optional `LocalizedError` on `BridgeError` when UI maps messages.  
6. Relative shell-`which` paths not specially handled (soft validate still applies).

---

## Over-scope / under-scope

| Item | Assessment |
|------|------------|
| `ProcessVersionChecker` + production `GrokBinaryResolver()` | Appropriate Phase 2 integration |
| `BridgeError.processFailed` | Appropriate extension beyond resolver-only cases |
| Lazy spawn + kill escalation | Good engineering; matches test-review guidance |
| No ACP / SessionRuntime / Auth / Inspect | Correct Phase 2 boundary |
| No stdin writer | Under-scope vs full §2.2 bullet; acceptable for Phase 2 outcome |
| No automated spawn/IO tests | Matches approved test strategy |

---

## Alignment with prior Phase 2 guidance

| Test-review SHOULD-FIX | Implementation status |
|------------------------|------------------------|
| Document ProcessRunner behavioral obligations | Header comments on `ProcessRunner` document URL, lines, kill-on-cancel, lazy spawn |
| Avoid eager spawn in type smoke | **Done** — lazy `LazyProcessEventSource` |
| Defer stdin writer shape | **Done** (null stdin); tracked as Phase 4 debt |
| Wire production `VersionChecking` through runner | **Done** — `ProcessVersionChecker` |

---

## Final

| Item | Value |
|------|--------|
| **Verdict** | **APPROVE-WITH-NOTES** |
| **MUST-FIX** | _(none)_ |
| **SHOULD-FIX** | stdin (later), directory-not-binary, absolute paths, process `deinit`/leak safety |
| **Regression** | PASS (33 Bridge + 80 Domain + app build) |
| **Report path** | `docs/progress/phase-2-impl-review.md` |
