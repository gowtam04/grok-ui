# Deployment & Infrastructure

Budget Tier: **hobby / prototype** — every choice below is right-sized for $0 paid infrastructure.

## Hosting / Runtime

| Item | Choice |
|------|--------|
| Runtime | User’s Mac (local process) |
| App form | `.app` produced by Xcode / `xcodebuild` |
| Distribution (v1) | Developer builds and runs locally — not App Store, not notarized pipeline |
| Network | Only child `grok` process talks to the internet |
| Multi-tenant | N/A — single user, single machine |

No servers, containers, or cloud hosting.

## Database

None. Session documents are JSON files; settings are UserDefaults.

## Background Jobs / Queues

None. Streaming is async tasks bound to the app process. No launchd agents for v1.

## Object Storage

None. Optional local debug logs under Application Support.

## Caching

- In-memory: last `GrokInspectSnapshot`, auth snapshot.  
- On disk: session JSON is source of truth, not a cache.

## Observability

| Signal | v1 approach |
|--------|-------------|
| Logging | `os.Logger` + optional file log when Debug logging enabled |
| Crash reporting | None (hobby) |
| Analytics / telemetry | None (requirements: out of scope) |
| Metrics | None |

## Secrets Management

| Secret | Owner |
|--------|-------|
| Grok OAuth tokens | `grok` CLI (`~/.grok/auth.json`) — app never copies |
| API keys | Not used |
| App preferences | UserDefaults (non-secret) |

## Environments & CI/CD

| Environment | Purpose |
|-------------|---------|
| Local Debug | Xcode Run; Debug logging toggle |
| Local Release | Optional Release configuration for perf smoke |

**CI (optional, not required for v1 launch bar):**

```text
# Future: GitHub Actions macos-14
# - xcodebuild test -scheme GrokAgentManager
```

Do not block v1 on CI. No staging/production servers.

## Build & toolchain

| Item | Value |
|------|-------|
| Xcode | 15+ recommended (Swift 5.9 / macOS 14 SDK) |
| **XcodeGen** | **Required** — installed on dev machine; `project.yml` → `xcodegen generate` |
| SPM | Local packages under `Packages/*`, linked via XcodeGen `packages:` |
| Signing | Personal team / local sign to run on dev Mac |
| Notarization | Deferred |
| Homebrew cask | Deferred |

**Local setup:**

```bash
# once per clone (XcodeGen already installed here)
xcodegen generate
open GrokAgentManager.xcodeproj
```

## File system layout (runtime)

```
~/Library/Application Support/GrokAgentManager/
  sessions/index.json
  sessions/{uuid}.json
  logs/app.log          # only if debug logging on

~/.grok/
  auth.json             # read-only status
  agents/*.md           # user agent CRUD
  bin/grok              # common install path

<project>/.grok/agents/ # read-only project agents
```

## Rough monthly cost estimate

**$0**

| Cost center | Monthly |
|-------------|---------|
| Hosting | $0 |
| Database | $0 |
| CI | $0 (local only; GH free tier optional later) |
| Third-party SaaS | $0 |
| Certificates | $0 (personal team) |

Fits hobby tier. If tier upgrades to startup later: add GH Actions (~$0–20) and Developer ID notarization (Apple Program ~$99/year) — out of scope for this blueprint’s v1 plan.

## Operational runbook (minimal)

1. **Install grok** — user installs CLI per x.ai docs.  
2. **Open project in Xcode** — resolve packages, Run.  
3. **First launch** — setup wizard: path, login, default folder.  
4. **Failure: grok not found** — Settings → set path.  
5. **Failure: auth** — Settings → Sign in (`grok login`).  
6. **Reset app data** — delete Application Support folder; UserDefaults reset via defaults delete.
