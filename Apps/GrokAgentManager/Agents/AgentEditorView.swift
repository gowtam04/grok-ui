import SwiftUI
import GrokDomain

/// Agent editor: frontmatter form + prompt body.
struct AgentEditorView: View {
    @Bindable var model: AgentEditorModel
    var onSave: (AgentProfile) -> Void
    var onCancel: () -> Void
    var onSaveAndChat: ((AgentProfile) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                content
                    .padding(20)
            }
            Divider()
            footer
        }
        .frame(minWidth: 560, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isNew ? "New Agent" : (model.isEditable ? "Edit Agent" : "View Agent"))
                    .font(.title3.weight(.semibold))
                if !model.isEditable {
                    Text("Built-in and project agents are read-only")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("Raw YAML", isOn: $model.showRawYAML)
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!model.isEditable)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        if model.showRawYAML {
            VStack(alignment: .leading, spacing: 8) {
                Text("Frontmatter preview")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextEditor(text: $model.rawYAML)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 160)
                    .disabled(true)
                    .opacity(0.85)
                Text("Editing structured fields is preferred in v1. Raw YAML is display-only.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }

        formFields
            .disabled(!model.isEditable)

        VStack(alignment: .leading, spacing: 8) {
            Text("System prompt")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            TextEditor(text: $model.promptBody)
                .font(.body)
                .frame(minHeight: 200)
                .padding(8)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        }
                }
                .disabled(!model.isEditable)
        }
    }

    private var formFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            field(title: "Name", required: true) {
                TextField("my-agent", text: $model.name)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: model.name) { _, _ in model.validateName() }
            }
            if let nameError = model.nameError {
                Text(nameError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            field(title: "Description") {
                TextField("Short summary for the card", text: $model.descriptionText)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(alignment: .top, spacing: 12) {
                field(title: "Model") {
                    TextField("optional", text: $model.model)
                        .textFieldStyle(.roundedBorder)
                }
                field(title: "Tools") {
                    TextField("comma-separated", text: $model.tools)
                        .textFieldStyle(.roundedBorder)
                }
            }

            field(title: "Disallowed tools") {
                TextField("comma-separated", text: $model.disallowedTools)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private func field<Content: View>(title: String, required: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if required {
                    Text("*")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                }
            }
            content()
        }
    }

    private var footer: some View {
        HStack {
            if let formError = model.formError {
                Text(formError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
            Button("Cancel", action: onCancel)
                .keyboardShortcut(.cancelAction)
            if model.isEditable {
                if let onSaveAndChat {
                    Button("Save & Chat") {
                        let profile = model.makeProfile()
                        guard model.canSave else { return }
                        onSaveAndChat(profile)
                    }
                    .disabled(!model.canSave)
                }
                Button("Save") {
                    model.validateName()
                    guard model.canSave else { return }
                    onSave(model.makeProfile())
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canSave)
                .keyboardShortcut(.defaultAction)
            } else {
                Button("Done", action: onCancel)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

#Preview {
    AgentEditorView(
        model: AgentEditorModel(
            profile: AgentProfile(
                name: "demo",
                description: "Demo agent",
                model: nil,
                tools: nil,
                disallowedTools: nil,
                extraFrontmatter: [:],
                promptBody: "You are helpful.\n",
                source: .user,
                filePath: nil,
                isEditable: true,
                parseError: nil
            ),
            isNew: true
        ),
        onSave: { _ in },
        onCancel: {}
    )
    .frame(width: 640, height: 560)
    .preferredColorScheme(.dark)
}
