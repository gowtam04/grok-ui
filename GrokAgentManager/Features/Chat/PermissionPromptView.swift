import SwiftUI

struct PermissionPromptView: View {
    let prompt: PendingPermissionPrompt
    let onSelect: (String) -> Void
    let onDeny: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColors.accent)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Tool permission required")
                        .font(AppTypography.headline())

                    Text(prompt.toolTitle)
                        .font(AppTypography.callout())
                        .foregroundStyle(AppColors.secondaryText)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Label(prompt.toolName, systemImage: "wrench.and.screwdriver")
                    .font(AppTypography.mono(12))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppColors.codeBackground)
                    .clipShape(Capsule())
            }

            HStack(spacing: 10) {
                ForEach(prompt.options, id: \.optionId) { option in
                    Button(option.name) {
                        onSelect(option.optionId)
                    }
                    .buttonStyle(
                        option.kind.hasPrefix("allow")
                            ? AnyButtonStyle(SettingsPrimaryButtonStyle())
                            : AnyButtonStyle(SettingsSecondaryButtonStyle())
                    )
                }

                Spacer(minLength: 0)

                Button("Deny") {
                    onDeny()
                }
                .buttonStyle(SettingsSecondaryButtonStyle())
            }
        }
        .padding(20)
        .frame(maxWidth: 520)
        .background(AppColors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
    }
}

private struct AnyButtonStyle: ButtonStyle {
    private let _makeBody: (Configuration) -> AnyView

    init<S: ButtonStyle>(_ style: S) {
        _makeBody = { configuration in
            AnyView(style.makeBody(configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _makeBody(configuration)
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