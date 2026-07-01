import SwiftUI

struct AgentEditorView: View {
    let mode: AgentEditorMode
    @Binding var document: AgentFileDocument
    let originalName: String?
    let existingUserAgentNames: Set<String>
    let isReadOnly: Bool
    var saveError: String?
    var opensInRawYAML: Bool = false
    var initialRawContent: String?
    let onCancel: () -> Void
    let onSave: () -> Void
    let onSaveAndChat: () -> Void

    @State private var showRawYAML = false
    @State private var rawYAMLText = ""
    @State private var rawYAMLParseError: String?

    private var validation: AgentValidationResult {
        let validator = AgentValidator()
        let mode: ValidationMode = originalName == nil ? .create : .update
        return validator.validate(
            document,
            mode: mode,
            existingUserAgentNames: existingUserAgentNames,
            originalName: originalName
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()
                .overlay(AppColors.separator)

            if showRawYAML {
                rawYAMLEditor
            } else {
                structuredEditor
            }

            Divider()
                .overlay(AppColors.separator)

            footer
        }
        .frame(minWidth: 720, minHeight: 520)
        .background(AppColors.background)
        .onAppear {
            if opensInRawYAML, let initialRawContent {
                showRawYAML = true
                rawYAMLText = initialRawContent
                applyRawYAMLToDocument()
            } else {
                syncRawYAMLFromDocument()
            }
        }
        .onChange(of: document) { _, _ in
            if !showRawYAML {
                syncRawYAMLFromDocument()
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(editorTitle)
                    .font(AppTypography.title())

                Text(editorSubtitle)
                    .font(AppTypography.callout())
                    .foregroundStyle(AppColors.secondaryText)
            }

            Spacer()

            if !isReadOnly {
                Toggle("Raw YAML", isOn: $showRawYAML)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: showRawYAML) { _, isRaw in
                        if isRaw {
                            syncRawYAMLFromDocument()
                        } else {
                            applyRawYAMLToDocument()
                        }
                    }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private var structuredEditor: some View {
        HSplitView {
            formColumn
                .frame(minWidth: 280, idealWidth: 320, maxWidth: 380)

            promptColumn
                .frame(minWidth: 360)
        }
        .padding(20)
    }

    private var formColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                editorField(title: "Name", error: fieldError(matching: "Name")) {
                    TextField("my-agent", text: $document.name)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isReadOnly)
                }

                editorField(title: "Description", error: nil) {
                    TextField("Optional summary", text: optionalBinding(\.description))
                        .textFieldStyle(.roundedBorder)
                        .disabled(isReadOnly)
                }

                editorField(title: "Model", error: nil) {
                    TextField("grok-build", text: optionalBinding(\.model))
                        .textFieldStyle(.roundedBorder)
                        .disabled(isReadOnly)
                }

                editorField(title: "Tools", error: nil) {
                    TextField("Read,Grep", text: optionalBinding(\.tools))
                        .textFieldStyle(.roundedBorder)
                        .disabled(isReadOnly)
                }

                editorField(title: "Disallowed Tools", error: nil) {
                    TextField("Shell", text: optionalBinding(\.disallowedTools))
                        .textFieldStyle(.roundedBorder)
                        .disabled(isReadOnly)
                }

                if !validation.errors.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(validation.errors, id: \.self) { error in
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(AppTypography.caption())
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(.trailing, 8)
        }
    }

    private var promptColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("System Prompt")
                .font(AppTypography.headline())

            TextEditor(text: $document.promptBody)
                .font(AppTypography.mono(13))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(AppColors.codeBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(AppColors.separator, lineWidth: 1)
                }
                .disabled(isReadOnly)
        }
    }

    private var rawYAMLEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Full agent file")
                .font(AppTypography.headline())

            TextEditor(text: $rawYAMLText)
                .font(AppTypography.mono(12))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(AppColors.codeBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(AppColors.separator, lineWidth: 1)
                }
                .disabled(isReadOnly)
                .onChange(of: rawYAMLText) { _, _ in
                    applyRawYAMLToDocument()
                }

            if let rawYAMLParseError {
                Label(rawYAMLParseError, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.caption())
                    .foregroundStyle(.orange)
            }
        }
        .padding(20)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.circle")
                    .font(AppTypography.caption())
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
            }

            HStack {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Spacer()

                if !isReadOnly {
                    Button("Save", action: onSave)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!validation.isValid)

                    Button("Save & Chat", action: onSaveAndChat)
                        .buttonStyle(.borderedProminent)
                        .tint(AppColors.accent)
                        .disabled(!validation.isValid)
                }
            }
            .padding(.horizontal, 24)
        }
        .padding(.vertical, 14)
    }

    private var editorTitle: String {
        switch mode {
        case .create:
            return "New Agent"
        case .edit(let name):
            return "Edit \(name)"
        case .view(let name):
            return name
        }
    }

    private var editorSubtitle: String {
        if isReadOnly {
            return "Read-only profile from grok inspect."
        }
        return "Saved to ~/.grok/agents/<name>.md"
    }

    private func editorField<Content: View>(
        title: String,
        error: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.secondaryText)

            content()

            if let error {
                Text(error)
                    .font(AppTypography.caption())
                    .foregroundStyle(.red)
            }
        }
    }

    private func fieldError(matching prefix: String) -> String? {
        validation.errors.first { $0.hasPrefix(prefix) }
    }

    private func optionalBinding(_ keyPath: WritableKeyPath<AgentFileDocument, String?>) -> Binding<String> {
        Binding(
            get: { document[keyPath: keyPath] ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                document[keyPath: keyPath] = trimmed.isEmpty ? nil : trimmed
            }
        )
    }

    private func syncRawYAMLFromDocument() {
        rawYAMLText = (try? AgentFileParser.serialize(document)) ?? ""
        rawYAMLParseError = nil
    }

    private func applyRawYAMLToDocument() {
        do {
            document = try AgentFileParser.parse(rawYAMLText)
            rawYAMLParseError = nil
        } catch {
            rawYAMLParseError = error.localizedDescription
        }
    }
}