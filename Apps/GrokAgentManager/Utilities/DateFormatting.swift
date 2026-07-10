import Foundation

/// Shared relative/absolute date helpers for sidebar rows and banners.
enum DateFormatting {
    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    private static let shortTime: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private static let mediumDate: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    /// e.g. "2h ago", "yesterday"
    static func relative(_ date: Date, relativeTo now: Date = Date()) -> String {
        relative.localizedString(for: date, relativeTo: now)
    }

    static func shortTime(_ date: Date) -> String {
        shortTime.string(from: date)
    }

    static func medium(_ date: Date) -> String {
        mediumDate.string(from: date)
    }
}
