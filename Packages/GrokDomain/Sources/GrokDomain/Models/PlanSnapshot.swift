import Foundation

/// A single plan checklist item.
public struct PlanItem: Codable, Equatable, Sendable {
    public var id: String
    public var content: String
    public var status: PlanItemStatus

    public init(id: String, content: String, status: PlanItemStatus) {
        self.id = id
        self.content = content
        self.status = status
    }
}

/// Latest plan checklist for a session (replaced wholesale on each plan event).
public struct PlanSnapshot: Codable, Equatable, Sendable {
    public var items: [PlanItem]

    public init(items: [PlanItem]) {
        self.items = items
    }
}
