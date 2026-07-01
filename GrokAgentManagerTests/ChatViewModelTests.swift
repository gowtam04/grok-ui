import XCTest
@testable import GrokAgentManager

/// Phase 3 contract: in-memory `ChatViewModel` gates send, tracks streaming state, and assembles assistant text from `StreamEvent`s.
///
/// **Phase 3 message model:** `ChatViewModel.messages` uses an in-memory `ChatMessage` struct (view-layer only).
/// It is not a SwiftData `@Model`. Phase 4 will migrate persistence to SwiftData-backed models while keeping
/// this view model as the streaming/UI adapter over stored messages.
@MainActor
final class ChatViewModelTests: XCTestCase {

    private func makeViewModel(
        grokAvailable: Bool = true,
        cwd: URL? = URL(fileURLWithPath: "/tmp/test-project", isDirectory: true),
        isAuthenticated: Bool = true
    ) -> ChatViewModel {
        ChatViewModel(grokAvailable: grokAvailable, cwd: cwd, isAuthenticated: isAuthenticated)
    }

    // MARK: - canSend gating

    func testCanSendFalseWhenInputEmpty() {
        let viewModel = makeViewModel()
        viewModel.inputText = ""

        XCTAssertFalse(viewModel.canSend)
    }

    func testCanSendFalseWhenInputWhitespaceOnly() {
        let viewModel = makeViewModel()
        viewModel.inputText = "   \n\t  "

        XCTAssertFalse(viewModel.canSend)
    }

    func testCanSendTrueWhenTextPresentAndNotStreaming() {
        let viewModel = makeViewModel()
        viewModel.inputText = "Explain this codebase"

        XCTAssertTrue(viewModel.canSend)
    }

    func testCanSendFalseWhileStreaming() {
        let viewModel = makeViewModel()
        viewModel.inputText = "Follow-up question"
        viewModel.isStreaming = true

        XCTAssertFalse(viewModel.canSend)
    }

    func testCanSendFalseWhenCwdNotSet() {
        let viewModel = makeViewModel(cwd: nil)
        viewModel.inputText = "Hello"

        XCTAssertFalse(viewModel.canSend)
    }

    func testCanSendFalseWhenGrokUnavailableEvenWithValidInput() {
        let viewModel = makeViewModel(grokAvailable: false)
        viewModel.inputText = "Hello"

        XCTAssertFalse(viewModel.canSend)
    }

    func testCanSendFalseWhenNotAuthenticated() {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hello"
        viewModel.isAuthenticated = false

        XCTAssertFalse(viewModel.canSend)
    }

    func testCanSendFalseWhileAuthChecking() {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hello"
        viewModel.isAuthenticated = true
        viewModel.isAuthChecking = true

        XCTAssertFalse(viewModel.canSend)
    }

    func testCanSendTrueWhenAuthenticatedAndGrokAvailable() {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hello"
        viewModel.isAuthenticated = true

        XCTAssertTrue(viewModel.canSend)
    }

    func testBannerShowsNotAuthenticatedWhenGrokAvailableButNotSignedIn() {
        let viewModel = makeViewModel(grokAvailable: true)
        viewModel.isAuthenticated = false

        XCTAssertEqual(viewModel.banner, .notAuthenticated)
    }

    func testBannerNilWhenAuthenticated() {
        let viewModel = makeViewModel(grokAvailable: true)
        viewModel.isAuthenticated = true

        XCTAssertNil(viewModel.banner)
    }

    // MARK: - banner

    func testBannerShowsGrokNotFoundWhenGrokUnavailable() {
        let viewModel = makeViewModel(grokAvailable: false)

        XCTAssertEqual(viewModel.banner, .grokNotFound)
    }

    func testBannerNilWhenGrokAvailable() {
        let viewModel = makeViewModel(grokAvailable: true)

        XCTAssertNil(viewModel.banner)
    }

    // MARK: - send()

    func testSendAppendsUserMessageAndSetsStreaming() async {
        let viewModel = makeViewModel()
        viewModel.inputText = "  What does this module do?  "

        await viewModel.send()

        XCTAssertEqual(viewModel.messages.count, 2)
        XCTAssertEqual(viewModel.messages[0].role, .user)
        XCTAssertEqual(viewModel.messages[0].content, "What does this module do?")
        XCTAssertFalse(viewModel.messages[0].isStreaming)

        XCTAssertEqual(viewModel.messages[1].role, .assistant)
        XCTAssertEqual(viewModel.messages[1].content, "")
        XCTAssertTrue(viewModel.messages[1].isStreaming)

        XCTAssertTrue(viewModel.isStreaming)
        XCTAssertEqual(viewModel.inputText, "")
    }

    func testSendNoOpWhenCanSendIsFalse() async {
        let viewModel = makeViewModel(cwd: nil)
        viewModel.inputText = "Should not send"

        await viewModel.send()

        XCTAssertTrue(viewModel.messages.isEmpty)
        XCTAssertFalse(viewModel.isStreaming)
        XCTAssertEqual(viewModel.inputText, "Should not send")
    }

    // MARK: - stream event handling

    func testMessageChunkAppendsToCurrentAssistantMessage() async {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hi"
        await viewModel.send()

        viewModel.receiveStreamEvent(.messageChunk("Hello"))
        viewModel.receiveStreamEvent(.messageChunk(" world"))

        XCTAssertEqual(viewModel.messages.count, 2)
        XCTAssertEqual(viewModel.messages[1].role, .assistant)
        XCTAssertEqual(viewModel.messages[1].content, "Hello world")
        XCTAssertTrue(viewModel.messages[1].isStreaming)
    }

    func testMessageChunkIncrementsStreamRevision() async {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hi"
        await viewModel.send()

        XCTAssertEqual(viewModel.streamRevision, 0)

        viewModel.receiveStreamEvent(.messageChunk("Hello"))
        viewModel.receiveStreamEvent(.messageChunk(" world"))

        XCTAssertEqual(viewModel.streamRevision, 2)
    }

    func testTurnCompleteFinishesStreamingOnAssistantMessage() async {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hi"
        await viewModel.send()
        viewModel.receiveStreamEvent(.messageChunk("Done"))

        viewModel.receiveStreamEvent(.turnComplete(stopReason: nil))

        XCTAssertFalse(viewModel.isStreaming)
        XCTAssertEqual(viewModel.messages[1].content, "Done")
        XCTAssertFalse(viewModel.messages[1].isStreaming)
    }

    func testThoughtChunkDoesNotModifyMessages() async {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hi"
        await viewModel.send()

        viewModel.receiveStreamEvent(.thoughtChunk("thinking deeply"))

        XCTAssertEqual(viewModel.messages[1].content, "")
    }

    func testCanSendFalseWhenConnectionLost() {
        let viewModel = makeViewModel()
        viewModel.inputText = "Retry"
        viewModel.showConnectionLost(message: "process exited")

        XCTAssertFalse(viewModel.canSend)
    }

    func testErrorEventSurfacesBannerAndStopsStreaming() async {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hi"
        await viewModel.send()

        viewModel.receiveStreamEvent(.error(.connectionFailed("stdout closed")))

        XCTAssertFalse(viewModel.isStreaming)
        XCTAssertEqual(viewModel.banner, .connectionLost("stdout closed"))
        XCTAssertFalse(viewModel.messages[1].isStreaming)
    }

    func testFullSendAndStreamSequenceAssemblesAssistantReply() async {
        let viewModel = makeViewModel()
        viewModel.inputText = "Hi"

        await viewModel.send()

        viewModel.receiveStreamEvent(.messageChunk("Hey"))
        viewModel.receiveStreamEvent(.messageChunk(" there"))
        viewModel.receiveStreamEvent(.turnComplete(stopReason: nil))

        XCTAssertEqual(viewModel.messages.count, 2)
        XCTAssertEqual(viewModel.messages[0].content, "Hi")
        XCTAssertEqual(viewModel.messages[1].content, "Hey there")
        XCTAssertFalse(viewModel.isStreaming)
    }

    func testLoadMessagesRestoresPersistedMessagesAfterEmptyViewModel() {
        let viewModel = makeViewModel()
        let session = ChatSession(cwdPath: "/tmp/demo", modelId: "grok-build")
        let user = ChatMessage(role: .user, content: "Hello", session: session, turnIndex: 0)
        let assistant = ChatMessage(role: .assistant, content: "", session: session, turnIndex: 0)
        session.messages = [user, assistant]

        viewModel.loadMessages(from: session.sortedMessages)

        XCTAssertEqual(viewModel.messages.count, 2)
        XCTAssertEqual(viewModel.messages[0].content, "Hello")
        XCTAssertEqual(viewModel.messages[1].role, .assistant)
    }

    // MARK: - cwd

    func testSettingCwdEnablesSendWhenOtherGatesPass() {
        let viewModel = makeViewModel(cwd: nil)
        viewModel.inputText = "Ready"
        XCTAssertFalse(viewModel.canSend)

        viewModel.cwd = URL(fileURLWithPath: "/Users/test/Projects/demo", isDirectory: true)

        XCTAssertTrue(viewModel.canSend)
    }
}