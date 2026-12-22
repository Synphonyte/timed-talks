#if os(macOS)
import AppKit
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
#endif

extension MarkdownStyler {
    /// Shows Markdown source: the markers stay visible, but muted.
    @MainActor
    static func editor() -> MarkdownStyler {
        let size = PlatformFont.preferredFont(forTextStyle: .body).pointSize
        return MarkdownStyler { block, inline in
            [
                .font: font(block, inline, size: size),
                .foregroundColor: isMuted(block, inline) ? PlatformColor.mutedText : PlatformColor.mainText,
                .strikethroughStyle: inline.contains(.strikethrough) && !inline.contains(.marker)
                    ? NSUnderlineStyle.single.rawValue : 0,
            ]
        }
    }

    private static func isMuted(_ block: MarkdownLine.Block, _ inline: MarkdownLine.InlineStyle) -> Bool {
        inline.contains(.marker) || block == .quote || block == .rule || block == .codeFence
    }

    private static func font(
        _ block: MarkdownLine.Block, _ inline: MarkdownLine.InlineStyle, size: CGFloat
    ) -> PlatformFont {
        var size = size
        var isStrong = inline.contains(.strong)
        if case .heading(let level) = block {
            size *= [1.6, 1.35, 1.15, 1, 1, 1][level - 1]
            isStrong = true
        }
        let isCode = block == .code || block == .codeFence || inline.contains(.code)
        let font: PlatformFont = isCode
            ? .monospacedSystemFont(ofSize: size * 0.9, weight: isStrong ? .bold : .regular)
            : .systemFont(ofSize: size, weight: isStrong ? .bold : .regular)
        return inline.contains(.emphasis) ? font.italic : font
    }
}

private extension PlatformFont {
    /// Unchanged if there is no italic version.
    var italic: PlatformFont {
        #if os(macOS)
        let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(.italic))
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
        #else
        guard let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(.traitItalic))
        else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
        #endif
    }
}

private extension PlatformColor {
    #if os(macOS)
    static var mainText: NSColor { .labelColor }
    static var mutedText: NSColor { .secondaryLabelColor }
    #else
    static var mainText: UIColor { .label }
    static var mutedText: UIColor { .secondaryLabel }
    #endif
}
