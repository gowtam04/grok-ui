import AppKit
import SwiftUI

enum AppColors {
    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: nil, dynamicProvider: { appearance in
                switch appearance.bestMatch(from: [.darkAqua, .aqua]) {
                case .darkAqua, .vibrantDark:
                    return dark
                default:
                    return light
                }
            })
        )
    }

    /// Primary background — dark charcoal in dark mode, light gray in light mode.
    static let background = adaptive(
        light: NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1),
        dark: NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
    )

    static let sidebarBackground = adaptive(
        light: NSColor(red: 0.93, green: 0.93, blue: 0.94, alpha: 1),
        dark: NSColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1)
    )

    static let cardBackground = adaptive(
        light: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        dark: NSColor(red: 0.17, green: 0.17, blue: 0.18, alpha: 1)
    )

    static let separator = adaptive(
        light: NSColor.black.withAlphaComponent(0.12),
        dark: NSColor.white.withAlphaComponent(0.08)
    )

    static let accent = Color(red: 0.35, green: 0.62, blue: 1.0)

    static let secondaryText = adaptive(
        light: NSColor(red: 0.4, green: 0.4, blue: 0.42, alpha: 1),
        dark: NSColor(white: 0.55, alpha: 1)
    )

    static let codeBackground = adaptive(
        light: NSColor(red: 0.94, green: 0.94, blue: 0.95, alpha: 1),
        dark: NSColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1)
    )

    static let sidebarSelection = adaptive(
        light: NSColor(red: 0.0, green: 0.48, blue: 1.0, alpha: 0.15),
        dark: NSColor(red: 0.35, green: 0.62, blue: 1.0, alpha: 0.22)
    )
}