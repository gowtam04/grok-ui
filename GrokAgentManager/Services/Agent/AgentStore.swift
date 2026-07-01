import Foundation
import Observation

@MainActor
@Observable
final class AgentStore {
    static let userAgentsDirectoryName = ".grok/agents"

    private(set) var cachedAgents: [AgentProfile] = []
    private(set) var lastSuccessfulFetch: Date?

    private let fileManager: FileManager
    private var inspectService: GrokInspectService?
    private let validator = AgentValidator()

    var grokURL: URL? {
        didSet {
            inspectService = grokURL.map { GrokInspectService(grokURL: $0) }
        }
    }

    var userAgentsDirectory: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(Self.userAgentsDirectoryName, isDirectory: true)
    }

    init(fileManager: FileManager = .default, grokURL: URL? = nil) {
        self.fileManager = fileManager
        self.grokURL = grokURL
        if let grokURL {
            self.inspectService = GrokInspectService(grokURL: grokURL)
        }
    }

    func listAgents(cwd: URL?) async throws -> [AgentProfile] {
        guard let inspectService else {
            throw AgentStoreError.grokUnavailable
        }

        let inspectAgents = try await inspectService.fetchAgents(cwd: cwd)
        let agents = enrichAgentsFromDisk(inspectAgents)
        cachedAgents = agents
        lastSuccessfulFetch = Date()
        return agents
    }

    func listAgentsUsingCacheOnFailure(cwd: URL?) async -> (agents: [AgentProfile], isStale: Bool, error: Error?) {
        do {
            let agents = try await listAgents(cwd: cwd)
            return (agents, false, nil)
        } catch {
            let diskAgents = enrichAgentsFromDisk(cachedAgents)
            if diskAgents.isEmpty {
                return (enrichAgentsFromDisk([]), false, error)
            }
            cachedAgents = diskAgents
            return (diskAgents, true, error)
        }
    }

    func loadRawContent(for name: String) throws -> String {
        let fileURL = userAgentFileURL(for: name)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            throw AgentStoreError.agentNotFound(name)
        }

        do {
            return try String(contentsOf: fileURL, encoding: .utf8)
        } catch {
            throw AgentStoreError.ioFailed(error.localizedDescription)
        }
    }

    func knownAgentNames(from agents: [AgentProfile]) -> Set<String> {
        Set(
            agents
                .filter { $0.parseError == nil }
                .map(\.name)
        )
    }

    func loadForEdit(name: String) throws -> AgentFileDocument {
        let fileURL = userAgentFileURL(for: name)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            throw AgentStoreError.agentNotFound(name)
        }

        do {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            return try AgentFileParser.parse(content)
        } catch let error as AgentFileParserError {
            throw AgentStoreError.parseFailed(error.localizedDescription)
        } catch {
            throw AgentStoreError.ioFailed(error.localizedDescription)
        }
    }

    func save(_ document: AgentFileDocument, originalName: String? = nil) throws {
        let validation = validator.validate(
            document,
            mode: originalName == nil ? .create : .update,
            existingUserAgentNames: existingUserAgentNames(excluding: originalName),
            originalName: originalName
        )

        guard validation.isValid else {
            throw AgentStoreError.validationFailed(validation.errors.joined(separator: " "))
        }

        try ensureUserAgentsDirectoryExists()

        let targetURL = userAgentFileURL(for: document.name)
        if originalName == nil, fileManager.fileExists(atPath: targetURL.path) {
            throw AgentStoreError.fileAlreadyExists(document.name)
        }

        if let originalName, originalName != document.name {
            let originalURL = userAgentFileURL(for: originalName)
            guard fileManager.fileExists(atPath: originalURL.path) else {
                throw AgentStoreError.agentNotFound(originalName)
            }
            if fileManager.fileExists(atPath: targetURL.path) {
                throw AgentStoreError.fileAlreadyExists(document.name)
            }
            try fileManager.removeItem(at: originalURL)
        }

        let serialized = try AgentFileParser.serialize(document)
        do {
            try serialized.write(to: targetURL, atomically: true, encoding: .utf8)
        } catch {
            throw AgentStoreError.ioFailed(error.localizedDescription)
        }
    }

    func delete(name: String) throws {
        let fileURL = userAgentFileURL(for: name)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            throw AgentStoreError.agentNotFound(name)
        }

        do {
            try fileManager.removeItem(at: fileURL)
        } catch {
            throw AgentStoreError.ioFailed(error.localizedDescription)
        }
    }

    func duplicate(name: String) throws -> AgentFileDocument {
        var document = try loadForEdit(name: name)
        let suggestedName = validator.suggestDuplicateName(
            from: document.name,
            existingUserAgentNames: existingUserAgentNames()
        )
        document.name = suggestedName
        return document
    }

    func userAgentFileURL(for name: String) -> URL {
        userAgentsDirectory.appendingPathComponent("\(name).md", isDirectory: false)
    }

    // MARK: - Private

    private func ensureUserAgentsDirectoryExists() throws {
        if !fileManager.fileExists(atPath: userAgentsDirectory.path) {
            do {
                try fileManager.createDirectory(at: userAgentsDirectory, withIntermediateDirectories: true)
            } catch {
                throw AgentStoreError.ioFailed(error.localizedDescription)
            }
        }
    }

    private func enrichAgentsFromDisk(_ agents: [AgentProfile]) -> [AgentProfile] {
        var merged = agents
        var indexByName = Dictionary(uniqueKeysWithValues: merged.enumerated().map { ($1.name, $0) })

        guard fileManager.fileExists(atPath: userAgentsDirectory.path),
              let urls = try? fileManager.contentsOfDirectory(
                  at: userAgentsDirectory,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return merged
        }

        for url in urls where url.pathExtension == "md" {
            let fileName = url.deletingPathExtension().lastPathComponent
            guard let content = try? String(contentsOf: url, encoding: .utf8) else {
                continue
            }

            do {
                let document = try AgentFileParser.parse(content)
                if let index = indexByName[fileName] {
                    let existing = merged[index]
                    if existing.parseError != nil {
                        merged[index] = AgentProfile(
                            name: document.name,
                            description: document.description,
                            model: document.model,
                            source: .user,
                            filePath: url,
                            isEditable: true
                        )
                    }
                } else {
                    merged.append(
                        AgentProfile(
                            name: document.name,
                            description: document.description,
                            model: document.model,
                            source: .user,
                            filePath: url
                        )
                    )
                    indexByName[document.name] = merged.count - 1
                }
            } catch {
                let parseError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                if let index = indexByName[fileName] {
                    let existing = merged[index]
                    merged[index] = AgentProfile(
                        name: existing.name,
                        description: existing.description,
                        model: existing.model,
                        source: .user,
                        filePath: url,
                        isEditable: true,
                        parseError: parseError
                    )
                } else {
                    merged.append(
                        AgentProfile(
                            name: fileName,
                            source: .user,
                            filePath: url,
                            parseError: parseError
                        )
                    )
                    indexByName[fileName] = merged.count - 1
                }
            }
        }

        return merged
    }

    private func existingUserAgentNames(excluding excludedName: String? = nil) -> Set<String> {
        guard fileManager.fileExists(atPath: userAgentsDirectory.path) else {
            return []
        }

        guard let urls = try? fileManager.contentsOfDirectory(
            at: userAgentsDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var names = Set<String>()
        for url in urls where url.pathExtension == "md" {
            let fileName = url.deletingPathExtension().lastPathComponent
            if let excludedName, excludedName == fileName {
                continue
            }
            names.insert(fileName)
        }
        return names
    }
}