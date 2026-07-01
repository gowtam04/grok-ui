import SwiftUI

/// Lightweight markdown rendering for assistant messages: bold, italic, inline code, and fenced code blocks.
struct MarkdownText: View {
    let content: String

    var body: some View {
        Text(attributedContent)
            .font(AppTypography.body())
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var attributedContent: AttributedString {
        MarkdownParser.parse(content)
    }
}

// MARK: - Parser

private enum MarkdownParser {
    static func parse(_ source: String) -> AttributedString {
        var result = AttributedString()
        let segments = splitFencedCodeBlocks(source)

        for segment in segments {
            switch segment {
            case .codeBlock(let code):
                result.append(makeCodeBlock(code))
            case .prose(let text):
                result.append(parseInline(text))
            }
        }

        return result
    }

    private enum Segment {
        case prose(String)
        case codeBlock(String)
    }

    private static func splitFencedCodeBlocks(_ source: String) -> [Segment] {
        var segments: [Segment] = []
        var remaining = source[...]
        let fence = "```"

        while !remaining.isEmpty {
            guard let openRange = remaining.range(of: fence) else {
                segments.append(.prose(String(remaining)))
                break
            }

            let before = remaining[..<openRange.lowerBound]
            if !before.isEmpty {
                segments.append(.prose(String(before)))
            }

            remaining = remaining[openRange.upperBound...]

            if let closeRange = remaining.range(of: fence) {
                var code = String(remaining[..<closeRange.lowerBound])
                if let firstNewline = code.firstIndex(of: "\n") {
                    code = String(code[code.index(after: firstNewline)...])
                }
                if code.hasSuffix("\n") {
                    code.removeLast()
                }
                segments.append(.codeBlock(code))
                remaining = remaining[closeRange.upperBound...]
            } else {
                segments.append(.prose("```" + String(remaining)))
                break
            }
        }

        return segments
    }

    private static func makeCodeBlock(_ code: String) -> AttributedString {
        var block = AttributedString(code)
        block.font = .system(size: 12, weight: .regular, design: .monospaced)
        block.backgroundColor = AppColors.codeBackground
        if !block.characters.isEmpty {
            block.insert(AttributedString("\n"), at: block.startIndex)
            block.append(AttributedString("\n"))
        }
        return block
    }

    private static func parseInline(_ text: String) -> AttributedString {
        var result = AttributedString()
        var index = text.startIndex

        while index < text.endIndex {
            if text[index...].hasPrefix("**"),
               let (inner, next) = extractDelimited(in: text, from: index, delimiter: "**") {
                var styled = AttributedString(inner)
                styled.inlinePresentationIntent = .stronglyEmphasized
                result.append(styled)
                index = next
                continue
            }

            if text[index...].hasPrefix("*"),
               let (inner, next) = extractDelimited(in: text, from: index, delimiter: "*") {
                var styled = AttributedString(inner)
                styled.inlinePresentationIntent = .emphasized
                result.append(styled)
                index = next
                continue
            }

            if text[index...].hasPrefix("`"),
               let (inner, next) = extractDelimited(in: text, from: index, delimiter: "`") {
                var styled = AttributedString(inner)
                styled.font = .system(size: 12, weight: .regular, design: .monospaced)
                styled.backgroundColor = AppColors.codeBackground
                result.append(styled)
                index = next
                continue
            }

            let nextSpecial = nextSpecialIndex(in: text, from: index) ?? text.endIndex
            result.append(AttributedString(String(text[index..<nextSpecial])))
            index = nextSpecial
        }

        return result
    }

    private static func extractDelimited(
        in text: String,
        from start: String.Index,
        delimiter: String
    ) -> (String, String.Index)? {
        let afterOpen = text.index(start, offsetBy: delimiter.count)
        guard afterOpen < text.endIndex else { return nil }

        guard let closeRange = text[afterOpen...].range(of: delimiter) else { return nil }

        let inner = String(text[afterOpen..<closeRange.lowerBound])
        return (inner, closeRange.upperBound)
    }

    private static func nextSpecialIndex(in text: String, from start: String.Index) -> String.Index? {
        var index = start
        while index < text.endIndex {
            if text[index...].hasPrefix("**") || text[index...].hasPrefix("*") || text[index...].hasPrefix("`") {
                return index
            }
            index = text.index(after: index)
        }
        return nil
    }
}