import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settingsStore

    @State private var viewModel: SettingsViewModel?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                grokCLISection

                authSection

                defaultsSection
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppColors.background)
        .task {
            if viewModel == nil {
                viewModel = SettingsViewModel(
                    settingsStore: settingsStore,
                    onGrokResolved: { url, version in
                        appState.resolvedGrokPath = url
                        appState.grokFound = url != nil
                        appState.grokVersion = version
                    }
                )
            }

            await viewModel?.bootstrap(
                launchResolvedPath: appState.resolvedGrokPath,
                launchVersion: appState.grokVersion
            )
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Settings")
                .font(AppTypography.largeTitle())
                .foregroundStyle(.primary)

            Text("Configure the Grok CLI bridge and session defaults.")
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.secondaryText)
        }
    }

    // MARK: - Grok CLI

    @ViewBuilder
    private var grokCLISection: some View {
        if let viewModel {
            SettingsSectionCard(title: "Grok CLI", icon: "terminal") {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Binary path")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                            .textCase(.uppercase)
                            .tracking(0.6)

                        HStack(spacing: 10) {
                            TextField("~/.grok/bin/grok", text: Bindable(viewModel).grokPathText)
                                .textFieldStyle(.plain)
                                .font(AppTypography.mono(13))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AppColors.codeBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(AppColors.separator, lineWidth: 1)
                                }

                            Button("Browse…") {
                                viewModel.browseForGrokBinary()
                            }
                            .buttonStyle(SettingsSecondaryButtonStyle())
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            Task { await viewModel.testConnection() }
                        } label: {
                            HStack(spacing: 6) {
                                if viewModel.testStatus == .testing {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                }
                                Text(viewModel.testStatus == .testing ? "Testing…" : "Test Connection")
                            }
                        }
                        .buttonStyle(SettingsPrimaryButtonStyle())
                        .disabled(viewModel.testStatus == .testing)

                        if let version = viewModel.displayVersion {
                            Label(version, systemImage: "checkmark.seal.fill")
                                .font(AppTypography.mono(12))
                                .foregroundStyle(Color.green.opacity(0.85))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }

                    if let notice = viewModel.pathMismatchNotice {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(AppColors.accent)
                            Text(notice)
                                .font(AppTypography.caption())
                                .foregroundStyle(AppColors.secondaryText)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppColors.accent.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if let error = viewModel.testErrorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(AppTypography.caption())
                                .foregroundStyle(AppColors.secondaryText)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    Text("Path is saved only after a successful connection test.")
                        .font(AppTypography.caption())
                        .foregroundStyle(AppColors.secondaryText.opacity(0.8))
                }
            }
        }
    }

    // MARK: - Auth

    private var authSection: some View {
        SettingsSectionCard(title: "Authentication", icon: "person.badge.key") {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Login status")
                        .font(AppTypography.caption())
                        .foregroundStyle(AppColors.secondaryText)
                    Text("Unknown")
                        .font(AppTypography.body())
                }

                Spacer()

                Label("Unknown", systemImage: "questionmark.circle")
                    .font(AppTypography.callout())
                    .foregroundStyle(AppColors.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(AppColors.codeBackground)
                    .clipShape(Capsule())
            }
        }
    }

    // MARK: - Defaults

    private var defaultsSection: some View {
        SettingsSectionCard(title: "Defaults", icon: "slider.horizontal.3") {
            VStack(spacing: 14) {
                SettingsReadOnlyRow(
                    label: "Working directory",
                    value: settingsStore.settings.defaultCwd,
                    monospaced: true
                )

                Divider()
                    .overlay(AppColors.separator)

                SettingsReadOnlyRow(
                    label: "Model",
                    value: settingsStore.settings.defaultModel,
                    monospaced: true
                )

                Text("Editable in a later phase.")
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText.opacity(0.7))
            }
        }
    }
}

// MARK: - Components

private struct SettingsSectionCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.accent)

                Text(title)
                    .font(AppTypography.headline())
            }

            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
    }
}

private struct SettingsReadOnlyRow: View {
    let label: String
    let value: String
    var monospaced: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.secondaryText)
                .frame(width: 140, alignment: .leading)

            Text(value)
                .font(monospaced ? AppTypography.mono(12) : AppTypography.body())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 0)
        }
    }
}

private struct SettingsPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTypography.callout())
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppColors.accent.opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct SettingsSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTypography.callout())
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppColors.codeBackground.opacity(configuration.isPressed ? 0.7 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppColors.separator, lineWidth: 1)
            }
    }
}