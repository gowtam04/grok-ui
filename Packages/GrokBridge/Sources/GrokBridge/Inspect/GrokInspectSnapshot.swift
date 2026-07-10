import Foundation
import GrokDomain

// MARK: - Snapshot

/// Parsed view of `grok inspect --json` (api-design §1, component-design §2.7).
///
/// Only fields needed by the app are decoded; unknown keys are ignored for
/// forward compatibility with newer grok versions.
public struct GrokInspectSnapshot: Equatable, Sendable {
    public var grokVersion: String?
    public var channel: String?
    public var cwd: String?
    public var projectRoot: String?
    public var projectTrusted: Bool?
    public var agents: [InspectAgent]
    /// Model ids when present in inspect JSON (often empty on current CLI).
    public var models: [InspectModel]
    public var skills: [InspectSkill]
    /// Auth hints when inspect includes an auth / user section (optional today).
    public var authHint: InspectAuthHint?
    /// Login policy block when present (not the same as session auth status).
    public var loginPolicyAPIKeyAuthDisabled: Bool?

    public init(
        grokVersion: String? = nil,
        channel: String? = nil,
        cwd: String? = nil,
        projectRoot: String? = nil,
        projectTrusted: Bool? = nil,
        agents: [InspectAgent] = [],
        models: [InspectModel] = [],
        skills: [InspectSkill] = [],
        authHint: InspectAuthHint? = nil,
        loginPolicyAPIKeyAuthDisabled: Bool? = nil
    ) {
        self.grokVersion = grokVersion
        self.channel = channel
        self.cwd = cwd
        self.projectRoot = projectRoot
        self.projectTrusted = projectTrusted
        self.agents = agents
        self.models = models
        self.skills = skills
        self.authHint = authHint
        self.loginPolicyAPIKeyAuthDisabled = loginPolicyAPIKeyAuthDisabled
    }
}

// MARK: - Agents

/// One agent entry from inspect inventory.
public struct InspectAgent: Equatable, Sendable {
    public var name: String
    public var description: String?
    /// Raw `source.type` from JSON: `builtin`, `user`, `project`, `plugin`, …
    public var sourceType: String
    public var filePath: String?
    public var pluginName: String?

    public init(
        name: String,
        description: String? = nil,
        sourceType: String,
        filePath: String? = nil,
        pluginName: String? = nil
    ) {
        self.name = name
        self.description = description
        self.sourceType = sourceType
        self.filePath = filePath
        self.pluginName = pluginName
    }

    /// Map inspect source type → domain `AgentSource`.
    /// Plugin / unknown sources are treated as built-in (read-only inventory).
    public var domainSource: AgentSource {
        switch sourceType.lowercased() {
        case "user":
            return .user
        case "project":
            return .project
        case "builtin", "built_in", "built-in", "plugin":
            return .builtIn
        default:
            return .builtIn
        }
    }
}

// MARK: - Models

/// Model entry when inspect (or a future schema) lists models.
public struct InspectModel: Equatable, Sendable {
    public var id: String
    public var isDefault: Bool?

    public init(id: String, isDefault: Bool? = nil) {
        self.id = id
        self.isDefault = isDefault
    }
}

// MARK: - Skills

/// Skill entry from inspect (optional inventory; used for diagnostics / future UI).
public struct InspectSkill: Equatable, Sendable {
    public var name: String
    public var description: String?
    public var sourceType: String?
    public var filePath: String?
    public var userInvocable: Bool?

    public init(
        name: String,
        description: String? = nil,
        sourceType: String? = nil,
        filePath: String? = nil,
        userInvocable: Bool? = nil
    ) {
        self.name = name
        self.description = description
        self.sourceType = sourceType
        self.filePath = filePath
        self.userInvocable = userInvocable
    }
}

// MARK: - Auth hint (from inspect JSON only)

/// Non-secret auth fields when present under inspect `auth` / `user` / similar.
public struct InspectAuthHint: Equatable, Sendable {
    /// Explicit authenticated flag when provided by CLI.
    public var isAuthenticated: Bool?
    public var usernameOrHint: String?
    public var detailMessage: String?

    public init(
        isAuthenticated: Bool? = nil,
        usernameOrHint: String? = nil,
        detailMessage: String? = nil
    ) {
        self.isAuthenticated = isAuthenticated
        self.usernameOrHint = usernameOrHint
        self.detailMessage = detailMessage
    }
}

// MARK: - Parsing

extension GrokInspectSnapshot {
    /// Decode a full inspect JSON document (pretty-printed or compact).
    public static func parse(jsonData: Data) throws -> GrokInspectSnapshot {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed])
        } catch {
            throw BridgeError.inspectFailed(
                detail: "invalid JSON: \(error.localizedDescription)"
            )
        }
        guard let root = object as? [String: Any] else {
            throw BridgeError.inspectFailed(detail: "inspect root is not a JSON object")
        }
        return parse(root: root)
    }

    /// Decode from a UTF-8 string (joined stdout of `grok inspect --json`).
    public static func parse(jsonString: String) throws -> GrokInspectSnapshot {
        let trimmed = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw BridgeError.inspectFailed(detail: "empty inspect output")
        }
        guard let data = trimmed.data(using: .utf8) else {
            throw BridgeError.inspectFailed(detail: "inspect output is not valid UTF-8")
        }
        return try parse(jsonData: data)
    }

    static func parse(root: [String: Any]) -> GrokInspectSnapshot {
        let agents = parseAgents(root["agents"])
        let models = parseModels(root["models"])
        let skills = parseSkills(root["skills"])
        let authHint = parseAuthHint(root)
        let loginPolicy = root["loginPolicy"] as? [String: Any]
        let apiKeyDisabled = loginPolicy?["apiKeyAuthDisabled"] as? Bool

        return GrokInspectSnapshot(
            grokVersion: root["grokVersion"] as? String,
            channel: root["channel"] as? String,
            cwd: root["cwd"] as? String,
            projectRoot: root["projectRoot"] as? String,
            projectTrusted: root["projectTrusted"] as? Bool,
            agents: agents,
            models: models,
            skills: skills,
            authHint: authHint,
            loginPolicyAPIKeyAuthDisabled: apiKeyDisabled
        )
    }

    // MARK: Agents

    private static func parseAgents(_ value: Any?) -> [InspectAgent] {
        guard let array = value as? [Any] else { return [] }
        var result: [InspectAgent] = []
        result.reserveCapacity(array.count)
        for item in array {
            guard let obj = item as? [String: Any] else { continue }
            guard let name = obj["name"] as? String, !name.isEmpty else { continue }
            let source = obj["source"] as? [String: Any]
            let sourceType = (source?["type"] as? String) ?? "unknown"
            let path = source?["path"] as? String
            let pluginName = source?["plugin_name"] as? String
                ?? source?["pluginName"] as? String
            result.append(
                InspectAgent(
                    name: name,
                    description: obj["description"] as? String,
                    sourceType: sourceType,
                    filePath: path,
                    pluginName: pluginName
                )
            )
        }
        return result
    }

    // MARK: Models

    private static func parseModels(_ value: Any?) -> [InspectModel] {
        guard let value else { return [] }

        // ["id1", "id2"]
        if let strings = value as? [String] {
            return strings
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { InspectModel(id: $0) }
        }

        // [{ "id": "…", "default": true }, …] or { "name": "…" }
        if let array = value as? [Any] {
            var result: [InspectModel] = []
            for item in array {
                if let s = item as? String {
                    let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        result.append(InspectModel(id: trimmed))
                    }
                    continue
                }
                guard let obj = item as? [String: Any] else { continue }
                let id = (obj["id"] as? String)
                    ?? (obj["name"] as? String)
                    ?? (obj["model"] as? String)
                guard let id, !id.isEmpty else { continue }
                let isDefault = obj["default"] as? Bool
                    ?? obj["isDefault"] as? Bool
                    ?? obj["is_default"] as? Bool
                result.append(InspectModel(id: id, isDefault: isDefault))
            }
            return result
        }

        // { "default": "…", "available": [...] }
        if let obj = value as? [String: Any] {
            var result: [InspectModel] = []
            let defaultId = obj["default"] as? String
            if let available = obj["available"] {
                result = parseModels(available)
            } else if let models = obj["models"] {
                result = parseModels(models)
            }
            if let defaultId, !defaultId.isEmpty {
                if let idx = result.firstIndex(where: { $0.id == defaultId }) {
                    result[idx] = InspectModel(id: defaultId, isDefault: true)
                } else {
                    result.insert(InspectModel(id: defaultId, isDefault: true), at: 0)
                }
            }
            return result
        }

        return []
    }

    // MARK: Skills

    private static func parseSkills(_ value: Any?) -> [InspectSkill] {
        guard let array = value as? [Any] else { return [] }
        var result: [InspectSkill] = []
        for item in array {
            guard let obj = item as? [String: Any] else { continue }
            guard let name = obj["name"] as? String, !name.isEmpty else { continue }
            let source = obj["source"] as? [String: Any]
            result.append(
                InspectSkill(
                    name: name,
                    description: obj["description"] as? String,
                    sourceType: source?["type"] as? String,
                    filePath: source?["path"] as? String,
                    userInvocable: obj["userInvocable"] as? Bool
                        ?? obj["user_invocable"] as? Bool
                )
            )
        }
        return result
    }

    // MARK: Auth hints (optional sections)

    private static func parseAuthHint(_ root: [String: Any]) -> InspectAuthHint? {
        // Prefer explicit auth / authentication objects.
        if let auth = root["auth"] as? [String: Any] {
            return authHint(from: auth)
        }
        if let auth = root["authentication"] as? [String: Any] {
            return authHint(from: auth)
        }
        if let user = root["user"] as? [String: Any] {
            return authHint(from: user)
        }
        // Top-level authenticated flag.
        if let authenticated = root["authenticated"] as? Bool {
            let hint = (root["email"] as? String)
                ?? (root["username"] as? String)
                ?? (root["userId"] as? String)
            return InspectAuthHint(isAuthenticated: authenticated, usernameOrHint: hint)
        }
        return nil
    }

    private static func authHint(from obj: [String: Any]) -> InspectAuthHint {
        let isAuthenticated = obj["authenticated"] as? Bool
            ?? obj["isAuthenticated"] as? Bool
            ?? obj["loggedIn"] as? Bool
            ?? obj["logged_in"] as? Bool

        let usernameOrHint = (obj["email"] as? String)
            ?? (obj["username"] as? String)
            ?? (obj["name"] as? String)
            ?? (obj["user"] as? String)
            ?? (obj["userId"] as? String)
            ?? (obj["user_id"] as? String)

        let detail = (obj["message"] as? String)
            ?? (obj["detail"] as? String)
            ?? (obj["error"] as? String)

        // Presence of identity fields without explicit flag still counts as a hint.
        let inferredAuth: Bool?
        if let isAuthenticated {
            inferredAuth = isAuthenticated
        } else if usernameOrHint != nil {
            inferredAuth = true
        } else {
            inferredAuth = nil
        }

        return InspectAuthHint(
            isAuthenticated: inferredAuth,
            usernameOrHint: usernameOrHint,
            detailMessage: detail
        )
    }
}
