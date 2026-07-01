import XCTest
@testable import GrokAgentManager

final class GitBranchServiceTests: XCTestCase {
    func testReturnsNilForNonGitDirectory() async {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("grok-ui-git-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)

        let branch = await GitBranchService.currentBranch(cwd: temp)
        XCTAssertNil(branch)
    }
}