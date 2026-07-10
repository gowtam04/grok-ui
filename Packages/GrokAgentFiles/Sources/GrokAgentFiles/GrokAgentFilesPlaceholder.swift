import GrokDomain
import Yams

/// Phase 0 package shell. Agent markdown CRUD arrives in later phases.
public enum GrokAgentFilesPlaceholder {
    public static let moduleName = "GrokAgentFiles"
    public static let domainModule = GrokDomainPlaceholder.moduleName

    /// Proves the Yams product is linked at compile time.
    public static var yamsAvailable: Bool {
        _ = Node.scalar(.init("ok"))
        return true
    }
}
