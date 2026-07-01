# Grok Agent Manager

Native macOS app (Swift + SwiftUI) that wraps the [Grok Build CLI](https://x.ai/cli) and provides a dashboard for chatting with agents and managing agent profiles.

## Requirements

- macOS 14+
- Xcode 15+
- [Grok CLI](https://x.ai/cli) installed locally (`grok login` for chat)

## Setup

1. Clone the repository and open the project:

   ```bash
   git clone <repository-url>
   cd grok-ui
   open GrokAgentManager.xcodeproj
   ```

2. In Xcode, select the **GrokAgentManager** target → **Signing & Capabilities** → choose your **Team** (Personal Team works for local runs).

3. Build and run with **⌘R**, or from the command line:

   ```bash
   xcodebuild -project GrokAgentManager.xcodeproj -scheme GrokAgentManager -destination 'platform=macOS' build
   ```

4. On first launch, complete guided setup:
   - Set or confirm the `grok` binary path (auto-detected from `~/.grok/bin/grok` when present)
   - Sign in via `grok login`
   - Choose a default project folder

5. Run tests:

   ```bash
   xcodebuild -project GrokAgentManager.xcodeproj -scheme GrokAgentManager -destination 'platform=macOS' test
   ```

## Regenerating the Xcode project

The project is generated from `project.yml` via [XcodeGen](https://github.com/yonaskolb/XcodeGen). After adding or removing source files:

```bash
brew install xcodegen   # if needed
xcodegen generate
```

## Notes

- The app is **non-sandboxed** so it can spawn `grok` child processes and read/write `~/.grok/`.
- Configure grok path, default folder, model, and agent behavior in **Settings**.