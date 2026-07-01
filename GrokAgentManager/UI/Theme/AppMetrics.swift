import SwiftUI

enum AppMetrics {
    static let cornerRadiusSmall: CGFloat = 8
    static let cornerRadiusMedium: CGFloat = 12
    static let cornerRadiusLarge: CGFloat = 16

    static let composerMaxWidth: CGFloat = 640
    static let contextBarMaxWidth: CGFloat = 640

    static let sidebarMinWidth: CGFloat = 220
    static let sidebarIdealWidth: CGFloat = 260
    static let sidebarMaxWidth: CGFloat = 300

    static let floatingShadowRadius: CGFloat = 16
    static let floatingShadowY: CGFloat = 6

    static let focusBorderWidth: CGFloat = 1
}

extension View {
    func elevatedSurfaceStyle(cornerRadius: CGFloat = AppMetrics.cornerRadiusMedium) -> some View {
        self
            .background(AppColors.elevatedSurface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(AppColors.separator, lineWidth: 1)
            }
            .shadow(
                color: .black.opacity(0.28),
                radius: AppMetrics.floatingShadowRadius,
                y: AppMetrics.floatingShadowY
            )
    }
}