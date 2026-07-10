import SwiftUI
import GrokStorage

/// Left rail: destinations + session list with create / rename / delete.
struct SidebarView: View {
    @Environment(AppModel.self) private var appModel
    @Binding var selection: AppDestination

    @State private var renameTarget: SessionSummary?
    @State private var renameText: String = ""

    var body: some View {
        @Bindable var appModel = appModel

        List(selection: $selection) {
            Section {
                ForEach(AppDestination.allCases) { destination in
                    Label(destination.title, systemImage: destination.systemImage)
                        .tag(destination)
                        .font(.callout)
                }
            } header: {
                Text("Navigate")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(nil)
            }

            if selection == .sessions {
                Section {
                    if appModel.sessions.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No sessions yet")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text("Start a conversation to keep project work organized.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 6)
                    } else {
                        ForEach(appModel.sessions.sortedSessions) { summary in
                            SessionRowView(
                                summary: summary,
                                isSelected: appModel.sessions.selectedSessionId == summary.id
                            )
                            .tag(AppDestination.sessions)
                            .listRowBackground(rowBackground(for: summary.id))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selection = .sessions
                                Task { await appModel.selectSession(id: summary.id) }
                            }
                            .contextMenu {
                                Button("Rename…") {
                                    renameTarget = summary
                                    renameText = summary.title
                                }
                                Button("Delete", role: .destructive) {
                                    Task { await appModel.deleteSession(id: summary.id) }
                                }
                            }
                        }
                    }
                } header: {
                    Text("Recent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            if selection == .sessions {
                newSessionFooter
            }
        }
        .alert(
            "Rename Session",
            isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )
        ) {
            TextField("Title", text: $renameText)
            Button("Save") {
                if let id = renameTarget?.id {
                    let title = renameText
                    Task { await appModel.renameSession(id: id, title: title) }
                }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) {
                renameTarget = nil
            }
        }
    }

    private func rowBackground(for id: UUID) -> some View {
        let selected = appModel.sessions.selectedSessionId == id
        return RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(selected ? Color.accentColor.opacity(0.12) : Color.clear)
            .padding(.horizontal, 4)
    }

    private var newSessionFooter: some View {
        Button {
            Task { await appModel.createSession() }
        } label: {
            Label("New Session", systemImage: "plus")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(12)
        .keyboardShortcut("n", modifiers: [.command])
        .help("Create a new chat session")
    }
}

#Preview {
    SidebarView(selection: .constant(.sessions))
        .environment(AppModel())
        .frame(width: 240, height: 480)
        .preferredColorScheme(.dark)
}
