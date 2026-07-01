import SwiftUI

struct SettingsPlaceholderView: View {
    var body: some View {
        Form {
            Section("Grok CLI") {
                LabeledContent("Binary path") {
                    Text("Not configured")
                        .font(AppTypography.mono(12))
                        .foregroundStyle(AppColors.secondaryText)
                }

                HStack {
                    Button("Browse…") {}
                        .disabled(true)
                    Button("Test") {}
                        .disabled(true)
                }
            }

            Section("Authentication") {
                LabeledContent("Status") {
                    Label("Unknown", systemImage: "questionmark.circle")
                        .foregroundStyle(AppColors.secondaryText)
                }

                HStack {
                    Button("Sign In") {}
                        .disabled(true)
                    Button("Sign Out") {}
                        .disabled(true)
                }
            }

            Section("Defaults") {
                LabeledContent("Working directory") {
                    Text("—")
                        .foregroundStyle(AppColors.secondaryText)
                }

                LabeledContent("Model") {
                    Text("grok-default")
                        .font(AppTypography.mono(12))
                        .foregroundStyle(AppColors.secondaryText)
                }

                Toggle("Use ACP transport", isOn: .constant(true))
                    .disabled(true)
                Toggle("Auto-approve tool calls", isOn: .constant(true))
                    .disabled(true)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(AppColors.background)
        .navigationTitle("Settings")
    }
}