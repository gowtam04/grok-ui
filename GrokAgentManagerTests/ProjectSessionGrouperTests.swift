import XCTest
@testable import GrokAgentManager

final class ProjectSessionGrouperTests: XCTestCase {
    func testGroupsSessionsByProjectPath() {
        let older = ChatSession(
            cwdPath: "/tmp/oak",
            modelId: "grok-build",
            title: "Older",
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let newer = ChatSession(
            cwdPath: "/tmp/oak",
            modelId: "grok-build",
            title: "Newer",
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        let other = ChatSession(
            cwdPath: "/tmp/acs",
            modelId: "grok-build",
            title: "ACS task",
            updatedAt: Date(timeIntervalSince1970: 50)
        )

        let groups = ProjectSessionGrouper.group([older, newer, other])

        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].projectName, "oak")
        XCTAssertEqual(groups[0].sessions.map(\.title), ["Newer", "Older"])
        XCTAssertEqual(groups[1].projectName, "acs")
    }

    func testFilterMatchesTitleCwdAndAgent() {
        let session = ChatSession(
            cwdPath: "/tmp/oak",
            modelId: "grok-build",
            agentName: "reviewer",
            title: "Refactor sidebar"
        )

        XCTAssertEqual(ProjectSessionGrouper.filter([session], query: "sidebar").count, 1)
        XCTAssertEqual(ProjectSessionGrouper.filter([session], query: "oak").count, 1)
        XCTAssertEqual(ProjectSessionGrouper.filter([session], query: "reviewer").count, 1)
        XCTAssertEqual(ProjectSessionGrouper.filter([session], query: "missing").count, 0)
    }

    func testPinnedPathWithoutSessionsAppearsAsEmptyGroup() {
        let groups = ProjectSessionGrouper.group([], pinnedPaths: ["/tmp/new-project"])

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].projectName, "new-project")
        XCTAssertEqual(groups[0].sessions, [])
    }

    func testPinnedPathMergesWithExistingSessions() {
        let session = ChatSession(
            cwdPath: "/tmp/oak",
            modelId: "grok-build",
            title: "Refactor"
        )

        let groups = ProjectSessionGrouper.group([session], pinnedPaths: ["/tmp/oak", "/tmp/empty"])

        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].projectName, "oak")
        XCTAssertEqual(groups[0].sessions.count, 1)
        XCTAssertEqual(groups[1].projectName, "empty")
        XCTAssertEqual(groups[1].sessions, [])
    }

    func testPinnedOnlyGroupsFollowPinnedOrder() {
        let groups = ProjectSessionGrouper.group(
            [],
            pinnedPaths: ["/tmp/second", "/tmp/first"]
        )

        XCTAssertEqual(groups.map(\.projectName), ["second", "first"])
    }

    func testNormalizePathStandardizesFileURL() {
        let normalized = ProjectSessionGrouper.normalizePath("/tmp/oak/")
        XCTAssertFalse(normalized.hasSuffix("/"))
    }

    func testLayoutSeparatesChatsFromProjects() {
        let chatSession = ChatSession(
            cwdPath: "/tmp/default",
            modelId: "grok-build",
            title: "General chat",
            updatedAt: Date(timeIntervalSince1970: 300)
        )
        let projectSession = ChatSession(
            cwdPath: "/tmp/oak",
            modelId: "grok-build",
            title: "Project task",
            updatedAt: Date(timeIntervalSince1970: 100)
        )

        let layout = ProjectSessionGrouper.layout(
            [chatSession, projectSession],
            pinnedPaths: ["/tmp/default", "/tmp/empty"],
            chatsCwdPath: "/tmp/default"
        )

        XCTAssertEqual(layout.projects.count, 2)
        XCTAssertEqual(layout.projects[0].projectName, "oak")
        XCTAssertEqual(layout.projects[1].projectName, "empty")
        XCTAssertTrue(layout.chats.isChats)
        XCTAssertEqual(layout.chats.projectName, "Chats")
        XCTAssertEqual(layout.chats.sessions.map(\.title), ["General chat"])
    }

    func testLayoutExcludesChatsPathFromPinnedProjects() {
        let layout = ProjectSessionGrouper.layout(
            [],
            pinnedPaths: ["/tmp/default", "/tmp/oak"],
            chatsCwdPath: "/tmp/default"
        )

        XCTAssertEqual(layout.projects.map(\.projectName), ["oak"])
        XCTAssertEqual(layout.chats.projectName, "Chats")
        XCTAssertTrue(layout.chats.sessions.isEmpty)
    }
}