import Foundation
import GrokBridge
import GrokDomain

/// Owns the single active `SessionRuntime` for the app process.
///
/// Architecture rule: at most one live grok process globally.
@MainActor
@Observable
final class AppSessionCoordinator {
    private(set) var runtime: SessionRuntime
    private(set) var isStarted = false
    private(set) var lastConfig: SessionLaunchConfig?

    init(runtime: SessionRuntime = SessionRuntime()) {
        self.runtime = runtime
    }

    /// Lazy start on first send (or when config must change).
    func ensureStarted(config: SessionLaunchConfig) async throws {
        if isStarted, lastConfig == config {
            return
        }
        if isStarted {
            await runtime.stop()
            isStarted = false
        }
        try await runtime.start(config: config)
        lastConfig = config
        isStarted = true
    }

    func stop() async {
        await runtime.stop()
        isStarted = false
        lastConfig = nil
    }

    func restart(config: SessionLaunchConfig) async throws {
        try await runtime.restart(config: config)
        lastConfig = config
        isStarted = true
    }
}
