import SwiftUI

struct SettingsPlaceholderView: View {
    var body: some View {
        VStack(spacing: 0) {
            PlaceholderBanner(
                phase: "Phase 2 / 8",
                detail: "Grok path, auth, and preferences wiring come in later phases."
            )

            Form {
                Section("Grok CLI") {
                    LabeledContent("Binary path") {
                        Text("Not configured")
                            .font(AppTypography.mono(12))
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }

                Section("Authentication") {
                    LabeledContent("Status") {
                        Label("Unknown", systemImage: "questionmark.circle")
                            .foregroundStyle(AppColors.secondaryText)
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
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(AppColors.background)
            .navigationTitle("Settings")
            .allowsHitTesting(false)
        }
    }
}