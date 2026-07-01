import Foundation
import SwiftData

@Model
final class ToolCallEvent {
    @Attribute(.unique) var id: UUID
    var grokToolCallId: String?
    var toolName: String
    var title: String?
    var status: ToolCallStatus
    var inputSummary: String?
    var outputSummary: String?
    var isSubagent: Bool
    var startedAt: Date
    var completedAt: Date?
    var turnIndex: Int
    var session: ChatSession?

    init(
        id: UUID = UUID(),
        session: ChatSession,
        toolName: String,
        status: ToolCallStatus,
        turnIndex: Int,
        grokToolCallId: String? = nil,
        title: String? = nil,
        inputSummary: String? = nil,
        outputSummary: String? = nil,
        isSubagent: Bool = false,
        startedAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.session = session
        self.toolName = toolName
        self.status = status
        self.turnIndex = turnIndex
        self.grokToolCallId = grokToolCallId
        self.title = title
        self.inputSummary = inputSummary
        self.outputSummary = outputSummary
        self.isSubagent = isSubagent
        self.startedAt = startedAt
        self.completedAt = completedAt
    }
}