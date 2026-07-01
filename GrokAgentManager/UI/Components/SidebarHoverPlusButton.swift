import SwiftUI

struct SidebarHoverPlusButton: View {
    let isVisible: Bool
    var isEnabled: Bool = true
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isEnabled ? AppColors.secondaryText : AppColors.secondaryText.opacity(0.4))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .opacity(isVisible && isEnabled ? 1 : 0)
        .allowsHitTesting(isVisible && isEnabled)
        .animation(.easeInOut(duration: 0.15), value: isVisible)
    }
}

private struct SidebarIsHoveredKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var sidebarIsHovered: Bool {
        get { self[SidebarIsHoveredKey.self] }
        set { self[SidebarIsHoveredKey.self] = newValue }
    }
}