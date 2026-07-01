import SwiftUI

enum AppColors {
    /// Primary charcoal background (~#1c1c1e)
    static let background = Color(red: 0.11, green: 0.11, blue: 0.12)

    /// Slightly elevated sidebar surface
    static let sidebarBackground = Color(red: 0.13, green: 0.13, blue: 0.14)

    /// Elevated card / panel surfaces
    static let cardBackground = Color(red: 0.17, green: 0.17, blue: 0.18)

    /// Subtle divider lines
    static let separator = Color.white.opacity(0.08)

    /// Primary accent for actions
    static let accent = Color(red: 0.35, green: 0.62, blue: 1.0)

    /// Muted secondary labels
    static let secondaryText = Color(white: 0.55)

    /// Monospaced / code regions
    static let codeBackground = Color(red: 0.09, green: 0.09, blue: 0.10)
}