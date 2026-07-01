import Foundation
import SwiftData

@Model
final class PlanEntry {
    @Attribute(.unique) var id: UUID
    var content: String
    var status: PlanItemStatus
    var sortOrder: Int
    var turnIndex: Int
    var session: ChatSession?

    init(
        id: UUID = UUID(),
        session: ChatSession,
        content: String,
        status: PlanItemStatus,
        sortOrder: Int,
        turnIndex: Int
    ) {
        self.id = id
        self.session = session
        self.content = content
        self.status = status
        self.sortOrder = sortOrder
        self.turnIndex = turnIndex
    }
}