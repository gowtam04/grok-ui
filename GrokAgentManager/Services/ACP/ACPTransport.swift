import Foundation

enum ACPTransportError: Error, Equatable {
    case launchFailed(String)
    case notInitialized
}

final class ACPTransport: SessionTransport {
    private let grokURL: URL
    private let autoApprove: Bool
    private let debugLogging: Bool
    private weak var permissionHandler: ACPPermissionHandler?

    private var process: Process?
    private var client: ACPClient?
    private var storedModel = "grok-build"
    private var isInitialized = false
    private var isShuttingDown = false

    private var notificationTask: Task<Void, Never>?
    private var stderrTask: Task<Void, Never>?
    private var eventContinuation: AsyncStream<StreamEvent>.Continuation?
    let events: AsyncStream<StreamEvent>

    private(set) var grokSessionId: String?

    init(
        grokURL: URL,
        model: String = "grok-build",
        autoApprove: Bool = true,
        debugLogging: Bool = false,
        permissionHandler: ACPPermissionHandler? = nil
    ) {
        self.grokURL = grokURL
        self.storedModel = model
        self.autoApprove = autoApprove
        self.debugLogging = debugLogging
        self.permissionHandler = permissionHandler

        var capturedContinuation: AsyncStream<StreamEvent>.Continuation?
        events = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        eventContinuation = capturedContinuation
    }

    static func buildSpawnArguments(model: String, autoApprove: Bool) -> [String] {
        var arguments = ["agent"]
        if autoApprove {
            arguments.append("--always-approve")
        }
        if !model.isEmpty {
            arguments.append(contentsOf: ["--model", model])
        }
        arguments.append("stdio")
        return arguments
    }

    func connect() async throws {
        guard !isInitialized else { return }
        isShuttingDown = false

        let process = Process()
        process.executableURL = grokURL
        process.arguments = Self.buildSpawnArguments(model: storedModel, autoApprove: autoApprove)

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw ACPTransportError.launchFailed(error.localizedDescription)
        }

        let permissionHandler = self.permissionHandler
        let client = ACPClient(
            process: process,
            stdinHandle: stdinPipe.fileHandleForWriting,
            stdoutHandle: stdoutPipe.fileHandleForReading,
            debugLogging: debugLogging,
            onMalformedLine: { [weak self] line in
                self?.eventContinuation?.yield(.error(.malformedJSON(line: line)))
            },
            onProcessTerminated: { [weak self] in
                guard let self, !self.isShuttingDown else { return }
                self.eventContinuation?.yield(.error(.connectionFailed("ACP process exited")))
            },
            onPermissionRequest: { id, params in
                guard let permissionHandler else {
                    return RequestPermissionResult(outcome: .cancelled)
                }
                return await permissionHandler.handleACPRequest(id: id, params: params)
            }
        )

        self.process = process
        self.client = client

        startStderrDrain(stderrHandle: stderrPipe.fileHandleForReading)
        startNotificationPump(client: client)

        _ = try await client.initialize()
        isInitialized = true
    }

    func createSession(cwd: URL, agentName: String?, model: String) async throws -> String {
        try await ensureConnected()
        storedModel = model

        let meta = agentName.map { SessionNewMeta(agentProfile: $0) }
        let params = SessionNewParams(
            cwd: cwd.path,
            mcpServers: [],
            meta: meta
        )

        guard let client else { throw ACPTransportError.notInitialized }

        let result: SessionNewResult = try await client.request(method: "session/new", params: params)
        grokSessionId = result.sessionId
        return result.sessionId
    }

    func loadSession(grokSessionId: String, cwd: URL) async throws {
        try await ensureConnected()

        let params = SessionLoadParams(
            sessionId: grokSessionId,
            cwd: cwd.path,
            mcpServers: []
        )

        guard let client else { throw ACPTransportError.notInitialized }

        let _: SessionLoadResult = try await client.request(method: "session/load", params: params)
        self.grokSessionId = grokSessionId
    }

    func sendPrompt(_ text: String) async throws {
        try await ensureConnected()

        guard let client, let sessionId = grokSessionId else {
            throw SessionCoordinatorError.grokSessionNotAttached
        }

        let promptResult = try await client.sendPrompt(sessionId: sessionId, text: text)
        eventContinuation?.yield(.turnComplete(stopReason: promptResult.stopReason))
    }

    func disconnect() {
        isShuttingDown = true
        notificationTask?.cancel()
        notificationTask = nil
        stderrTask?.cancel()
        stderrTask = nil

        if let client {
            Task { await client.shutdown() }
        }

        process = nil
        client = nil
        isInitialized = false
        grokSessionId = nil
    }

    func shutdown() {
        disconnect()
        eventContinuation?.finish()
        eventContinuation = nil
    }

    // MARK: - Private

    private func ensureConnected() async throws {
        if !isInitialized {
            try await connect()
        }
    }

    private func startNotificationPump(client: ACPClient) {
        notificationTask?.cancel()
        notificationTask = Task {
            let stream = await client.notifications
            for await notification in stream {
                guard !Task.isCancelled else { return }

                switch notification {
                case .sessionUpdate(let update):
                    for event in ACPStreamParser.streamEvents(from: update) {
                        eventContinuation?.yield(event)
                    }

                case .other:
                    break
                }
            }

        }
    }

    private func startStderrDrain(stderrHandle: FileHandle) {
        stderrTask?.cancel()
        stderrTask = Task {
            while !Task.isCancelled {
                let data = stderrHandle.availableData
                if data.isEmpty { break }

                if debugLogging, let text = String(data: data, encoding: .utf8), !text.isEmpty {
                    print("[ACPTransport] stderr: \(text)")
                }
            }
        }
    }
}