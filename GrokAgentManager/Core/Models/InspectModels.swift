import Foundation

struct InspectResponse: Decodable {
    let grokVersion: String?
    let agents: [InspectAgent]

    enum CodingKeys: String, CodingKey {
        case grokVersion
        case agents
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        grokVersion = try container.decodeIfPresent(String.self, forKey: .grokVersion)
        agents = try container.decodeIfPresent([InspectAgent].self, forKey: .agents) ?? []
    }
}

struct InspectAgent: Decodable, Equatable {
    let name: String
    let description: String?
    let model: String?
    let source: InspectAgentSource
}

struct InspectAgentSource: Decodable, Equatable {
    let type: String
    let path: String?
}