import Foundation
import GrokDomain

/// Minimal built-in / inspect-discovered agent entry for inventory merge.
///
/// `GrokBridge.InspectClient` maps inspect JSON into these values; this package
/// does not depend on bridge types.
public struct InspectAgentSummary: Equatable, Sendable {
    public var name: String
    public var description: String?
    public var model: String?

    public init(name: String, description: String? = nil, model: String? = nil) {
        self.name = name
        self.description = description
        self.model = model
    }
}

/// User agent markdown CRUD + merge with project files and inspect inventory.
public protocol AgentRepositoryProtocol: Sendable {
    /// Merges user agents, optional project agents under `projectCwd`, and
    /// built-in agents from inspect (when provided).
    func listMerged(
        inspectAgents: [InspectAgentSummary]?,
        projectCwd: String?
    ) async throws -> [AgentProfile]

    func loadUserAgent(name: String) async throws -> AgentProfile
    func saveUserAgent(_ profile: AgentProfile) async throws
    func deleteUserAgent(name: String) async throws
    func duplicateUserAgent(name: String, newName: String) async throws -> AgentProfile
}

/// Filesystem-backed agent repository.
///
/// Production uses `UserAgentsDirectory.defaultURL` (`~/.grok/agents`).
/// Tests inject a temporary directory via `init(agentsDirectory:)`.
public final class AgentRepository: AgentRepositoryProtocol, @unchecked Sendable {
    private let agentsDirectory: URL
    private let fileManager: FileManager

    public init(
        agentsDirectory: URL = UserAgentsDirectory.defaultURL,
        fileManager: FileManager = .default
    ) {
        self.agentsDirectory = agentsDirectory
        self.fileManager = fileManager
    }

    // MARK: - AgentRepositoryProtocol

    public func listMerged(
        inspectAgents: [InspectAgentSummary]?,
        projectCwd: String?
    ) async throws -> [AgentProfile] {
        var profiles: [AgentProfile] = []

        profiles.append(contentsOf: try listAgents(
            in: agentsDirectory,
            source: .user,
            isEditable: true
        ))

        if let projectCwd, !projectCwd.isEmpty {
            let projectDir = UserAgentsDirectory.projectAgentsURL(cwd: projectCwd)
            profiles.append(contentsOf: try listAgents(
                in: projectDir,
                source: .project,
                isEditable: false
            ))
        }

        if let inspectAgents {
            for entry in inspectAgents {
                profiles.append(
                    AgentProfile(
                        name: entry.name,
                        description: entry.description,
                        model: entry.model,
                        tools: nil,
                        disallowedTools: nil,
                        extraFrontmatter: [:],
                        promptBody: "",
                        source: .builtIn,
                        filePath: nil,
                        isEditable: false,
                        parseError: nil
                    )
                )
            }
        }

        return profiles.sorted { lhs, rhs in
            let sourceOrder: (AgentSource) -> Int = { source in
                switch source {
                case .user: return 0
                case .project: return 1
                case .builtIn: return 2
                }
            }
            let lo = sourceOrder(lhs.source)
            let ro = sourceOrder(rhs.source)
            if lo != ro { return lo < ro }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public func loadUserAgent(name: String) async throws -> AgentProfile {
        let url = fileURL(for: name)
        guard fileManager.fileExists(atPath: url.path) else {
            throw AgentFilesError.notFound(name)
        }
        return try loadProfile(at: url, source: .user, isEditable: true)
    }

    public func saveUserAgent(_ profile: AgentProfile) async throws {
        let trimmedName = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw AgentFilesError.missingName
        }
        do {
            try AgentNameValidator.validate(trimmedName)
        } catch {
            throw AgentFilesError.invalidName(profile.name)
        }

        let destURL = fileURL(for: trimmedName)
        let oldURL: URL? = profile.filePath.map { URL(fileURLWithPath: $0) }

        // Rename into an existing name → conflict (unless same path).
        if let oldURL, oldURL.standardizedFileURL != destURL.standardizedFileURL {
            if fileManager.fileExists(atPath: destURL.path) {
                throw AgentFilesError.duplicateName(trimmedName)
            }
        }

        let document = AgentMarkdownDocument(
            name: trimmedName,
            description: profile.description,
            model: profile.model,
            tools: profile.tools,
            disallowedTools: profile.disallowedTools,
            extraFrontmatter: profile.extraFrontmatter,
            promptBody: profile.promptBody
        )
        let markdown: String
        do {
            markdown = try AgentMarkdownCodec.encode(document)
        } catch let error as AgentFilesError {
            throw error
        } catch {
            throw AgentFilesError.invalidYAML(String(describing: error))
        }

        do {
            try ensureDirectoryExists(agentsDirectory)
            try markdown.write(to: destURL, atomically: true, encoding: .utf8)
        } catch let error as AgentFilesError {
            throw error
        } catch {
            throw AgentFilesError.io(error.localizedDescription)
        }

        // After successful write, remove old file on rename.
        if let oldURL,
           oldURL.standardizedFileURL != destURL.standardizedFileURL,
           fileManager.fileExists(atPath: oldURL.path)
        {
            try? fileManager.removeItem(at: oldURL)
        }
    }

    public func deleteUserAgent(name: String) async throws {
        let url = fileURL(for: name)
        guard fileManager.fileExists(atPath: url.path) else {
            // Idempotent delete — missing file is fine.
            return
        }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            throw AgentFilesError.io(error.localizedDescription)
        }
    }

    public func duplicateUserAgent(name: String, newName: String) async throws -> AgentProfile {
        let original = try await loadUserAgent(name: name)
        let uniqueName = try uniqueName(preferred: newName)

        var copy = original
        copy.name = uniqueName
        copy.source = .user
        copy.filePath = fileURL(for: uniqueName).path
        copy.isEditable = true
        copy.parseError = nil

        try await saveUserAgent(copy)
        return copy
    }

    // MARK: - Internals

    private func fileURL(for name: String) -> URL {
        agentsDirectory.appendingPathComponent("\(name).md", isDirectory: false)
    }

    private func ensureDirectoryExists(_ url: URL) throws {
        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDir) {
            if !isDir.boolValue {
                throw AgentFilesError.io("Agents path exists but is not a directory: \(url.path)")
            }
            return
        }
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw AgentFilesError.io(error.localizedDescription)
        }
    }

    private func listAgents(
        in directory: URL,
        source: AgentSource,
        isEditable: Bool
    ) throws -> [AgentProfile] {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDir),
              isDir.boolValue
        else {
            return []
        }

        let urls: [URL]
        do {
            urls = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw AgentFilesError.io(error.localizedDescription)
        }

        return urls
            .filter { $0.pathExtension.lowercased() == "md" }
            .map { url in
                do {
                    return try loadProfile(at: url, source: source, isEditable: isEditable)
                } catch {
                    let fallbackName = url.deletingPathExtension().lastPathComponent
                    return AgentProfile(
                        name: fallbackName,
                        description: nil,
                        model: nil,
                        tools: nil,
                        disallowedTools: nil,
                        extraFrontmatter: [:],
                        promptBody: "",
                        source: source,
                        filePath: url.path,
                        isEditable: isEditable,
                        parseError: String(describing: error)
                    )
                }
            }
    }

    private func loadProfile(
        at url: URL,
        source: AgentSource,
        isEditable: Bool
    ) throws -> AgentProfile {
        let markdown: String
        do {
            markdown = try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw AgentFilesError.io(error.localizedDescription)
        }

        do {
            let doc = try AgentMarkdownCodec.decode(markdown)
            return AgentProfile(
                name: doc.name,
                description: doc.description,
                model: doc.model,
                tools: doc.tools,
                disallowedTools: doc.disallowedTools,
                extraFrontmatter: doc.extraFrontmatter,
                promptBody: doc.promptBody,
                source: source,
                filePath: url.path,
                isEditable: isEditable,
                parseError: nil
            )
        } catch let error as AgentFilesError {
            throw error
        } catch {
            throw AgentFilesError.invalidYAML(String(describing: error))
        }
    }

    /// Picks `preferred` if free; otherwise `preferred-2`, `preferred-3`, …
    /// (supports `-copy` / `-copy-2` style uniqueness from the UI).
    private func uniqueName(preferred: String) throws -> String {
        let trimmed = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AgentFilesError.missingName
        }
        do {
            try AgentNameValidator.validate(trimmed)
        } catch {
            throw AgentFilesError.invalidName(preferred)
        }

        if !fileManager.fileExists(atPath: fileURL(for: trimmed).path) {
            return trimmed
        }

        var n = 2
        while true {
            let candidate = "\(trimmed)-\(n)"
            if !fileManager.fileExists(atPath: fileURL(for: candidate).path) {
                return candidate
            }
            n += 1
            if n > 10_000 {
                throw AgentFilesError.duplicateName(trimmed)
            }
        }
    }
}
