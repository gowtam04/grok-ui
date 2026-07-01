import Foundation

enum GrokModelsServiceError: LocalizedError, Equatable {
    case emptyOutput
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyOutput:
            return "grok models returned no output."
        case .commandFailed(let detail):
            return detail
        }
    }
}

/// Fetches available model identifiers via `grok models`.
actor GrokModelsService {
    private let grokURL: URL
    private let debugLogging: Bool

    init(grokURL: URL, debugLogging: Bool = false) {
        self.grokURL = grokURL
        self.debugLogging = debugLogging
    }

    func fetchModels() async throws -> [String] {
        let runner = GrokProcessRunner(grokURL: grokURL, debugLogging: debugLogging)
        let result = try await runner.run(arguments: ["models"])

        guard result.exitCode == 0 else {
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GrokModelsServiceError.commandFailed(
                detail.isEmpty ? "grok models failed." : detail
            )
        }

        let models = Self.parseModels(from: result.stdout)
        guard !models.isEmpty else {
            throw GrokModelsServiceError.emptyOutput
        }
        return models
    }

    static func parseModels(from stdout: String) -> [String] {
        stdout
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}