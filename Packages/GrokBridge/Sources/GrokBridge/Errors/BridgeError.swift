import Foundation

/// Errors from binary resolution, process launch, and version checks.
public enum BridgeError: Error, Equatable, Sendable, LocalizedError {
    /// No valid `grok` binary found after all detection candidates.
    case binaryNotFound
    /// Candidate path does not exist on disk.
    case binaryMissing(path: String)
    /// Candidate path exists but is not executable.
    case binaryNotExecutable(path: String)
    /// `grok --version` failed or returned a non-zero exit.
    case versionCheckFailed(path: String, detail: String)
    /// Process failed to launch or I/O failed.
    case processFailed(detail: String)
    /// `grok inspect --json` failed (non-zero exit or unparseable output).
    case inspectFailed(detail: String)
    /// `SessionRuntime.send` called while a turn is already in flight (api-design §4.1).
    case busy

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "No valid grok binary found"
        case .binaryMissing(let path):
            return "grok binary missing at \(path)"
        case .binaryNotExecutable(let path):
            return "grok binary not executable at \(path)"
        case .versionCheckFailed(let path, let detail):
            return "grok version check failed at \(path): \(detail)"
        case .processFailed(let detail):
            return detail
        case .inspectFailed(let detail):
            return "grok inspect failed: \(detail)"
        case .busy:
            return "Session is busy"
        }
    }
}
