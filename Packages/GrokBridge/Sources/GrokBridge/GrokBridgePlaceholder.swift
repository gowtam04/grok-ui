import GrokDomain

/// Phase 0 package shell. Prefer `GrokBinaryResolver` / `ProcessRunner` for new code.
@available(*, deprecated, message: "Use GrokBinaryResolver and ProcessRunner (Phase 2).")
public enum GrokBridgePlaceholder {
    public static let moduleName = "GrokBridge"
    public static let domainModule = GrokDomainPlaceholder.moduleName
}
