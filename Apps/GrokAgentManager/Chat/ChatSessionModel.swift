import Foundation
import GrokBridge
import GrokDomain
import GrokStorage

/// Binds UI transcript state to `SessionRuntime.events` and session persistence.
@MainActor
@Observable
final class ChatSessionModel {
    // MARK: - Identity & metadata

    private(set) var sessionId: UUID = UUID()
    var title: String = "New Session"
    private(set) var createdAt: Date = Date()
    private(set) var updatedAt: Date = Date()
    var grokSessionId: String?

    // MARK: - Transcript & composer

    var messages: [Message] = []
    var draft: String = ""
    var isStreaming = false
    /// Light thinking stream kept for transcript strip (also mirrored into activity panel).
    var thinkingText: String = ""
    var showThinking = false

    // MARK: - Activity panel

    let activity = ActivityPanelModel()

    // MARK: - Session context

    /// Project working directory (`cwd`). Required before send.
    var cwd: String?
    /// Optional agent profile name (`--agent`).
    var agentName: String?
    /// Optional model override.
    var model: String?
    /// Available agents for the dropdown (from inventory).
    var availableAgents: [AgentProfile] = []

    /// Resolved absolute path to grok (cached after first resolve).
    private(set) var grokPath: String?
    private(set) var hasSentFirstPrompt = false
    /// Bound transport (ACP preferred when available).
    private(set) var transportKind: TransportKind?

    /// True when history was loaded from disk and the process has not been (re)started yet.
    private(set) var isResumedHistory = false
    /// Show subtle “History restored · new agent context” badge (ADR-006).
    var showResumeBadge: Bool {
        isResumedHistory && hasSentFirstPrompt && !messages.isEmpty
    }

    // MARK: - Callbacks for app chrome

    var onBanner: ((String?) -> Void)?
    var onToast: ((UserFacingError) -> Void)?
    /// Fired after transcript / metadata mutates so the coordinator can debounce-save.
    var onSessionMutated: ((Session) -> Void)?

    // MARK: - Runtime recovery

    /// True after a process/stream failure; UI offers Restart.
    private(set) var needsRestart = false
    /// Last failure detail for banners / restart copy.
    private(set) var lastFailureMessage: String?

    // MARK: - Dependencies

    private let services: AppServices
    private var eventTask: Task<Void, Never>?
    private var streamingAssistantID: UUID?
    private var isBound = false
    private var saveTask: Task<Void, Never>?

    init(services: AppServices) {
        self.services = services
        applyDefaultsFromSettings()
        bindEventsIfNeeded()
    }

    // MARK: - Derived

    /// `cwd` is non-empty and points at an existing directory.
    var isCwdValid: Bool {
        guard let cwd, !cwd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: cwd, isDirectory: &isDir) && isDir.boolValue
    }

    /// Soft warning shown near the composer when the folder is missing/invalid.
    var cwdWarning: String? {
        guard let cwd else {
            return "Choose a project folder before sending."
        }
        let trimmed = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Choose a project folder before sending."
        }
        if !isCwdValid {
            return "Project folder is missing or invalid. Pick a different folder."
        }
        return nil
    }

    var canSend: Bool {
        guard !isStreaming else { return false }
        guard isCwdValid else { return false }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty
    }

    var projectDisplayName: String {
        guard let cwd, !cwd.isEmpty else { return "No folder" }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }

    /// Agent + cwd locked after first successful prompt (ADR-008).
    var isContextLocked: Bool {
        hasSentFirstPrompt
    }

    var agentDisplayName: String {
        agentName ?? "Default"
    }

    // MARK: - Lifecycle

    func applyDefaultsFromSettings() {
        let settings = services.settings
        if cwd == nil || cwd?.isEmpty == true {
            cwd = settings.defaultCwd
        }
        if agentName == nil {
            agentName = settings.defaultAgentName
        }
        if model == nil {
            model = settings.defaultModel
        }
    }

    /// Replace chat state with a persisted session (resume history, lazy process).
    func load(session: Session) {
        cancelPendingSave()
        sessionId = session.id
        title = session.title
        createdAt = session.createdAt
        updatedAt = session.updatedAt
        grokSessionId = session.grokSessionId
        cwd = session.cwd.isEmpty ? services.settings.defaultCwd : session.cwd
        agentName = session.agentName
        model = session.model
        messages = session.messages
        thinkingText = session.thoughtText
        showThinking = !session.thoughtText.isEmpty
        hasSentFirstPrompt = session.hasSentFirstPrompt
        transportKind = session.transport
        isResumedHistory = session.hasSentFirstPrompt && !session.messages.isEmpty
        streamingAssistantID = nil
        isStreaming = false
        draft = ""
        clearFailureState()

        activity.restore(
            toolCalls: session.toolCalls,
            thinkingText: session.thoughtText,
            plan: session.plan
        )
    }

    /// Fresh draft session using current preferences.
    func resetToNewDraft(preselectedAgent: String? = nil) {
        cancelPendingSave()
        sessionId = UUID()
        title = "New Session"
        createdAt = Date()
        updatedAt = Date()
        grokSessionId = nil
        messages = []
        draft = ""
        isStreaming = false
        thinkingText = ""
        showThinking = false
        hasSentFirstPrompt = false
        transportKind = nil
        isResumedHistory = false
        streamingAssistantID = nil
        cwd = services.settings.defaultCwd
        agentName = preselectedAgent ?? services.settings.defaultAgentName
        model = services.settings.defaultModel
        clearFailureState()
        activity.reset()
        scheduleSave(immediate: true)
    }

    /// Domain snapshot for persistence.
    func makeSessionSnapshot(status: SessionStatus? = nil) -> Session {
        let resolvedStatus: SessionStatus
        if let status {
            resolvedStatus = status
        } else if isStreaming {
            resolvedStatus = .streaming
        } else if hasSentFirstPrompt {
            resolvedStatus = .idle
        } else {
            resolvedStatus = .draft
        }

        return Session(
            id: sessionId,
            grokSessionId: grokSessionId,
            title: title,
            cwd: cwd ?? services.settings.defaultCwd,
            agentName: agentName,
            model: model,
            transport: transportKind ?? .acp,
            status: resolvedStatus,
            messages: messages,
            toolCalls: activity.toolCalls,
            thoughtText: thinkingText,
            plan: activity.plan,
            createdAt: createdAt,
            updatedAt: updatedAt,
            hasSentFirstPrompt: hasSentFirstPrompt
        )
    }

    func scheduleSave(immediate: Bool = false) {
        updatedAt = Date()
        let snapshot = makeSessionSnapshot()
        onSessionMutated?(snapshot)

        saveTask?.cancel()
        if immediate {
            saveTask = Task { @MainActor [weak self] in
                guard let self else { return }
                await self.persist(snapshot)
            }
        } else {
            saveTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard let self, !Task.isCancelled else { return }
                await self.persist(self.makeSessionSnapshot())
            }
        }
    }

    private func persist(_ session: Session) async {
        do {
            try await services.sessionStore.save(session)
        } catch {
            onToast?(UserFacingError(
                title: "Couldn’t save session",
                message: error.localizedDescription
            ))
        }
    }

    private func cancelPendingSave() {
        saveTask?.cancel()
        saveTask = nil
    }

    // MARK: - Actions

    func pickProjectFolder() {
        if isContextLocked {
            onToast?(UserFacingError(
                title: "Folder locked",
                message: "Project folder can’t change after the first prompt. Start a new session to switch projects."
            ))
            return
        }
        let start = cwd ?? services.settings.lastFolderPickerPath ?? services.settings.defaultCwd
        let picked = FolderPicker.pickFolder(
            message: "Choose a project folder for this session",
            startingDirectory: start
        )
        guard let picked else { return }
        cwd = picked
        var settings = services.settings
        settings.lastFolderPickerPath = picked
        services.settings = settings
        scheduleSave(immediate: true)
    }

    func selectAgent(_ name: String?) {
        if isContextLocked {
            onToast?(UserFacingError(
                title: "Agent locked",
                message: "Agent can’t change after the first prompt. Start a new session to switch agents."
            ))
            return
        }
        agentName = name
        scheduleSave(immediate: true)
    }

    func send() async {
        guard !isStreaming else { return }
        if let warning = cwdWarning {
            onToast?(UserFacingError(
                title: "Project folder required",
                message: warning
            ))
            return
        }
        guard canSend, let cwd else { return }

        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        clearFailureState()

        do {
            let path = try await resolveGrokPathIfNeeded()
            let config = SessionLaunchConfig(
                grokPath: path,
                cwd: cwd,
                agentName: agentName,
                model: model,
                autoApproveTools: services.autoApproveTools,
                preferACP: services.preferACP
            )
            try await services.sessionCoordinator.ensureStarted(config: config)
            // Process started — history is no longer “waiting for first send” resume state.
            isResumedHistory = false
            bindEventsIfNeeded()

            appendUserMessage(prompt)
            if !hasSentFirstPrompt {
                hasSentFirstPrompt = true
                if title == "New Session" || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    title = Self.makeTitle(from: prompt)
                }
            }
            isStreaming = true
            thinkingText = ""
            showThinking = false
            activity.prepareForSend()
            beginAssistantPlaceholder()
            scheduleSave(immediate: true)

            try await services.sessionCoordinator.runtime.send(prompt: prompt)
        } catch {
            isStreaming = false
            finalizeStreamingAssistant(failed: true)
            markProcessFailed(error.localizedDescription)
            onToast?(UserFacingError.from(error))
            scheduleSave(immediate: true)
        }
    }

    /// Cancel the in-flight turn (Esc / Stop). Leaves the session ready for a new send.
    func stopStreaming() async {
        guard isStreaming else { return }
        await services.sessionCoordinator.stop()
        // Runtime synthesizes `.turnComplete` on cancel; still normalize UI if events raced.
        if isStreaming {
            isStreaming = false
            finalizeStreamingAssistant(failed: false)
            scheduleSave(immediate: true)
        }
    }

    /// Restart the underlying grok process after a crash / failed stream (keeps transcript).
    func restartProcess() async {
        guard isCwdValid, let cwd else {
            onToast?(UserFacingError(
                title: "Project folder required",
                message: cwdWarning ?? "Pick a project folder before restarting."
            ))
            return
        }
        do {
            let path = try await resolveGrokPathIfNeeded()
            let config = SessionLaunchConfig(
                grokPath: path,
                cwd: cwd,
                agentName: agentName,
                model: model,
                autoApproveTools: services.autoApproveTools,
                preferACP: services.preferACP
            )
            try await services.sessionCoordinator.restart(config: config)
            isResumedHistory = false
            bindEventsIfNeeded()
            clearFailureState()
            onBanner?("Session restarted — send a message to continue.")
        } catch {
            markProcessFailed(error.localizedDescription)
            onToast?(UserFacingError.from(error))
        }
    }

    // MARK: - Event binding

    private func bindEventsIfNeeded() {
        guard !isBound else { return }
        isBound = true
        let runtime = services.sessionCoordinator.runtime
        eventTask = Task { @MainActor [weak self] in
            for await event in runtime.events {
                self?.handle(event)
            }
        }
    }

    private func handle(_ event: StreamEvent) {
        // Always reduce into the activity panel first.
        activity.handle(event)

        switch event {
        case .turnStarted:
            isStreaming = true
            if streamingAssistantID == nil {
                beginAssistantPlaceholder()
            }

        case .agentMessageChunk(let chunk):
            appendToStreamingAssistant(chunk)
            scheduleSave()

        case .agentThoughtChunk(let chunk):
            thinkingText += chunk
            if !thinkingText.isEmpty {
                showThinking = true
            }
            scheduleSave()

        case .turnComplete:
            isStreaming = false
            finalizeStreamingAssistant(failed: false)
            if thinkingText.isEmpty {
                showThinking = false
            }
            scheduleSave(immediate: true)

        case .failed(let message):
            isStreaming = false
            finalizeStreamingAssistant(failed: true)
            markProcessFailed(message)
            scheduleSave(immediate: true)

        case .warning(let message):
            // Don't clobber an active crash-recovery banner with soft warnings.
            if !needsRestart {
                onBanner?(message)
            }

        case .transport(let kind):
            transportKind = kind

        case .toolCall, .toolCallUpdate, .plan:
            scheduleSave()

        case .permissionRequest:
            // Handled by ActivityPanelModel / phase 9 approve UI.
            break
        }
    }

    // MARK: - Message mutations

    private func appendUserMessage(_ text: String) {
        let message = Message(
            id: UUID(),
            role: .user,
            content: text,
            createdAt: Date(),
            isStreaming: false
        )
        messages.append(message)
    }

    private func beginAssistantPlaceholder() {
        let id = UUID()
        streamingAssistantID = id
        let message = Message(
            id: id,
            role: .assistant,
            content: "",
            createdAt: Date(),
            isStreaming: true
        )
        messages.append(message)
    }

    private func appendToStreamingAssistant(_ chunk: String) {
        guard let id = streamingAssistantID,
              let index = messages.firstIndex(where: { $0.id == id })
        else {
            beginAssistantPlaceholder()
            appendToStreamingAssistant(chunk)
            return
        }
        messages[index].content += chunk
        messages[index].isStreaming = true
    }

    private func finalizeStreamingAssistant(failed: Bool) {
        guard let id = streamingAssistantID,
              let index = messages.firstIndex(where: { $0.id == id })
        else {
            streamingAssistantID = nil
            return
        }
        messages[index].isStreaming = false
        if failed, messages[index].content.isEmpty {
            messages[index].content = "— response interrupted —"
        }
        streamingAssistantID = nil
    }

    private func resolveGrokPathIfNeeded() async throws -> String {
        if let grokPath { return grokPath }
        let resolved = try await services.resolveGrokPath()
        grokPath = resolved.path
        return resolved.path
    }

    private func markProcessFailed(_ message: String) {
        needsRestart = true
        lastFailureMessage = message
        let detail = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let banner = detail.isEmpty
            ? "Grok process stopped. Restart to continue this session."
            : "Grok process stopped: \(detail)"
        onBanner?(banner)
    }

    private func clearFailureState() {
        needsRestart = false
        lastFailureMessage = nil
    }

    private static func makeTitle(from prompt: String) -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 48 { return trimmed }
        let idx = trimmed.index(trimmed.startIndex, offsetBy: 48)
        return String(trimmed[..<idx]) + "…"
    }
}
