import Foundation
import Observation

@MainActor
@Observable
final class SessionCoordinator {
    var cwd: URL?
    var selectedAgentName: String?
    var liveThought = ""

    private let chatViewModel: ChatViewModel
    private let transport: SessionTransport
    private let debugLogging: Bool
    private nonisolated(unsafe) var eventTask: Task<Void, Never>?

    init(chatViewModel: ChatViewModel, transport: SessionTransport, debugLogging: Bool = false) {
        self.chatViewModel = chatViewModel
        self.transport = transport
        self.debugLogging = debugLogging
        startEventConsumption()
    }

    deinit {
        eventTask?.cancel()
    }

    func createNewSession(cwd: URL, agent: String?, model: String) async throws {
        try await transport.connect()
        _ = try await transport.createSession(cwd: cwd, agentName: agent, model: model)
        self.cwd = cwd
        selectedAgentName = agent
        chatViewModel.cwd = cwd
    }

    func sendMessage(_ text: String) async throws {
        guard cwd != nil else {
            throw SessionCoordinatorError.noActiveSession
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        chatViewModel.messages.append(ChatMessage(
            id: UUID(),
            role: .user,
            content: trimmed,
            isStreaming: false
        ))
        chatViewModel.messages.append(ChatMessage(
            id: UUID(),
            role: .assistant,
            content: "",
            isStreaming: true
        ))
        chatViewModel.isStreaming = true
        chatViewModel.inputText = ""

        try await transport.sendPrompt(text)
    }

    private func startEventConsumption() {
        eventTask = Task { @MainActor in
            for await event in transport.events {
                handleEvent(event)
            }
        }
    }

    private func handleEvent(_ event: StreamEvent) {
        switch event {
        case .thoughtChunk(let chunk):
            liveThought += chunk
            chatViewModel.receiveStreamEvent(event)

        case .turnComplete:
            liveThought = ""
            chatViewModel.receiveStreamEvent(event)

        case .error(.malformedJSON(line: let line)):
            if debugLogging {
                print("[SessionCoordinator] malformed JSON line: \(line)")
            }
            chatViewModel.receiveStreamEvent(event)

        default:
            chatViewModel.receiveStreamEvent(event)
        }
    }
}