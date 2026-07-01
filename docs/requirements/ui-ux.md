# UI/UX Vision — Grok Agent Manager

## Design Direction

Native macOS application with a **dark-mode-first**, developer-tool aesthetic inspired by Xcode and Arc — not a generic chatbot or consumer messaging app.

### Visual Language

| Attribute | Direction |
|-----------|-----------|
| Typography | SF Pro (system font); monospaced (SF Mono) for tool output, paths, and code snippets. |
| Color | Dark charcoal backgrounds (#1c1c1e range), subtle separators, accent color for primary actions (system accent or restrained blue). |
| Density | Information-dense but breathable; compact sidebar, generous chat line height. |
| Chrome | Native macOS toolbar, standard sidebar behavior, minimal custom chrome. |
| Icons | SF Symbols throughout. |
| Motion | Subtle — streaming text cursor blink, smooth panel collapse, no gratuitous animation. |

### Mode

- Default: Dark mode.
- Respect system appearance toggle (Light mode supported but dark is the design target).

## Information Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│ Toolbar: session title · cwd breadcrumb · model badge                   │
├──────────┬──────────────────────────────────────────┬───────────────────┤
│ Sidebar  │ Main Content                             │ Right Panel       │
│          │                                          │                   │
│ Sessions │ [Chat view | Agents view | Settings]     │ Tool calls        │
│ Agents   │                                          │ Thinking stream   │
│ Settings │                                          │ Plan checklist    │
│          │                                          │                   │
└──────────┴──────────────────────────────────────────┴───────────────────┘
```

Sidebar width: ~220–260pt, collapsible.
Right panel width: ~280–340pt, collapsible (keyboard shortcut nice-to-have).

## Screen Specifications

### Sessions (Sidebar Section)

- List of persisted sessions sorted by `updatedAt` descending.
- Each row: title, cwd basename, agent name (if any), relative timestamp.
- Context menu: Rename, Delete, Duplicate session.
- Footer: "+ New Session" button.
- Selected session highlights; drives main chat content.

### Chat (Main — Default)

**Canvas (center pane):**

- Deeper `canvasBackground` than side rails; subtle focus border on the content column.
- Empty state: centered contextual prompt ("What should we build in {project}?"), no illustration.
- Scrollable transcript when messages exist.

**Floating composer (bottom of canvas):**

- Centered elevated input card (~640pt max width) with permission mode pill, model picker, attach stub, voice stub, compact send.
- Context bar directly below input: project folder, agent, work mode (stub), git branch.
- Placeholder: "Ask Grok…"
- Keyboard: Return = send, Shift+Return = newline.

**Message area:**

- User messages: right-aligned or distinct background bubble.
- Assistant messages: left-aligned, full-width text, markdown rendering (code blocks, inline code, lists).
- Streaming indicator on active assistant message.

**Status treatment:**

- Top banner: grok not found, auth checking, not authenticated only.
- Dismissible toast overlay: runtime errors, connection lost, resume failed (humanized messages).

### Right Panel (Chat Context)

Quick-action cards at top (Files, Browser, Review, Terminal — stubs where not yet implemented), then live activity when present:

Three stacked activity sections when streaming or data exists:

#### 1. Activity (Tool Calls)

- Reverse-chronological or chronological log of tool invocations.
- Each entry: tool icon, name, status pill (pending / running / done / error), duration.
- Expandable detail for arguments and truncated result.
- Subagent calls indented or badged "subagent".

#### 2. Thinking

- Collapsible section; auto-expands while thoughts stream.
- Monospaced, muted text color.
- Auto-collapses when turn completes (user can expand).
- "Thinking…" shimmer while active.

#### 3. Plan

- Checklist UI from `plan` events.
- States: pending (empty circle), in_progress (partial), completed (checkmark), cancelled (strikethrough).
- Section hidden when no plan active.

### Agents (Main)

- Grid of agent cards (2–3 columns depending on width).
- Card: name, description (2-line clamp), source badge, model tag.
- Primary action: "Edit" or "View" (built-in).
- Secondary: Chat, Duplicate, Delete (overflow menu).
- Top bar: "+ New Agent" button, search/filter field.
- Clicking card opens editor (split view or full-screen editor on narrow widths).

### Agent Editor (Main sub-view)

- Split: left = frontmatter form fields, right = prompt markdown editor (or stacked on narrow).
- Toggle: "Raw YAML" for power users.
- Bottom bar: Cancel, Save (disabled until valid), "Save & Chat" (optional shortcut).
- Validation errors inline under fields.

### Settings (Main)

- Grouped form sections per authentication-and-settings doc.
- grok path row: text field + "Browse…" + "Test" button.
- Login status row with sign in/out buttons.
- Standard macOS preferences layout (no custom tab bar within settings).

## Interaction Patterns

| Pattern | Behavior |
|---------|----------|
| New session | Sidebar "+" or Cmd+N; opens fresh chat with defaults. |
| Send message | Click send or Return. |
| Stop generation | Esc or Stop button in input bar (if supported). |
| Collapse right panel | Click panel toggle or drag divider to zero. |
| Folder picker | NSOpenPanel restricted to directories; remembers last picker location. |
| Destructive actions | Native alert sheet with confirmation. |

## Empty & Loading States

| Context | Treatment |
|---------|-----------|
| No sessions | Illustration-free; text + "New Session" CTA. |
| No agents (user) | "Create Agent" CTA; still list built-in. |
| Loading inspect | Skeleton cards in Agents screen. |
| Streaming | Partial text visible; input disabled or queued. |
| Auth checking | Subtle spinner in settings status row. |

## Accessibility

- Full keyboard navigation for sidebar and chat input.
- VoiceOver labels on tool call status pills.
- Minimum contrast WCAG AA for text on dark backgrounds.
- Respect Dynamic Type where feasible (chat may cap at xl to preserve density).

## Out of Scope (UX)

- iOS/iPadOS companion.
- Custom themes beyond light/dark system.
- Embedded terminal emulator (grok handles terminal tools internally).
- Drag-and-drop file attachments in v1.