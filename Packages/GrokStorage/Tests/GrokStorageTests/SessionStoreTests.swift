import XCTest
import Foundation
import GrokStorage
import GrokDomain

/// Phase 7 package tests for `SessionStore` (session JSON + index under an injectable base path).
///
/// Layout (under `baseDirectory`, mirroring ADR-005 / data-model.md):
/// ```
/// <baseDirectory>/
///   sessions/
///     index.json          # { "version": 1, "sessions": [ SessionSummary… ] }
///     {uuid}.json         # full session document with "version": 1
/// ```
///
/// Public surface under test (contract for implementers):
///
/// ```
/// // Packages/GrokStorage/Sources/GrokStorage/
///
/// /// Lightweight index row (matches sessions/index.json entries).
/// public struct SessionSummary: Codable, Equatable, Sendable, Identifiable {
///     public var id: UUID
///     public var title: String
///     public var cwd: String
///     public var agentName: String?
///     public var updatedAt: Date
///     public var createdAt: Date
/// }
///
/// public protocol SessionStoreProtocol: Sendable {
///     func list() async throws -> [SessionSummary]
///     func load(id: UUID) async throws -> Session
///     func save(_ session: Session) async throws
///     func delete(id: UUID) async throws
///     func rename(id: UUID, title: String) async throws
/// }
///
/// /// File-backed store. Prefer this concrete type in tests and composition root.
/// public struct SessionStore: SessionStoreProtocol {
///     /// - Parameter baseDirectory: Root for `sessions/` (inject temp dir in tests).
///     ///   Production default: Application Support / GrokAgentManager.
///     public init(baseDirectory: URL)
///
///     public func list() async throws -> [SessionSummary]
///     public func load(id: UUID) async throws -> Session
///     public func save(_ session: Session) async throws
///     public func delete(id: UUID) async throws
///     public func rename(id: UUID, title: String) async throws
/// }
///
/// public enum StorageError: Error, Equatable, Sendable {
///     case notFound(id: UUID)
///     /// Document or index has unreadable/unsupported schema.
///     /// `version` is the on-disk version when known, else `nil` (corrupt JSON).
///     case corrupt(version: Int?)
///     case io(String)
///     /// Optional: surface title validation failures from rename.
///     case invalidTitle(String)
/// }
/// ```
///
/// Behavioral contract (`api-design.md` §4.2, `data-model.md` on-disk schema):
/// - Session documents and index use `"version": 1`.
/// - `save` is a full-document replace; writes are atomic (temp + rename).
/// - `list` reads `index.json`; if missing/corrupt, rebuild by scanning `sessions/*.json`.
/// - `load` throws `.notFound` when the file is absent; `.corrupt(version:)` for
///   unknown/future versions or unreadable JSON.
/// - `delete` is idempotent for a missing file; still repairs the index.
/// - `rename` updates title on disk + index (trim/non-empty per `SessionTitleValidator`).
/// - Dates in JSON are ISO-8601. Domain `Session` has no `version` field — version
///   lives on the on-disk document envelope only.
///
/// On-disk session document (illustrative):
/// ```json
/// {
///   "version": 1,
///   "id": "…",
///   "grokSessionId": null,
///   "title": "Fix auth flow",
///   "cwd": "/Users/me/Projects/app",
///   "agentName": "code-review",
///   "model": "grok-build",
///   "transport": "acp",
///   "status": "idle",
///   "hasSentFirstPrompt": true,
///   "createdAt": "…",
///   "updatedAt": "…",
///   "messages": [],
///   "toolCalls": [],
///   "thoughtText": "",
///   "plan": null
/// }
/// ```
final class SessionStoreTests: XCTestCase {

    private var tempRoot: URL!
    private var store: SessionStore!

    override func setUp() async throws {
        try await super.setUp()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokStorageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        store = SessionStore(baseDirectory: tempRoot)
    }

    override func tearDown() async throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        store = nil
        tempRoot = nil
        try await super.tearDown()
    }

    // MARK: - Paths

    private var sessionsDirectory: URL {
        tempRoot.appendingPathComponent("sessions", isDirectory: true)
    }

    private var indexURL: URL {
        sessionsDirectory.appendingPathComponent("index.json")
    }

    private func sessionFileURL(id: UUID) -> URL {
        sessionsDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    // MARK: - save / load (version = 1)

    func testSaveThenLoadRoundTripsSession() async throws {
        let session = makeSession(
            title: "Fix auth flow",
            cwd: "/Users/me/Projects/app",
            agentName: "code-review",
            model: "grok-build",
            status: .idle,
            hasSentFirstPrompt: true,
            messages: [
                makeMessage(role: .user, content: "hi"),
                makeMessage(role: .assistant, content: "hello"),
            ]
        )

        try await store.save(session)
        let loaded = try await store.load(id: session.id)

        XCTAssertEqual(loaded.id, session.id)
        XCTAssertEqual(loaded.title, "Fix auth flow")
        XCTAssertEqual(loaded.cwd, "/Users/me/Projects/app")
        XCTAssertEqual(loaded.agentName, "code-review")
        XCTAssertEqual(loaded.model, "grok-build")
        XCTAssertEqual(loaded.transport, .acp)
        XCTAssertEqual(loaded.status, .idle)
        XCTAssertTrue(loaded.hasSentFirstPrompt)
        XCTAssertEqual(loaded.messages.count, 2)
        XCTAssertEqual(loaded.messages[0].role, .user)
        XCTAssertEqual(loaded.messages[0].content, "hi")
        XCTAssertEqual(loaded.messages[1].role, .assistant)
        XCTAssertEqual(loaded.messages[1].content, "hello")
        XCTAssertEqual(loaded.toolCalls, session.toolCalls)
        XCTAssertEqual(loaded.thoughtText, session.thoughtText)
        XCTAssertEqual(loaded.plan, session.plan)
        XCTAssertEqual(loaded.grokSessionId, session.grokSessionId)
        // Date equality: allow small encoding jitter only if implementer uses
        // lossy strategies; ISO-8601 full precision should round-trip exactly.
        XCTAssertEqual(loaded.createdAt.timeIntervalSince1970,
                       session.createdAt.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(loaded.updatedAt.timeIntervalSince1970,
                       session.updatedAt.timeIntervalSince1970, accuracy: 0.001)
    }

    func testSaveWritesVersionOneOnDisk() async throws {
        let session = makeSession(title: "Versioned")
        try await store.save(session)

        let data = try Data(contentsOf: sessionFileURL(id: session.id))
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(json["version"] as? Int, 1, "Session document must use version=1")
        XCTAssertEqual(json["title"] as? String, "Versioned")
        // id may be stored as UUID string
        let idString = json["id"] as? String
        XCTAssertEqual(idString?.lowercased(), session.id.uuidString.lowercased())
    }

    func testSaveCreatesSessionsDirectoryIfNeeded() async throws {
        XCTAssertFalse(FileManager.default.fileExists(atPath: sessionsDirectory.path))
        try await store.save(makeSession(title: "First"))
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: sessionsDirectory.path),
            "save must create sessions/ under baseDirectory"
        )
    }

    func testSaveIsFullDocumentReplace() async throws {
        var session = makeSession(title: "Original", messages: [
            makeMessage(role: .user, content: "one"),
        ])
        try await store.save(session)

        session.title = "Updated"
        session.messages = [
            makeMessage(role: .user, content: "one"),
            makeMessage(role: .assistant, content: "two"),
        ]
        session.updatedAt = Date(timeIntervalSince1970: 2_000_000_000)
        try await store.save(session)

        let loaded = try await store.load(id: session.id)
        XCTAssertEqual(loaded.title, "Updated")
        XCTAssertEqual(loaded.messages.count, 2)
        XCTAssertEqual(loaded.messages[1].content, "two")
    }

    func testSavePersistsPlanAndToolCalls() async throws {
        let session = makeSession(
            title: "With artifacts",
            toolCalls: [
                ToolCallRecord(
                    id: "call-1",
                    name: "read_file",
                    status: .complete,
                    argumentsSummary: #"{"path":"a.swift"}"#,
                    resultSummary: "ok",
                    isSubagent: false,
                    parentToolCallId: nil,
                    startedAt: Date(timeIntervalSince1970: 10),
                    updatedAt: Date(timeIntervalSince1970: 11),
                    durationMs: 1000
                ),
            ],
            thoughtText: "thinking…",
            plan: PlanSnapshot(items: [
                PlanItem(id: "0", content: "Inspect", status: .completed),
                PlanItem(id: "1", content: "Implement", status: .inProgress),
            ])
        )
        try await store.save(session)
        let loaded = try await store.load(id: session.id)

        XCTAssertEqual(loaded.thoughtText, "thinking…")
        XCTAssertEqual(loaded.toolCalls.count, 1)
        XCTAssertEqual(loaded.toolCalls[0].id, "call-1")
        XCTAssertEqual(loaded.toolCalls[0].status, .complete)
        XCTAssertEqual(loaded.plan?.items.count, 2)
        XCTAssertEqual(loaded.plan?.items[1].status, .inProgress)
    }

    // MARK: - Atomic save behavior

    func testLoadAfterSaveAlwaysSeesCompleteDocument() async throws {
        // After save returns, a subsequent load must succeed with full content
        // (atomic write: temp file + rename — never leave a half-written target).
        let session = makeSession(
            title: "Atomic",
            messages: [
                makeMessage(role: .user, content: String(repeating: "x", count: 4_096)),
            ]
        )
        try await store.save(session)

        let loaded = try await store.load(id: session.id)
        XCTAssertEqual(loaded.messages.first?.content.count, 4_096)

        // Re-save larger payload; load must still be consistent.
        var bigger = session
        bigger.messages.append(
            makeMessage(role: .assistant, content: String(repeating: "y", count: 8_192))
        )
        try await store.save(bigger)
        let reloaded = try await store.load(id: session.id)
        XCTAssertEqual(reloaded.messages.count, 2)
        XCTAssertEqual(reloaded.messages[1].content.count, 8_192)
    }

    func testSaveDoesNotLeaveTempArtifactsInSessionsDirectory() async throws {
        let session = makeSession(title: "No temps")
        try await store.save(session)

        let contents = try FileManager.default.contentsOfDirectory(
            at: sessionsDirectory,
            includingPropertiesForKeys: nil
        )
        let names = contents.map(\.lastPathComponent)
        XCTAssertTrue(
            names.allSatisfy { name in
                name == "index.json"
                    || name.hasSuffix(".json") && UUID(uuidString: (name as NSString).deletingPathExtension) != nil
            },
            "sessions/ should only contain index.json and {uuid}.json after save; found: \(names)"
        )
    }

    // MARK: - list / index

    func testListReturnsEmptyWhenNoSessions() async throws {
        let items = try await store.list()
        XCTAssertTrue(items.isEmpty)
    }

    func testSaveUpdatesIndexAndListReturnsSummaries() async throws {
        let older = makeSession(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            title: "Older",
            cwd: "/tmp/a",
            agentName: "alpha",
            createdAt: Date(timeIntervalSince1970: 100),
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        let newer = makeSession(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            title: "Newer",
            cwd: "/tmp/b",
            agentName: "beta",
            createdAt: Date(timeIntervalSince1970: 300),
            updatedAt: Date(timeIntervalSince1970: 400)
        )
        try await store.save(older)
        try await store.save(newer)

        let items = try await store.list()
        XCTAssertEqual(items.count, 2)

        // Index file exists and carries version=1.
        let indexData = try Data(contentsOf: indexURL)
        let indexJSON = try XCTUnwrap(
            JSONSerialization.jsonObject(with: indexData) as? [String: Any]
        )
        XCTAssertEqual(indexJSON["version"] as? Int, 1)

        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let olderSummary = try XCTUnwrap(byID[older.id])
        XCTAssertEqual(olderSummary.title, "Older")
        XCTAssertEqual(olderSummary.cwd, "/tmp/a")
        XCTAssertEqual(olderSummary.agentName, "alpha")
        XCTAssertEqual(olderSummary.updatedAt.timeIntervalSince1970, 200, accuracy: 0.001)
        XCTAssertEqual(olderSummary.createdAt.timeIntervalSince1970, 100, accuracy: 0.001)

        let newerSummary = try XCTUnwrap(byID[newer.id])
        XCTAssertEqual(newerSummary.title, "Newer")
        XCTAssertEqual(newerSummary.agentName, "beta")
    }

    func testListRebuildsIndexWhenMissing() async throws {
        let s1 = makeSession(
            title: "One",
            cwd: "/tmp/one",
            agentName: "a1",
            createdAt: Date(timeIntervalSince1970: 1),
            updatedAt: Date(timeIntervalSince1970: 10)
        )
        let s2 = makeSession(
            title: "Two",
            cwd: "/tmp/two",
            agentName: nil,
            createdAt: Date(timeIntervalSince1970: 2),
            updatedAt: Date(timeIntervalSince1970: 20)
        )
        try await store.save(s1)
        try await store.save(s2)

        // Corrupt path: remove index only; session files remain.
        try FileManager.default.removeItem(at: indexURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: indexURL.path))

        let items = try await store.list()
        XCTAssertEqual(items.count, 2, "list must rebuild index by scanning sessions/*.json")

        let titles = Set(items.map(\.title))
        XCTAssertEqual(titles, ["One", "Two"])

        // Rebuild should write index.json again.
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: indexURL.path),
            "rebuild should persist a fresh index.json"
        )
    }

    func testListRebuildsIndexWhenCorrupt() async throws {
        let session = makeSession(title: "Survives corrupt index")
        try await store.save(session)

        try Data("NOT JSON {{{".utf8).write(to: indexURL, options: .atomic)

        let items = try await store.list()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.id, session.id)
        XCTAssertEqual(items.first?.title, "Survives corrupt index")
    }

    // MARK: - delete

    func testDeleteRemovesFileAndIndexEntry() async throws {
        let keep = makeSession(title: "Keep")
        let drop = makeSession(title: "Drop")
        try await store.save(keep)
        try await store.save(drop)

        try await store.delete(id: drop.id)

        XCTAssertFalse(FileManager.default.fileExists(atPath: sessionFileURL(id: drop.id).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sessionFileURL(id: keep.id).path))

        let items = try await store.list()
        XCTAssertEqual(items.map(\.id), [keep.id])
    }

    func testDeleteIsIdempotentWhenFileMissing() async throws {
        let id = UUID()
        // No file written; delete must not throw and may still leave index consistent.
        try await store.delete(id: id)

        let items = try await store.list()
        XCTAssertFalse(items.contains(where: { $0.id == id }))
    }

    func testDeleteCleansIndexEvenIfFileAlreadyGone() async throws {
        let session = makeSession(title: "Ghost")
        try await store.save(session)

        // Remove file out-of-band but leave index entry.
        try FileManager.default.removeItem(at: sessionFileURL(id: session.id))

        try await store.delete(id: session.id)

        let items = try await store.list()
        XCTAssertFalse(
            items.contains(where: { $0.id == session.id }),
            "delete must still fix index when file is already missing"
        )
    }

    // MARK: - rename

    func testRenameUpdatesTitleOnDiskAndIndex() async throws {
        let session = makeSession(title: "Old title", cwd: "/tmp/x")
        try await store.save(session)

        try await store.rename(id: session.id, title: "New title")

        let loaded = try await store.load(id: session.id)
        XCTAssertEqual(loaded.title, "New title")
        // cwd and other fields preserved
        XCTAssertEqual(loaded.cwd, "/tmp/x")
        XCTAssertEqual(loaded.id, session.id)

        let items = try await store.list()
        XCTAssertEqual(items.first?.title, "New title")
    }

    func testRenameRejectsEmptyOrWhitespaceTitle() async throws {
        let session = makeSession(title: "Keep me")
        try await store.save(session)

        do {
            try await store.rename(id: session.id, title: "   ")
            XCTFail("Expected rename with whitespace title to throw")
        } catch let error as StorageError {
            switch error {
            case .invalidTitle, .io, .corrupt, .notFound:
                // Accept validation-mapped StorageError (invalidTitle preferred).
                break
            }
        } catch {
            // DomainError.invalidSessionTitle also acceptable if store rethrows domain validation.
            guard case DomainError.invalidSessionTitle = error else {
                XCTFail("Unexpected error type: \(error)")
                return
            }
        }

        let loaded = try await store.load(id: session.id)
        XCTAssertEqual(loaded.title, "Keep me", "Failed rename must not clobber title")
    }

    func testRenameNotFound() async throws {
        let missing = UUID()
        do {
            try await store.rename(id: missing, title: "Nope")
            XCTFail("Expected notFound")
        } catch let error as StorageError {
            XCTAssertEqual(error, .notFound(id: missing))
        }
    }

    // MARK: - load errors: not found / corrupt / unknown version

    func testLoadThrowsNotFoundForMissingSession() async throws {
        let missing = UUID()
        do {
            _ = try await store.load(id: missing)
            XCTFail("Expected notFound")
        } catch let error as StorageError {
            XCTAssertEqual(error, .notFound(id: missing))
        }
    }

    func testLoadThrowsCorruptForInvalidJSON() async throws {
        let id = UUID()
        try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
        try Data("{ not valid json".utf8).write(to: sessionFileURL(id: id), options: .atomic)

        do {
            _ = try await store.load(id: id)
            XCTFail("Expected corrupt")
        } catch let error as StorageError {
            guard case .corrupt = error else {
                XCTFail("Expected StorageError.corrupt, got \(error)")
                return
            }
        }
    }

    func testLoadThrowsCorruptForUnknownVersion() async throws {
        let id = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)

        // Minimal document with a future schema version.
        let payload: [String: Any] = [
            "version": 99,
            "id": id.uuidString,
            "title": "From the future",
            "cwd": "/tmp",
            "transport": "acp",
            "status": "idle",
            "messages": [],
            "toolCalls": [],
            "thoughtText": "",
            "hasSentFirstPrompt": false,
            "createdAt": "2026-01-01T00:00:00Z",
            "updatedAt": "2026-01-01T00:00:00Z",
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])
        try data.write(to: sessionFileURL(id: id), options: .atomic)

        do {
            _ = try await store.load(id: id)
            XCTFail("Expected corrupt/unsupported version error")
        } catch let error as StorageError {
            switch error {
            case .corrupt(let version):
                XCTAssertEqual(
                    version,
                    99,
                    "corrupt(version:) should report the on-disk version when known"
                )
            default:
                XCTFail("Expected StorageError.corrupt(version: 99), got \(error)")
            }
        }
    }

    func testLoadThrowsCorruptWhenVersionFieldMissing() async throws {
        let id = UUID()
        try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)

        // Looks like a session body but no version envelope — treat as corrupt.
        let payload: [String: Any] = [
            "id": id.uuidString,
            "title": "No version",
            "cwd": "/tmp",
            "transport": "acp",
            "status": "draft",
            "messages": [],
            "toolCalls": [],
            "thoughtText": "",
            "hasSentFirstPrompt": false,
            "createdAt": "2026-01-01T00:00:00Z",
            "updatedAt": "2026-01-01T00:00:00Z",
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        try data.write(to: sessionFileURL(id: id), options: .atomic)

        do {
            _ = try await store.load(id: id)
            XCTFail("Expected corrupt when version is missing")
        } catch let error as StorageError {
            guard case .corrupt = error else {
                XCTFail("Expected StorageError.corrupt, got \(error)")
                return
            }
        }
    }

    // MARK: - Injectable base path isolation

    func testStoresWithDifferentBaseDirectoriesAreIsolated() async throws {
        let otherRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokStorageTests-other-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: otherRoot) }
        try FileManager.default.createDirectory(at: otherRoot, withIntermediateDirectories: true)

        let otherStore = SessionStore(baseDirectory: otherRoot)
        let inA = makeSession(title: "Only in A")
        let inB = makeSession(title: "Only in B")

        try await store.save(inA)
        try await otherStore.save(inB)

        let listA = try await store.list()
        let listB = try await otherStore.list()
        XCTAssertEqual(listA.map(\.title), ["Only in A"])
        XCTAssertEqual(listB.map(\.title), ["Only in B"])

        do {
            _ = try await store.load(id: inB.id)
            XCTFail("Session from other base must not be visible")
        } catch let error as StorageError {
            XCTAssertEqual(error, .notFound(id: inB.id))
        }
    }

    // MARK: - Factories

    private func makeSession(
        id: UUID = UUID(),
        title: String,
        cwd: String = "/Users/me/Projects/app",
        agentName: String? = "code-review",
        model: String? = "grok-build",
        transport: TransportKind = .acp,
        status: SessionStatus = .draft,
        hasSentFirstPrompt: Bool = false,
        messages: [Message] = [],
        toolCalls: [ToolCallRecord] = [],
        thoughtText: String = "",
        plan: PlanSnapshot? = nil,
        createdAt: Date = Date(timeIntervalSince1970: 1_720_000_000),
        updatedAt: Date = Date(timeIntervalSince1970: 1_720_000_100),
        grokSessionId: String? = nil
    ) -> Session {
        Session(
            id: id,
            grokSessionId: grokSessionId,
            title: title,
            cwd: cwd,
            agentName: agentName,
            model: model,
            transport: transport,
            status: status,
            messages: messages,
            toolCalls: toolCalls,
            thoughtText: thoughtText,
            plan: plan,
            createdAt: createdAt,
            updatedAt: updatedAt,
            hasSentFirstPrompt: hasSentFirstPrompt
        )
    }

    private func makeMessage(
        role: MessageRole,
        content: String,
        createdAt: Date = Date(timeIntervalSince1970: 1_720_000_050)
    ) -> Message {
        Message(
            id: UUID(),
            role: role,
            content: content,
            createdAt: createdAt,
            isStreaming: false
        )
    }
}
