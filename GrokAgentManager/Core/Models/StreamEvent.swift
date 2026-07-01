import Foundation

enum StreamEvent: Equatable {
    case messageChunk(String)
    case thoughtChunk(String)
    case turnComplete(stopReason: String?)
    case error(GrokIntegrationError)
    case toolCall
    case toolCallUpdate
    case plan
}