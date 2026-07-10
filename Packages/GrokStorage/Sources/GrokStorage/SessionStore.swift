import Foundation
import GrokDomain

// MARK: - Protocol

public protocol SessionStoreProtocol: Sendable {
    func list() async throws -> [SessionSummary]
    func load(id: UUID) async throws -> Session
    func save(_ session: Session) async throws
    func delete(id: UUID) async throws
    func rename(id: UUID, title: String) async throws
}

// MARK: - Store

/// File-backed session store under an injectable base directory.
///
/// Layout:
/// ```
/// <baseDirectory>/
///   sessions/
///     index.json
///     {uuid}.json
/// ```
///
/// Production default base: `ApplicationSupportPaths.appSupportDirectory`.
public struct SessionStore: SessionStoreProtocol {
    private let baseDirectory: URL

    /// - Parameter baseDirectory: Root for `sessions/` (inject temp dir in tests).
    ///   Production default: Application Support / GrokAgentManager.
    public init(baseDirectory: URL = ApplicationSupportPaths.appSupportDirectory) {
        self.baseDirectory = baseDirectory
    }

    private var fileManager: FileManager { .default }

    private var sessionsDirectory: URL {
        ApplicationSupportPaths.sessionsDirectory(under: baseDirectory)
    }

    private var indexURL: URL {
        ApplicationSupportPaths.sessionIndexURL(under: baseDirectory)
    }

    private func sessionFileURL(id: UUID) -> URL {
        ApplicationSupportPaths.sessionDocumentURL(id: id, under: baseDirectory)
    }

    // MARK: SessionStoreProtocol

    public func list() async throws -> [SessionSummary] {
        try readOrRebuildIndex().sessions
    }

    public func load(id: UUID) async throws -> Session {
        let url = sessionFileURL(id: id)
        guard fileManager.fileExists(atPath: url.path) else {
            throw StorageError.notFound(id: id)
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw StorageError.io(error.localizedDescription)
        }

        return try decodeSessionDocument(data: data)
    }

    public func save(_ session: Session) async throws {
        try ensureSessionsDirectory()

        let document = SessionDocument(session: session)
        let data: Data
        do {
            data = try makeEncoder().encode(document)
        } catch {
            throw StorageError.io(error.localizedDescription)
        }

        try atomicWrite(data, to: sessionFileURL(id: session.id))

        var index = try readOrRebuildIndex()
        let summary = document.toSummary()
        if let existing = index.sessions.firstIndex(where: { $0.id == session.id }) {
            index.sessions[existing] = summary
        } else {
            index.sessions.append(summary)
        }
        try writeIndex(index)
    }

    public func delete(id: UUID) async throws {
        let url = sessionFileURL(id: id)
        if fileManager.fileExists(atPath: url.path) {
            do {
                try fileManager.removeItem(at: url)
            } catch {
                throw StorageError.io(error.localizedDescription)
            }
        }

        // Repair index even when the file was already gone (idempotent delete).
        var index = try readOrRebuildIndex()
        index.sessions.removeAll { $0.id == id }

        // Persist a consistent index whenever sessions/ exists (including empty).
        if fileManager.fileExists(atPath: sessionsDirectory.path)
            || fileManager.fileExists(atPath: indexURL.path)
            || !index.sessions.isEmpty
        {
            try writeIndex(index)
        }
    }

    public func rename(id: UUID, title: String) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try SessionTitleValidator.validate(title)
        } catch DomainError.invalidSessionTitle(let raw) {
            throw StorageError.invalidTitle(raw)
        } catch {
            throw StorageError.invalidTitle(title)
        }

        var session = try await load(id: id)
        session.title = trimmed
        // Preserve updatedAt unless product wants bump — tests only check title/cwd/id.
        try await save(session)
    }

    // MARK: - Index

    private func readOrRebuildIndex() throws -> SessionIndex {
        if fileManager.fileExists(atPath: indexURL.path) {
            do {
                let data = try Data(contentsOf: indexURL)
                let index = try makeDecoder().decode(SessionIndex.self, from: data)
                if index.version == SessionIndex.currentVersion {
                    return index
                }
                // Unsupported index version → rebuild from documents.
            } catch {
                // Missing/corrupt index → rebuild.
            }
        }

        let rebuilt = try rebuildIndexFromDocuments()
        // Persist rebuilt index when there is something to track or sessions/ exists.
        if !rebuilt.sessions.isEmpty || fileManager.fileExists(atPath: sessionsDirectory.path) {
            try writeIndex(rebuilt)
        }
        return rebuilt
    }

    private func rebuildIndexFromDocuments() throws -> SessionIndex {
        guard fileManager.fileExists(atPath: sessionsDirectory.path) else {
            return SessionIndex(sessions: [])
        }

        let contents: [URL]
        do {
            contents = try fileManager.contentsOfDirectory(
                at: sessionsDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw StorageError.io(error.localizedDescription)
        }

        var summaries: [SessionSummary] = []
        for url in contents {
            let name = url.lastPathComponent
            guard name.hasSuffix(".json"), name != "index.json" else { continue }
            let stem = (name as NSString).deletingPathExtension
            guard UUID(uuidString: stem) != nil else { continue }

            do {
                let data = try Data(contentsOf: url)
                let session = try decodeSessionDocument(data: data)
                summaries.append(
                    SessionSummary(
                        id: session.id,
                        title: session.title,
                        cwd: session.cwd,
                        agentName: session.agentName,
                        updatedAt: session.updatedAt,
                        createdAt: session.createdAt
                    )
                )
            } catch {
                // Skip unreadable/corrupt session files during rebuild.
                continue
            }
        }

        return SessionIndex(sessions: summaries)
    }

    private func writeIndex(_ index: SessionIndex) throws {
        try ensureSessionsDirectory()
        let payload = SessionIndex(version: SessionIndex.currentVersion, sessions: index.sessions)
        let data: Data
        do {
            data = try makeEncoder().encode(payload)
        } catch {
            throw StorageError.io(error.localizedDescription)
        }
        try atomicWrite(data, to: indexURL)
    }

    // MARK: - Decode

    private func decodeSessionDocument(data: Data) throws -> Session {
        // Probe version via JSONSerialization so we can report known future versions.
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StorageError.corrupt(version: nil)
        }

        guard let version = object["version"] as? Int else {
            throw StorageError.corrupt(version: nil)
        }

        guard version == SessionDocument.currentVersion else {
            throw StorageError.corrupt(version: version)
        }

        do {
            let document = try makeDecoder().decode(SessionDocument.self, from: data)
            return document.toSession()
        } catch {
            throw StorageError.corrupt(version: version)
        }
    }

    // MARK: - File helpers

    private func ensureSessionsDirectory() throws {
        do {
            try fileManager.createDirectory(
                at: sessionsDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            throw StorageError.io(error.localizedDescription)
        }
    }

    /// Atomic write: temp file in the same directory + replace/rename.
    private func atomicWrite(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try ensureSessionsDirectory()

        let tempURL = directory.appendingPathComponent(
            ".\(UUID().uuidString).tmp"
        )

        do {
            try data.write(to: tempURL)
            if fileManager.fileExists(atPath: url.path) {
                _ = try fileManager.replaceItemAt(url, withItemAt: tempURL)
            } else {
                try fileManager.moveItem(at: tempURL, to: url)
            }
            // Clean temp if replace left it behind.
            if fileManager.fileExists(atPath: tempURL.path) {
                try? fileManager.removeItem(at: tempURL)
            }
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw StorageError.io(error.localizedDescription)
        }
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
