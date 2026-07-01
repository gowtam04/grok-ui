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

    /// Deeper canvas behind the main chat area.
    static let canvasBackground = adaptive(
        light: NSColor(red: 0.94, green: 0.94, blue: 0.95, alpha: 1),
        dark: NSColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)
    )

    /// Sidebar and right-rail background.
    static let railBackground = adaptive(
        light: NSColor(red: 0.93, green: 0.93, blue: 0.94, alpha: 1),
        dark: NSColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1)
    )

    static let sidebarBackground = railBackground

    static let cardBackground = adaptive(
        light: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        dark: NSColor(red: 0.17, green: 0.17, blue: 0.18, alpha: 1)
    )

    /// Floating composer and elevated cards.
    static let elevatedSurface = adaptive(
        light: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.96),
        dark: NSColor(red: 0.14, green: 0.14, blue: 0.15, alpha: 0.92)
    )

    static let separator = adaptive(
        light: NSColor.black.withAlphaComponent(0.12),
        dark: NSColor.white.withAlphaComponent(0.08)
    )

    static let accent = Color(red: 0.35, green: 0.62, blue: 1.0)

    static let focusBorder = accent.opacity(0.55)

    static let modeAccent = Color(red: 1.0, green: 0.55, blue: 0.2)

    static let secondaryText = adaptive(
        light: NSColor(red: 0.4, green: 0.4, blue: 0.42, alpha: 1),
        dark: NSColor(white: 0.45, alpha: 1)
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