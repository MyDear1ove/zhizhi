import Foundation
import AppKit

// MARK: - Color helpers

public extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - Typography and palette

public struct Typography: Equatable {
    public var theme: ThemeName
    public var fontFamily: FontFamily
    public var fontSize: CGFloat
    public var lineHeight: CGFloat
    public var framelessInk: FramelessInk
    public var linesPerPage: Int
    public var textOpacity: CGFloat

    public init(
        theme: ThemeName = .frameless,
        fontFamily: FontFamily = .songti,
        fontSize: CGFloat = 23,
        lineHeight: CGFloat = 1.8,
        framelessInk: FramelessInk = .ivory,
        linesPerPage: Int = 0,
        textOpacity: CGFloat = 1.0
    ) {
        self.theme = theme
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.framelessInk = framelessInk
        self.linesPerPage = max(0, linesPerPage)
        self.textOpacity = min(1.0, max(0.2, textOpacity))
    }

    public init(settings: ReaderSettings) {
        self.theme = settings.theme
        self.fontFamily = settings.fontFamily
        self.fontSize = CGFloat(settings.fontSize)
        self.lineHeight = CGFloat(settings.lineHeight)
        self.framelessInk = settings.framelessInk
        self.linesPerPage = settings.linesPerPage
        self.textOpacity = CGFloat(settings.textOpacity)
    }
}

public struct RenderPalette {
    public let theme: ThemeName
    public let body: NSColor
    public let heading: NSColor
    public let secondary: NSColor
    public let ornament: NSColor
    public let outline: NSColor
    public let shadowColor: NSColor
    public let shadowBlurMultiplier: CGFloat
    public let strokeWidthPercent: CGFloat
    public let usesOutline: Bool

    /// Apply one uniform layer opacity to the glyph ink (and, for the ivory
    /// theme, its contact shadow). Keeping the shadow proportional avoids a
    /// dark ghost outline when the letter fill itself is made translucent.
    public func applyingTextOpacity(_ opacity: CGFloat) -> RenderPalette {
        let amount = min(1, max(0, opacity))
        guard amount < 0.9999 else { return self }
        return RenderPalette(
            theme: theme,
            body: body.withAlphaComponent(body.alphaComponent * amount),
            heading: heading.withAlphaComponent(heading.alphaComponent * amount),
            secondary: secondary.withAlphaComponent(secondary.alphaComponent * amount),
            ornament: ornament.withAlphaComponent(ornament.alphaComponent * amount),
            outline: outline.withAlphaComponent(outline.alphaComponent * amount),
            shadowColor: shadowColor.withAlphaComponent(shadowColor.alphaComponent * amount),
            shadowBlurMultiplier: shadowBlurMultiplier,
            strokeWidthPercent: strokeWidthPercent,
            usesOutline: usesOutline
        )
    }

    public static func palette(for theme: ThemeName, framelessInk: FramelessInk = .ivory) -> RenderPalette {
        switch theme {
        case .frameless:
            switch framelessInk {
            case .ink:
                // Solid dark ink for light wallpapers. No shadow, stroke or
                // glow: exactly the normal shape of the chosen typeface.
                return RenderPalette(
                    theme: theme,
                    body: NSColor(hex: 0x172018),
                    heading: NSColor(hex: 0x4D2C16),
                    secondary: NSColor(hex: 0x334239),
                    ornament: NSColor(hex: 0x7B5B3F),
                    outline: .clear,
                    shadowColor: .clear,
                    shadowBlurMultiplier: 0,
                    strokeWidthPercent: 0,
                    usesOutline: false
                )
            case .ivory:
                return RenderPalette(
                    theme: theme,
                    body: NSColor(hex: 0xFFFFF9),
                    heading: NSColor(hex: 0xFFE8BC),
                    secondary: NSColor(hex: 0xF8EEDC),
                    ornament: NSColor(hex: 0xF3C898),
                    outline: .clear,
                    // Only a faint, tight contact shadow (about 1.4 pt at the
                    // default size), never a wide glow around the letters.
                    shadowColor: NSColor(hex: 0x000000, alpha: 0.74),
                    shadowBlurMultiplier: 0.062,
                    strokeWidthPercent: 0,
                    usesOutline: true
                )
            }
        case .paper:
            return RenderPalette(
                theme: theme,
                body: NSColor(hex: 0x302B25),
                heading: NSColor(hex: 0x7C4D31),
                secondary: NSColor(hex: 0x766B5D),
                ornament: NSColor(hex: 0xAB8D6F),
                outline: .clear,
                shadowColor: .clear,
                shadowBlurMultiplier: 0,
                strokeWidthPercent: 0,
                usesOutline: false
            )
        case .night:
            return RenderPalette(
                theme: theme,
                body: NSColor(hex: 0xCBC5BA),
                heading: NSColor(hex: 0xD8BE93),
                secondary: NSColor(hex: 0x999288),
                ornament: NSColor(hex: 0x918474),
                outline: .clear,
                shadowColor: .clear,
                shadowBlurMultiplier: 0,
                strokeWidthPercent: 0,
                usesOutline: false
            )
        }
    }
}

public enum FontResolver {
    public static func font(family: FontFamily, size: CGFloat, bold: Bool = false) -> NSFont {
        let base = NSFont(name: family.postScriptName, size: size)
            ?? NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        guard bold else { return base }
        let converted = NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask)
        // Some Chinese families return a font with a mismatched size or face on
        // certain OS versions; only accept a sane bold conversion.
        if abs(converted.pointSize - size) < 0.01, converted.fontName != base.fontName || base.fontDescriptor.symbolicTraits.contains(.bold) {
            return converted
        }
        if let boldURL = NSFontManager.shared.font(withFamily: base.familyName ?? family.postScriptName, traits: .boldFontMask, weight: 9, size: size) {
            return boldURL
        }
        return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(.bold), size: size) ?? base
    }
}

// MARK: - Text renderer

public final class TextRenderer {
    public let typography: Typography
    public let palette: RenderPalette

    public init(typography: Typography) {
        self.typography = typography
        self.palette = RenderPalette.palette(for: typography.theme, framelessInk: typography.framelessInk)
            .applyingTextOpacity(typography.textOpacity)
    }

    public func attributedString(for section: BookSection) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let f = typography.fontSize
        let line = typography.lineHeight

        if section.showsTitle, !section.title.isEmpty {
            let headingParagraph = NSMutableParagraphStyle()
            headingParagraph.alignment = .center
            headingParagraph.lineBreakMode = .byWordWrapping
            headingParagraph.minimumLineHeight = f * 1.42
            headingParagraph.maximumLineHeight = f * 1.42
            headingParagraph.paragraphSpacing = f * 0.15
            headingParagraph.paragraphSpacingBefore = 0
            headingParagraph.firstLineHeadIndent = 0
            headingParagraph.headIndent = 0
            headingParagraph.tailIndent = 0
            headingParagraph.lineSpacing = 0
            let headingFont = FontResolver.font(family: typography.fontFamily, size: f * 0.78, bold: true)
            let headingText = section.title
            result.append(NSAttributedString(
                string: headingText + "\n",
                attributes: attributes(
                    font: headingFont,
                    color: palette.heading,
                    paragraph: headingParagraph,
                    kern: f * 0.13,
                    shadowScale: 0.8
                )
            ))

            let ornamentParagraph = NSMutableParagraphStyle()
            ornamentParagraph.alignment = .center
            ornamentParagraph.lineBreakMode = .byWordWrapping
            ornamentParagraph.minimumLineHeight = f * 1.18
            ornamentParagraph.maximumLineHeight = f * 1.18
            ornamentParagraph.paragraphSpacing = f * 0.84
            ornamentParagraph.firstLineHeadIndent = 0
            ornamentParagraph.headIndent = 0
            ornamentParagraph.tailIndent = 0
            let ornamentFont = FontResolver.font(family: typography.fontFamily, size: f * 0.72, bold: false)
            result.append(NSAttributedString(
                string: "·  ·  ·\n",
                attributes: attributes(
                    font: ornamentFont,
                    color: palette.ornament,
                    paragraph: ornamentParagraph,
                    kern: f * 0.10,
                    shadowScale: 0.65
                )
            ))
        }

        for (idx, block) in section.blocks.enumerated() {
            let text: String
            let font: NSFont
            let color: NSColor
            let paragraph: NSMutableParagraphStyle
            let kern: CGFloat
            let shadowScale: CGFloat

            switch block.kind {
            case .body:
                text = block.text
                font = FontResolver.font(family: typography.fontFamily, size: f, bold: false)
                color = palette.body
                paragraph = baseBodyParagraph(size: f, lineHeight: line)
                kern = 0
                shadowScale = 1.0
            case .quote:
                let qf = f * 0.93
                text = block.text
                font = FontResolver.font(family: typography.fontFamily, size: qf, bold: false)
                color = palette.secondary
                paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .left
                paragraph.lineBreakMode = .byWordWrapping
                let lh = qf * line * 0.96
                paragraph.minimumLineHeight = lh
                paragraph.maximumLineHeight = lh
                paragraph.firstLineHeadIndent = qf
                paragraph.headIndent = qf
                paragraph.tailIndent = -qf
                paragraph.paragraphSpacing = qf * 0.34
                paragraph.paragraphSpacingBefore = qf * 0.1
                paragraph.lineSpacing = 0
                kern = 0
                shadowScale = 0.88
            case .h3, .h1, .h2:
                let hf = f * 1.12
                text = block.text
                font = FontResolver.font(family: typography.fontFamily, size: hf, bold: true)
                color = palette.heading
                paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .left
                paragraph.lineBreakMode = .byWordWrapping
                let lh = hf * 1.45
                paragraph.minimumLineHeight = lh
                paragraph.maximumLineHeight = lh
                paragraph.firstLineHeadIndent = 0
                paragraph.headIndent = 0
                paragraph.tailIndent = 0
                paragraph.paragraphSpacing = f * 0.28
                paragraph.paragraphSpacingBefore = f * 0.5
                paragraph.lineSpacing = 0
                kern = 0
                shadowScale = 0.85
            case .separator:
                let sf = f * 0.8
                text = "·  ·  ·"
                font = FontResolver.font(family: typography.fontFamily, size: sf, bold: false)
                color = palette.ornament
                paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                paragraph.lineBreakMode = .byWordWrapping
                paragraph.minimumLineHeight = sf * 1.45
                paragraph.maximumLineHeight = sf * 1.45
                paragraph.paragraphSpacing = f * 0.48
                paragraph.paragraphSpacingBefore = f * 0.22
                paragraph.firstLineHeadIndent = 0
                paragraph.headIndent = 0
                paragraph.tailIndent = 0
                kern = sf * 0.1
                shadowScale = 0.72
            }
            guard !text.isEmpty else { continue }
            let attrs = attributes(
                font: font,
                color: color,
                paragraph: paragraph,
                kern: kern,
                shadowScale: shadowScale
            )
            result.append(NSAttributedString(string: text, attributes: attrs))
            // Every block except the final one is followed by a paragraph break.
            // Check against remaining non-empty blocks so skipped empty blocks do
            // not leave a trailing newline.
            if idx < section.blocks.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: attrs))
            }
        }
        return result
    }

    private func baseBodyParagraph(size f: CGFloat, lineHeight line: CGFloat) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.alignment = .justified
        p.lineBreakMode = .byWordWrapping
        let lh = f * line
        p.minimumLineHeight = lh
        p.maximumLineHeight = lh
        p.paragraphSpacing = f * 0.22
        p.paragraphSpacingBefore = 0
        p.firstLineHeadIndent = f * 2
        p.headIndent = 0
        p.tailIndent = 0
        p.lineSpacing = 0
        p.hyphenationFactor = 0
        return p
    }

    private func attributes(
        font: NSFont,
        color: NSColor,
        paragraph: NSParagraphStyle,
        kern: CGFloat,
        shadowScale: CGFloat
    ) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        if kern != 0 { attrs[.kern] = kern }
        if palette.usesOutline {
            if palette.strokeWidthPercent != 0 {
                attrs[.strokeColor] = palette.outline
                attrs[.strokeWidth] = palette.strokeWidthPercent
            }
            let shadow = NSShadow()
            shadow.shadowColor = palette.shadowColor
            shadow.shadowBlurRadius = max(0.8, typography.fontSize * palette.shadowBlurMultiplier * shadowScale)
            shadow.shadowOffset = CGSize(width: 0, height: -max(0.45, typography.fontSize * 0.034 * shadowScale))
            attrs[.shadow] = shadow
        }
        return attrs
    }
}
