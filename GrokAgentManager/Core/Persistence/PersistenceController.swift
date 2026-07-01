import Foundation
import SwiftData

enum PersistenceController {
    static let schema = Schema([
        ChatSession.self,
        ChatMessage.self,
        ToolCallEvent.self,
        PlanEntry.self,
    ])

    static let shared: ModelContainer = {
        let storeURL = applicationSupportDirectory
            .appendingPathComponent("default.store", isDirectory: false)

        let configuration = ModelConfiguration(
            schema: schema,
            url: storeURL,
            allowsSave: true
        )

        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to create persistent ModelContainer: \(error)")
        }
    }()

    /// Fresh in-memory container for tests (not a singleton — avoids cross-test pollution).
    static var inMemory: ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true
        )

        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to create in-memory ModelContainer: \(error)")
        }
    }

    private static var applicationSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = base.appendingPathComponent("GrokAgentManager", isDirectory: true)

        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        return directory
    }
}