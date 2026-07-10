# Grok Agent Manager

Native macOS desktop app that wraps the locally installed [`grok`](https://x.ai) CLI. Provides a SwiftUI interface for streaming chat, agent profile management, session persistence, and guided auth/setup — without calling xAI APIs directly.

## Prerequisites

| Tool | Requirement |
|------|-------------|
| macOS | 14.0 (Sonoma) or later |
| Xcode | 15+ (Swift 5.9+) |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | Required to generate the Xcode project |
| `grok` CLI | Installed and on a known path (e.g. `~/.grok/bin/grok`) |

Install XcodeGen if needed:

```bash
brew install xcodegen
```

Confirm `grok` is available:

```bash
which grok || ls ~/.grok/bin/grok
grok --version
```

## Quick start (clone → generate → open → run)

```bash
git clone <repo-url> grok-ui
cd grok-ui

# Generate the Xcode project from project.yml (required after every clone)
xcodegen generate

# Open in Xcode
open GrokAgentManager.xcodeproj
```

In Xcode:

1. Select the **GrokAgentManager** scheme.
2. Destination: **My Mac**.
3. **Product → Run** (⌘R).

Or build from the CLI:

```bash
xcodebuild -scheme GrokAgentManager -destination 'platform=macOS' build
```

The app is **non-sandboxed** so it can spawn the local `grok` process and read `~/.grok/`.

### First launch

On first run, a short setup wizard walks through:

1. Locating / validating the `grok` binary  
2. Signing in (`grok login`)  
3. Choosing a default project folder  

You can reconfigure all of this later under **Settings**.

## Regenerating the project

`project.yml` is the source of truth. After editing it (or after a fresh clone):

```bash
xcodegen generate
```

Do **not** hand-edit `GrokAgentManager.xcodeproj`.

## Tests

Unit tests live in local SPM packages under `Packages/`. Run them from the repo root:

```bash
# All packages (recommended regression bar)
swift test --package-path Packages/GrokDomain
swift test --package-path Packages/GrokBridge
swift test --package-path Packages/GrokStorage
swift test --package-path Packages/GrokAgentFiles
```

| Package | Path | Focus |
|---------|------|--------|
| **GrokDomain** | `Packages/GrokDomain` | Models, state machine, validators |
| **GrokBridge** | `Packages/GrokBridge` | Process runner, binary resolver, streaming-json / ACP mappers, auth, inspect |
| **GrokStorage** | `Packages/GrokStorage` | Session store, preferences |
| **GrokAgentFiles** | `Packages/GrokAgentFiles` | Agent markdown codec / frontmatter |

Filter a single suite or test when debugging:

```bash
swift test --package-path Packages/GrokBridge --filter ACPEventMapperTests
swift test --package-path Packages/GrokDomain --filter testAgentName
```

There is no app-level UI test target for v1; package unit tests are the regression bar.

## Project layout

```
Apps/GrokAgentManager/     # SwiftUI app target (shell, chat, agents, settings)
Packages/GrokDomain/       # Pure domain models & validators (no I/O)
Packages/GrokBridge/       # grok process / ACP / streaming-json / auth / inspect
Packages/GrokStorage/      # Session JSON + UserDefaults preferences
Packages/GrokAgentFiles/   # ~/.grok/agents/*.md CRUD
project.yml                # XcodeGen source of truth
docs/architecture/         # Design (packages, transport, ADRs)
docs/requirements/         # Product requirements
docs/progress/             # Build phase logs
```

## Architecture map

```
┌────────────────────────────────────────────────────────────┐
│ Apps/GrokAgentManager (SwiftUI)                            │
│  AppModel · ChatSessionModel · Agents · Settings · Setup   │
│  AppServices (composition root) · AppSessionCoordinator    │
└───────────────┬──────────────────┬────────────┬────────────┘
                │                  │            │
                ▼                  ▼            ▼
        GrokBridge           GrokStorage   GrokAgentFiles
   (spawn / ACP / JSON)   (sessions+prefs)  (agent .md)
                │
                ▼
           GrokDomain
     (models, StreamEvent,
      state machine, validators)
                │
                ▼
         local `grok` CLI
```

| Layer | Responsibility |
|-------|----------------|
| **App** | Three-pane shell, chat UI, activity panel, banners/toasts, setup wizard |
| **GrokBridge** | Resolve binary, run process, ACP preferred + streaming-json fallback, auth/inspect |
| **GrokStorage** | Persist sessions under Application Support; preferences suite |
| **GrokAgentFiles** | Read/write user agent markdown under `~/.grok/agents` |
| **GrokDomain** | Shared types only — no process or disk I/O |

Transport: **ACP stdio** is preferred when available; the runtime falls back to **streaming-json** automatically and surfaces a non-fatal warning.

Design detail: [`docs/architecture/`](docs/architecture/) (overview, component-design, api-design, ADRs).  
Build status: [`docs/progress/build-progress.md`](docs/progress/build-progress.md).

## Version display

- **Settings → General** shows the resolved **grok CLI version** after path Detect / Test (from `grok --version`).  
- The label updates when you Test or Detect the binary; it shows `—` until a successful check.  
- The app does not pin a minimum grok version in code for v1; keep the CLI reasonably current.

## License

Internal / prototype — see project owners.
