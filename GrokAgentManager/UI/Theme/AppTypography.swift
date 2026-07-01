import SwiftUI

enum AppTypography {
    static func largeTitle() -> Font {
        .system(size: 28, weight: .semibold, design: .default)
    }

    static func displayPrompt() -> Font {
        .system(size: 28, weight: .semibold, design: .default)
    }

    static func title() -> Font {
        .system(size: 22, weight: .semibold, design: .default)
    }

    static func headline() -> Font {
        .system(.headline, design: .default)
    }

    static func body() -> Font {
        .system(.body, design: .default)
    }

    static func callout() -> Font {
        .system(.callout, design: .default)
    }

    static func caption() -> Font {
        .system(.caption, design: .default)
    }

    static func mono(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }
}