# Authentication & Settings — Functional Requirements

## Purpose

Ensure the app can authenticate via the existing Grok CLI OAuth flow (no API keys), resolve the `grok` binary reliably from a GUI context, and expose user preferences that affect all sessions.

## Authentication

### Model

- **No API key entry in the app.** Authentication delegates entirely to `grok login` / `grok logout`.
- Credentials stored by grok at `~/.grok/auth.json` (app reads presence/validity only; does not write auth tokens).
- Auth method: Grok OAuth via auth.x.ai (browser-based flow triggered by CLI).

### Launch Check

On every app launch (and returning from background, debounced):

1. Verify `grok` binary exists at configured path.
2. Run lightweight auth check (e.g., `grok models` exit 0, or read `auth.json` + validate structure, or `grok inspect --json` auth section).
3. Set global auth state: `authenticated` | `not_authenticated` | `unknown_error`.

### UI States

| State | Chat Behavior | Settings Display |
|-------|---------------|------------------|
| Authenticated | Chat enabled (if grok found). | Green status: "Signed in". Logout button. |
| Not authenticated | Chat blocked. Banner: "Sign in to Grok" with button. | Red/amber status. "Sign in" button runs `grok login`. |
| Checking | Skeleton/disabled chat. | "Checking authentication…" |
| Error | Chat blocked. Actionable error message. | Error detail + retry. |

### Login Flow

1. User taps "Sign in" (from banner, Settings, or guided setup).
2. App spawns `grok login` (with `--oauth` if needed) as child process.
3. Browser opens for OAuth (handled by grok CLI).
4. App polls or waits for process exit.
5. On success, refresh auth state; dismiss banners.
6. On failure, show error with retry.

### Logout Flow

1. User taps "Sign out" in Settings.
2. App runs `grok logout`.
3. Clears local auth state; blocks chat until re-login.

## grok Binary Resolution

GUI apps launched from Finder do not inherit shell PATH. The app must resolve `grok` deterministically.

### Detection Order (first match wins)

1. User-configured path in Settings (persisted).
2. `~/.grok/bin/grok` (default install location).
3. `/usr/local/bin/grok`
4. `/opt/homebrew/bin/grok`
5. `which grok` equivalent via login shell (`/bin/zsh -l -c 'which grok'`) as last resort.

### Validation

- Selected path must be executable.
- Running `grok --version` must succeed.
- Show version string in Settings.

## Settings Screen

Accessible from sidebar: **Settings**

### Sections

#### General

| Setting | Type | Default | Effect |
|---------|------|---------|--------|
| grok binary path | File picker + text field | Auto-detected | All grok spawns use this path. |
| Default project folder | Folder picker | `~/Projects` or last used | Pre-fills cwd for new sessions. |
| Default model | Dropdown | From `grok models` / inspect | Pre-selects model for new sessions. |
| grok version | Read-only label | — | Display only. |

#### Authentication

| Setting | Type | Effect |
|---------|------|--------|
| Login status | Read-only | Shows authenticated / not authenticated. |
| Sign in / Sign out | Buttons | Triggers login/logout flows. |

#### Agent Behavior

| Setting | Type | Default | Effect |
|---------|------|---------|--------|
| Auto-approve tools | Toggle | **On** | When on, passes `--always-approve` or equivalent to grok. When off, surfaces approve/deny UI per tool call. |
| Default agent | Dropdown (optional) | None | Pre-selects agent for new sessions. |

#### Advanced (collapsed by default)

| Setting | Type | Default | Effect |
|---------|------|---------|--------|
| Debug logging | Toggle | Off | Log grok stdout/stderr to app log file. |
| Use ACP stdio | Toggle | On | When off, force headless streaming-json fallback. |

### Persistence

- All settings stored in app preferences (UserDefaults or equivalent — architecture decision).
- Settings apply immediately where possible; model/agent defaults apply to **new** sessions only.

## Guided Setup (First Run)

Triggered when: no completed setup flag AND (grok not found OR not authenticated OR no default cwd set).

### Steps

1. **Welcome** — Brief explanation: local app, uses grok CLI, no API key.
2. **Find grok** — Show detected path or manual picker. Test button runs `grok --version`.
3. **Sign in** — If not authenticated, embed login flow from above.
4. **Default folder** — Folder picker for default project directory.
5. **Optional agent** — Skip or create/select first agent.
6. **Done** — Mark setup complete; navigate to new chat session.

User can skip individual steps where safe (e.g., skip agent) but cannot skip grok path + auth if chat is the goal.

## Error States

| Error | User Message | Recovery |
|-------|--------------|----------|
| grok not found | "Grok CLI not found. Install from x.ai/cli or set path in Settings." | Link to install docs; open Settings. |
| grok not executable | "Selected grok binary is not executable." | Re-pick path. |
| Auth expired | "Your Grok session expired. Sign in again." | Sign in button. |
| Login cancelled | "Sign in was cancelled." | Retry button. |
| grok update needed (optional) | "A newer grok version is available." | Informational; link to `grok update` (nice-to-have). |

## Business Rules

1. App never stores or displays API keys.
2. App never calls xAI HTTP APIs directly.
3. Login/logout always via grok subprocess, never custom OAuth in Swift.
4. Settings changes to grok path require successful `grok --version` before saving.
5. Auto-approve default matches grok CLI default (tools run without prompting).

## Out of Scope

- Multiple grok accounts / profile switching.
- Enterprise SSO beyond what grok CLI supports.
- Sandboxed Mac App Store distribution (no keychain entitlements for custom auth).
- Remote/SSH grok execution.