import SwiftUI
import GrokAgentFiles
import GrokBridge
import GrokDomain
import GrokStorage

@main
struct GrokAgentManagerApp: App {
    @State private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appModel)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1280, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Session") {
                    Task { await appModel.createSession() }
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("Send Message") {
                    Task { await appModel.sendChatIfAllowed() }
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(!appModel.canSendChat)

                Button("Stop Generation") {
                    Task { await appModel.chat.stopStreaming() }
                }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(!appModel.chat.isStreaming)
            }

            CommandMenu("Session") {
                Button("Sign In…") {
                    Task { await appModel.signIn() }
                }
                Button("Restart Session Process") {
                    Task { await appModel.chat.restartProcess() }
                }
                .disabled(appModel.chat.isStreaming)
            }
        }
    }
}

// Ensure package products stay linked (concrete types, not deprecated placeholders).
enum PackageLinkSmoke {
    static let preferencesSuite = PreferencesStore.suiteName
    static let sessionDocVersion = SessionDocument.currentVersion
    static let agentsDir = UserAgentsDirectory.defaultURL
    static let resolver = GrokBinaryResolver.self
}
