import Foundation
import GrokDomain

/// Reduces `StreamEvent` into activity-panel state: tools, thinking, plan.
@MainActor
@Observable
final class ActivityPanelModel {
    // MARK: - State

    /// Tool calls for the current turn / session (order of first appearance).
    private(set) var toolCalls: [ToolCallRecord] = []
    /// Accumulated thought text for the current turn.
    private(set) var thinkingText: String = ""
    /// Latest plan checklist (nil when none received).
    private(set) var plan: PlanSnapshot?
    /// Whether a turn is actively streaming.
    private(set) var isTurnActive = false
    /// Thinking disclosure: auto-expands while thoughts stream; collapses after turn.
    var isThinkingExpanded = false
    /// User override — when true, keep thinking open after turn complete.
    var thinkingPinnedOpen = false

    // MARK: - Derived

    var hasContent: Bool {
        !toolCalls.isEmpty || !thinkingText.isEmpty || !(plan?.items.isEmpty ?? true)
    }

    var hasThinking: Bool {
        !thinkingText.isEmpty
    }

    var hasPlan: Bool {
        guard let plan else { return false }
        return !plan.items.isEmpty
    }

    var runningToolCount: Int {
        toolCalls.filter { $0.status == .running || $0.status == .pending }.count
    }

    var completedToolCount: Int {
        toolCalls.filter { $0.status == .complete || $0.status == .error }.count
    }

    // MARK: - Event reduction

    func handle(_ event: StreamEvent) {
        switch event {
        case .turnStarted:
            isTurnActive = true
            // Fresh turn keeps prior tools/plan for continuity within the session;
            // thinking resets so the section reflects the current turn.
            thinkingText = ""
            if !thinkingPinnedOpen {
                isThinkingExpanded = false
            }

        case .agentThoughtChunk(let chunk):
            thinkingText += chunk
            if !thinkingText.isEmpty {
                isThinkingExpanded = true
            }

        case .toolCall(let record):
            upsertTool(record)

        case .toolCallUpdate(let record):
            upsertTool(record)

        case .plan(let snapshot):
            plan = snapshot

        case .turnComplete:
            isTurnActive = false
            if !thinkingPinnedOpen {
                isThinkingExpanded = false
            }

        case .failed:
            isTurnActive = false
            if !thinkingPinnedOpen {
                isThinkingExpanded = false
            }

        case .agentMessageChunk, .permissionRequest, .transport, .warning:
            break
        }
    }

    /// Clears panel when switching sessions.
    func reset() {
        toolCalls = []
        thinkingText = ""
        plan = nil
        isTurnActive = false
        isThinkingExpanded = false
        thinkingPinnedOpen = false
    }

    /// Restore persisted activity when resuming a session (ADR-006 history).
    func restore(toolCalls: [ToolCallRecord], thinkingText: String, plan: PlanSnapshot?) {
        self.toolCalls = toolCalls
        self.thinkingText = thinkingText
        self.plan = plan
        self.isTurnActive = false
        self.isThinkingExpanded = false
        self.thinkingPinnedOpen = false
    }

    /// Called when user sends a new prompt — soft-reset thinking, keep tools/plan history.
    func prepareForSend() {
        thinkingText = ""
        if !thinkingPinnedOpen {
            isThinkingExpanded = false
        }
    }

    func toggleThinkingExpanded() {
        isThinkingExpanded.toggle()
        thinkingPinnedOpen = isThinkingExpanded
    }

    // MARK: - Private

    private func upsertTool(_ record: ToolCallRecord) {
        if let index = toolCalls.firstIndex(where: { $0.id == record.id }) {
            toolCalls[index] = merge(existing: toolCalls[index], update: record)
        } else {
            toolCalls.append(record)
        }
    }

    /// Prefer non-nil fields from the update so partial updates don't wipe summaries.
    private func merge(existing: ToolCallRecord, update: ToolCallRecord) -> ToolCallRecord {
        ToolCallRecord(
            id: update.id,
            name: update.name.isEmpty ? existing.name : update.name,
            status: update.status,
            argumentsSummary: update.argumentsSummary ?? existing.argumentsSummary,
            resultSummary: update.resultSummary ?? existing.resultSummary,
            isSubagent: update.isSubagent || existing.isSubagent,
            parentToolCallId: update.parentToolCallId ?? existing.parentToolCallId,
            startedAt: update.startedAt ?? existing.startedAt,
            updatedAt: update.updatedAt ?? existing.updatedAt,
            durationMs: update.durationMs ?? existing.durationMs
        )
    }
}
