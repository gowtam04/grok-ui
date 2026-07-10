# Phase 0 Review — Scaffold project & packages

**Reviewer:** reviewer (Phase 0 scaffold)  
**Date:** 2026-07-10  
**Scope:** `project.yml`, packages, app stub, README, `.gitignore`, generated `GrokAgentManager.xcodeproj` (spot-check)  
**Criteria:** Phase 0 in `docs/architecture/implementation-plan.md`, ADR-001, ADR-013, `project.yml` contract

---

## Checklist

| Requirement | Result |
|-------------|--------|
| `project.yml` is source of truth; macOS 14; bundle `com.xai.GrokAgentManager` | PASS |
| Four local packages; app depends on all four products | PASS |
| Package graph: Bridge/Storage/AgentFiles → Domain; AgentFiles → Yams | PASS |
| App stub: `@main` + placeholder `RootView` | PASS |
| Non-sandboxed (`ENABLE_APP_SANDBOX: NO`, empty entitlements) | PASS |
| README documents `xcodegen generate` workflow | PASS |
| No Phase 1+ feature code in Swift sources | PASS |
| Generated pbxproj matches contract (packages, bundle id, deployment target) | PASS |

---

## Findings

### Finding 1

- **Severity:** NIT
- **Location:** `Apps/GrokAgentManager/GrokAgentManagerApp.swift:17-23`
- **Description:** `PackageLinkSmoke` references all four package placeholders (good for compile-time link proof) but is never read from the app body or init. The file still type-checks those symbols, so linkage is proven; the enum is otherwise dead API surface.
- **Suggestion:** Either reference it once (e.g. `_ = PackageLinkSmoke.domain` in `init()` / `body`) or drop the enum and keep only the four `import`s if product linkage via `project.yml` dependencies is considered sufficient.

### Finding 2

- **Severity:** NIT
- **Location:** `project.yml:26-28` (`sources` for `GrokAgentManager`)
- **Description:** Sources use an explicit group path (`type: group`). Implementation plan scaffold note prefers folder/glob patterns so new Swift files under `Apps/GrokAgentManager` are picked up with less churn. Current setup is correct for Phase 0 and matches the documented “edit yml / re-run xcodegen” workflow, but every new app file requires regenerate to appear in the pbxproj.
- **Suggestion:** Optional later: switch to XcodeGen folder / filesystem-synced group patterns when adding many app sources (Phases 3+). Not required to close Phase 0.

### Finding 3

- **Severity:** NIT
- **Location:** `GrokAgentManager.xcodeproj/xcshareddata/xcschemes/GrokAgentManager.xcscheme` (TestAction / Testables empty); package `Tests/*`
- **Description:** Package placeholder tests exist and are appropriate, but the app scheme’s Test action has no testables. Phase 0 success criteria only require `xcodegen generate` + `xcodebuild … build`, so this is not a gate failure. Contract wording (“build + test when test targets exist”) is only partially reflected at the Xcode scheme level (SPM tests still run via `swift test` per package).
- **Suggestion:** When convenient, document `swift test` per package in README, or wire package tests into the scheme if XcodeGen supports it cleanly. Defer unless CI needs a single `xcodebuild test` entry point.

### Finding 4

- **Severity:** NIT
- **Location:** `.gitignore:18` (`Package.resolved`); workspace pin at `GrokAgentManager.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`
- **Description:** Root `.gitignore` ignores all `Package.resolved` files. Yams is pinned in-tree to 5.4.0 today via the workspace resolve file, but clones may re-resolve any `from: "5.0.0"` compatible version. Acceptable for hobby / no-CI (ADR-012); minor reproducibility gap.
- **Suggestion:** Optional: un-ignore the Xcode workspace `Package.resolved` only, or pin Yams to an exact version in `GrokAgentFiles/Package.swift` if lockstep builds matter later.

### Finding 5

- **Severity:** NIT
- **Location:** `Apps/GrokAgentManager/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`
- **Description:** App icon slots are declared without image files. Expected for scaffold; default placeholder icon at runtime.
- **Suggestion:** Add icons in polish phase (Phase 9) or whenever branding lands. No action for Phase 0.

---

## Requirements detail (evidence)

### 1. `project.yml` contract

- Name: `GrokAgentManager`
- `deploymentTarget.macOS: "14.0"`; target `MACOSX_DEPLOYMENT_TARGET: "14.0"`
- `PRODUCT_BUNDLE_IDENTIFIER: com.xai.GrokAgentManager`
- Local packages: `GrokDomain`, `GrokBridge`, `GrokStorage`, `GrokAgentFiles`
- App `dependencies` list all four products
- Scheme `GrokAgentManager` defined
- `ENABLE_APP_SANDBOX: NO`, entitlements path set, `ENABLE_HARDENED_RUNTIME: NO`

### 2. Package dependency graph

| Package | Depends on | Platforms |
|---------|------------|-----------|
| `GrokDomain` | (none) | macOS 14 |
| `GrokBridge` | `GrokDomain` (path) | macOS 14 |
| `GrokStorage` | `GrokDomain` (path) | macOS 14 |
| `GrokAgentFiles` | `GrokDomain` (path), Yams `from: 5.0.0` | macOS 14 |

Placeholders import Domain (and Yams in AgentFiles) only; no reverse or cross-package leaks.

### 3. App stub

- `@main struct GrokAgentManagerApp: App` → `RootView()`
- `RootView` is a Phase 0 placeholder (`"Phase 0 scaffold"`)
- Imports all four package modules

### 4. Non-sandboxed

- `project.yml` / pbxproj: `ENABLE_APP_SANDBOX = NO`
- `GrokAgentManager.entitlements`: empty dict with intentional comment

### 5. README

- Prerequisites: macOS 14, Xcode, XcodeGen, grok CLI
- Setup: `xcodegen generate` then open project / `xcodebuild`
- Notes not to hand-edit `.xcodeproj`; regenerate after `project.yml` changes

### 6. No Phase 1+ leakage

Swift sources under `Apps/` and `Packages/` are placeholders and minimal tests only. No domain models, ACP, session store, chat UI, etc. (those names appear only in architecture/requirements docs).

### pbxproj spot-check

- Four `XCLocalSwiftPackageReference` entries under `Packages/*`
- Four `XCSwiftPackageProductDependency` products linked in Frameworks
- Bundle id `com.xai.GrokAgentManager`, `MACOSX_DEPLOYMENT_TARGET = 14.0`
- Sources: `GrokAgentManagerApp.swift`, `RootView.swift`; resources: `Assets.xcassets`
- Build progress log claims `xcodebuild` BUILD SUCCEEDED (not re-run in this review)

---

## Overall verdict

**APPROVE-WITH-NOTES**

Phase 0 scaffold meets all hard requirements. No MUST-FIX or SHOULD-FIX blockers. Notes above are optional polish / future ergonomics only. Safe to proceed to Phase 1 (domain models & state machine).
)
