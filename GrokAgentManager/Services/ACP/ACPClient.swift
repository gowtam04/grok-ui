import Foundation

enum ACPClientError: Error, Equatable {
    case notConnected
    case encodingFailed
    case rpcError(code: Int, message: String)
    case processTerminated
    case invalidResponse
}

actor ACPClient {
    private let process: Process
    private let stdinHandle: FileHandle
    private let stdoutHandle: FileHandle
    private let debugLogging: Bool
    private let onMalformedLine: (@Sendable (String) -> Void)?
    private let onProcessTerminated: (@Sendable () -> Void)?
    private let onPermissionRequest: (@Sendable (ACPJSONRPCID, RequestPermissionParams) async -> RequestPermissionResult)?

    private var nextRequestID = 1
    private var pendingRequests: [ACPJSONRPCID: CheckedContinuation<Data, Error>] = [:]
    private var readTask: Task<Void, Never>?
    private var isShutdown = false

    private var parser = ACPStreamParser()
    private var notificationContinuation: AsyncStream<ACPNotificationEvent>.Continuation?
    let notifications: AsyncStream<ACPNotificationEvent>

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private let decoder = JSONDecoder()

    init(
        process: Process,
        stdinHandle: FileHandle,
        stdoutHandle: FileHandle,
        debugLogging: Bool = false,
        onMalformedLine: (@Sendable (String) -> Void)? = nil,
        onProcessTerminated: (@Sendable () -> Void)? = nil,
        onPermissionRequest: (@Sendable (ACPJSONRPCID, RequestPermissionParams) async -> RequestPermissionResult)? = nil
    ) {
        self.process = process
        self.stdinHandle = stdinHandle
        self.stdoutHandle = stdoutHandle
        self.debugLogging = debugLogging
        self.onMalformedLine = onMalformedLine
        self.onProcessTerminated = onProcessTerminated
        self.onPermissionRequest = onPermissionRequest

        var capturedContinuation: AsyncStream<ACPNotificationEvent>.Continuation?
        notifications = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        notificationContinuation = capturedContinuation

        startReadingStdout()
    }

    func initialize() async throws -> InitializeResult {
        let params = InitializeParams(
            protocolVersion: 1,
            clientCapabilities: ClientCapabilities(
                fs: FilesystemCapabilities(readTextFile: true, writeTextFile: true),
                terminal: true
            )
        )
        return try await request(method: "initialize", params: params)
    }

    func request<T: Codable & Equatable, P: Codable & Equatable>(
        method: String,
        params: P
    ) async throws -> T {
        let id = ACPJSONRPCID.int(nextRequestID)
        nextRequestID += 1

        let request = ACPJSONRPCRequest(id: id, method: method, params: params)
        let requestData = try encoder.encode(request)

        let responseData = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            pendingRequests[id] = continuation
            writeLine(requestData)
        }

        if let errorEnvelope = try? decoder.decode(ACPErrorEnvelope.self, from: responseData),
           let error = errorEnvelope.error {
            throw ACPClientError.rpcError(code: error.code, message: error.message)
        }

        let response = try decoder.decode(ACPJSONRPCResponse<T>.self, from: responseData)
        if let error = response.error {
            throw ACPClientError.rpcError(code: error.code, message: error.message)
        }
        return response.result
    }

    func sendPrompt(sessionId: String, text: String) async throws -> SessionPromptResult {
        let params = SessionPromptParams(
            sessionId: sessionId,
            prompt: [PromptContentBlock(type: "text", text: text)]
        )
        return try await request(method: "session/prompt", params: params)
    }

    func shutdown() {
        guard !isShutdown else { return }
        isShutdown = true

        readTask?.cancel()
        readTask = nil

        for (_, continuation) in pendingRequests {
            continuation.resume(throwing: ACPClientError.processTerminated)
        }
        pendingRequests.removeAll()

        notificationContinuation?.finish()
        notificationContinuation = nil

        if process.isRunning {
            process.terminate()
        }

        try? stdinHandle.close()
        try? stdoutHandle.close()
    }

    // MARK: - Private

    private struct ACPErrorEnvelope: Decodable {
        let error: ACPRPCError?
    }

    private func startReadingStdout() {
        var lineBuffer = ""

        readTask = Task {
            stdoutHandle.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    Task { await self.handleProcessEnded() }
                    return
                }

                guard let chunk = String(data: data, encoding: .utf8) else { return }
                lineBuffer.append(chunk)

                while let newlineIndex = lineBuffer.firstIndex(of: "\n") {
                    let line = String(lineBuffer[..<newlineIndex])
                    lineBuffer = String(lineBuffer[lineBuffer.index(after: newlineIndex)...])
                    Task { await self.handleLine(line) }
                }
            }
        }
    }

    private func handleLine(_ line: String) {
        if debugLogging {
            print("[ACPClient] << \(line)")
        }

        switch parser.parseLine(line) {
        case .response(let id, let rawData):
            fulfillRequest(id: id, data: rawData)

        case .error(let id, let error):
            failRequest(id: id, error: ACPClientError.rpcError(code: error.code, message: error.message))

        case .request(let id, let method, let rawData):
            handleIncomingRequest(id: id, method: method, rawData: rawData)

        case .notification(let method, let notification):
            if method == "session/update" {
                notificationContinuation?.yield(.sessionUpdate(notification))
            } else {
                notificationContinuation?.yield(.other(method: method))
            }

        case .malformed(let badLine):
            onMalformedLine?(badLine)
            if debugLogging {
                print("[ACPClient] malformed JSON: \(badLine)")
            }

        case .ignored:
            break
        }
    }

    private func fulfillRequest(id: ACPJSONRPCID, data: Data) {
        guard let continuation = pendingRequests.removeValue(forKey: id) else { return }
        continuation.resume(returning: data)
    }

    private func failRequest(id: ACPJSONRPCID, error: Error) {
        guard let continuation = pendingRequests.removeValue(forKey: id) else { return }
        continuation.resume(throwing: error)
    }

    private func handleProcessEnded() {
        for (_, continuation) in pendingRequests {
            continuation.resume(throwing: ACPClientError.processTerminated)
        }
        pendingRequests.removeAll()
        notificationContinuation?.finish()
        notificationContinuation = nil
        onProcessTerminated?()
    }

    private func handleIncomingRequest(id: ACPJSONRPCID, method: String, rawData: Data) {
        guard method == "session/request_permission" else {
            if debugLogging {
                print("[ACPClient] ignoring unsupported request method: \(method)")
            }
            return
        }

        guard let handler = onPermissionRequest else {
            respond(id: id, result: RequestPermissionResult(outcome: .cancelled))
            return
        }

        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(IncomingRequestEnvelope.self, from: rawData) else {
            if debugLogging {
                print("[ACPClient] failed to decode permission request")
            }
            respond(id: id, result: RequestPermissionResult(outcome: .cancelled))
            return
        }

        Task {
            let result = await handler(id, envelope.params)
            await self.respond(id: id, result: result)
        }
    }

    private struct IncomingRequestEnvelope: Decodable {
        let params: RequestPermissionParams
    }

    private func respond<R: Codable & Equatable>(id: ACPJSONRPCID, result: R) {
        let response = ACPJSONRPCResultResponse(id: id, result: result)
        guard let data = try? encoder.encode(response) else { return }
        writeLine(data)
    }

    private func writeLine(_ data: Data) {
        var payload = data
        payload.append(0x0A)

        if debugLogging, let line = String(data: data, encoding: .utf8) {
            print("[ACPClient] >> \(line)")
        }

        stdinHandle.write(payload)
    }
}