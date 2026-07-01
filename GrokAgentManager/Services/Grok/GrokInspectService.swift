import Foundation

enum GrokInspectError: LocalizedError, Equatable {
    case emptyOutput
    case invalidJSON(String)

    var errorDescription: String? {
        switch self {
        case .emptyOutput:
            return "grok inspect returned no output."
        case .invalidJSON(let detail):
            return "Failed to parse grok inspect output: \(detail)"
        }
    }
}

actor GrokInspectService {
    private let grokURL: URL
    private let debugLogging: Bool

    init(grokURL: URL, debugLogging: Bool = false) {
        self.grokURL = grokURL
        self.debugLogging = debugLogging
    }

    func fetchAgents(cwd: URL?) async throws -> [AgentProfile] {
        let runner = GrokProcessRunner(grokURL: grokURL, debugLogging: debugLogging)
        let result = try await runner.run(arguments: ["inspect", "--json"], cwd: cwd)

        guard result.exitCode == 0 else {
            throw GrokProcessRunnerError.nonZeroExit(code: result.exitCode, stderr: result.stderr)
        }

        let stdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stdout.isEmpty else {
            throw GrokInspectError.emptyOutput
        }

        let inspectResponse: InspectResponse
        do {
            let data = Data(stdout.utf8)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            inspectResponse = try decoder.decode(InspectResponse.self, from: data)
        } catch {
            throw GrokInspectError.invalidJSON(error.localizedDescription)
        }

        return inspectResponse.agents.map(AgentProfile.fromInspect)
    }
}