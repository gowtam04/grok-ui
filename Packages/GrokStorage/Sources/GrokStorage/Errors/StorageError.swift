import Foundation

/// Errors thrown by `GrokStorage` file-backed stores.
public enum StorageError: Error, Equatable, Sendable {
    case notFound(id: UUID)
    /// Document or index has unreadable/unsupported schema.
    /// `version` is the on-disk version when known, else `nil` (corrupt JSON).
    case corrupt(version: Int?)
    case io(String)
    /// Title validation failure from rename (or similar).
    case invalidTitle(String)
}
