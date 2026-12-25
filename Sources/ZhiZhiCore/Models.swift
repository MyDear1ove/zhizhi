import Foundation

// MARK: - Public book model

public enum BlockKind: String, Codable, Sendable {
    case h1
    case h2
    case h3
    case body
    case quote
    case separator
}

public struct BookBlock: Codable, Hashable, Sendable {
    public var kind: BlockKind
    public var text: String

    public init(kind: BlockKind, text: String) {
        self.kind = kind
        self.text = text
    }
}

public struct BookSection: Codable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var blocks: [BookBlock]
    /// Whether the section title should be drawn at the start of the section.
    public var showsTitle: Bool
    /// Whether this section is listed in the table of contents.
    public var inTOC: Bool

    public init(
        id: String,
        title: String,
        blocks: [BookBlock],
        showsTitle: Bool = true,
        inTOC: Bool = true
    ) {
        self.id = id
        self.title = title
        self.blocks = blocks
        self.showsTitle = showsTitle
        self.inTOC = inTOC
    }

    /// A font-independent approximation used for reading progress.
    public var weight: Int {
        var total = 0
        if showsTitle, !title.isEmpty {
            total += title.count + 2
        }
        for block in blocks {
            total += max(1, block.text.count) + 1
        }
        return max(total, 1)
    }
}

public struct EBook: Codable, Sendable {
    public var title: String
    public var author: String
    public var format: String
    public var sections: [BookSection]

    public init(title: String, author: String, format: String, sections: [BookSection]) {
        self.title = title
        self.author = author
        self.format = format
        self.sections = sections
    }

    public var totalWeight: Int {
        sections.reduce(0) { $0 + $1.weight }
    }

    /// All readable characters, used by tests and quick previews.
    public var plainText: String {
        sections.map { section in
            var parts: [String] = []
            if section.showsTitle { parts.append(section.title) }
            parts.append(contentsOf: section.blocks.map(\.text))
            return parts.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    public func weightBefore(section index: Int) -> Int {
        guard index > 0 else { return 0 }
        return sections.prefix(min(index, sections.count)).reduce(0) { $0 + $1.weight }
    }
}

// MARK: - Reader settings

public enum ThemeName: String, Codable, CaseIterable, Sendable {
    case frameless
    case paper
    case night

    public var displayName: String {
        switch self {
        case .frameless: return "无框"
        case .paper: return "纸页"
        case .night: return "夜读"
        }
    }
}

public enum FontFamily: String, Codable, CaseIterable, Sendable {
    case songti
    case heiti
    case kaiti
    case yuanti
    case libian
    case xingkai

    public var displayName: String {
        switch self {
        case .songti: return "宋体"
        case .heiti: return "黑体"
        case .kaiti: return "楷体"
        case .yuanti: return "圆体"
        case .libian: return "隶书"
        case .xingkai: return "行楷"
        }
    }

    public var postScriptName: String {
        switch self {
        case .songti: return "Songti SC"
        case .heiti: return "PingFang SC"
        case .kaiti: return "Kaiti SC"
        case .yuanti: return "Yuanti SC"
        case .libian: return "Baoli SC"
        case .xingkai: return "Xingkai SC"
        }
    }
}

/// Ink used only by the transparent (frameless) theme. Ivory is legible over
/// photos and darker desktops; dark ink gives ordinary solid text on light
/// wallpapers without a glow or outline around the glyphs.
public enum FramelessInk: String, Codable, CaseIterable, Sendable {
    case ivory
    case ink

    public var displayName: String {
        switch self {
        case .ivory: return "象牙白"
        case .ink: return "墨黑"
        }
    }
}

public struct ReaderSettings: Codable, Equatable, Sendable {
    public var theme: ThemeName
    public var fontFamily: FontFamily
    public var fontSize: Double
    public var lineHeight: Double
    public var contentWidth: Double
    public var alwaysOnTop: Bool
    public var allowSelection: Bool
    public var framelessInk: FramelessInk
    /// 0 means automatic (fill the available page height). A positive value is
    /// an upper bound on the number of lines on one page.
    public var linesPerPage: Int
    /// 1.0 is the normal solid ink; lower values make the glyph fill and its
    /// contact shadow uniformly more transparent (0.5–1.0 in the UI).
    public var textOpacity: Double

    public init(
        theme: ThemeName = .frameless,
        fontFamily: FontFamily = .songti,
        fontSize: Double = 23,
        lineHeight: Double = 1.8,
        contentWidth: Double = 680,
        alwaysOnTop: Bool = false,
        allowSelection: Bool = false,
        framelessInk: FramelessInk = .ivory,
        linesPerPage: Int = 0,
        textOpacity: Double = 1.0
    ) {
        self.theme = theme
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.contentWidth = contentWidth
        self.alwaysOnTop = alwaysOnTop
        self.allowSelection = allowSelection
        self.framelessInk = framelessInk
        self.linesPerPage = min(Self.maximumLineSetting, max(0, linesPerPage))
        self.textOpacity = min(1.0, max(0.2, textOpacity))
    }

    public static let fontSizes: [Double] = (16...36).map(Double.init)
    public static let lineHeights: [Double] = (12...26).map { Double($0) / 10.0 }
    public static let contentWidths: [Double] = [320, 440, 560, 680, 800]
    public static let textOpacities: [Double] = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5]
    /// The picker offers every whole number from 1 up to what the current
    /// screen, type size and line spacing can physically fit. This is only a
    /// sanity ceiling for decoded state from unusually large displays.
    public static let maximumLineSetting = 99

    // Decode field by field so state saved by an older 吱吱 keeps working when
    // new typography options are added in a later version.
    private enum CodingKeys: String, CodingKey {
        case theme, fontFamily, fontSize, lineHeight, contentWidth
        case alwaysOnTop, allowSelection, framelessInk, linesPerPage, textOpacity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(ThemeName.self, forKey: .theme) ?? .frameless
        fontFamily = try c.decodeIfPresent(FontFamily.self, forKey: .fontFamily) ?? .songti
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 23
        lineHeight = try c.decodeIfPresent(Double.self, forKey: .lineHeight) ?? 1.8
        contentWidth = try c.decodeIfPresent(Double.self, forKey: .contentWidth) ?? 680
        alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? false
        allowSelection = try c.decodeIfPresent(Bool.self, forKey: .allowSelection) ?? false
        framelessInk = try c.decodeIfPresent(FramelessInk.self, forKey: .framelessInk) ?? .ivory
        let lines = try c.decodeIfPresent(Int.self, forKey: .linesPerPage) ?? 0
        linesPerPage = min(Self.maximumLineSetting, max(0, lines))
        let opacity = try c.decodeIfPresent(Double.self, forKey: .textOpacity) ?? 1.0
        textOpacity = min(1.0, max(0.2, opacity))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(theme, forKey: .theme)
        try c.encode(fontFamily, forKey: .fontFamily)
        try c.encode(fontSize, forKey: .fontSize)
        try c.encode(lineHeight, forKey: .lineHeight)
        try c.encode(contentWidth, forKey: .contentWidth)
        try c.encode(alwaysOnTop, forKey: .alwaysOnTop)
        try c.encode(allowSelection, forKey: .allowSelection)
        try c.encode(framelessInk, forKey: .framelessInk)
        try c.encode(linesPerPage, forKey: .linesPerPage)
        try c.encode(textOpacity, forKey: .textOpacity)
    }

    public func steppedFontSize(by delta: Int) -> Double {
        let values = Self.fontSizes
        if let idx = values.firstIndex(where: { $0 >= fontSize - 0.001 }) {
            let next = min(max(idx + delta, 0), values.count - 1)
            return values[next]
        }
        return min(max(fontSize + Double(delta), values.first ?? 16), values.last ?? 36)
    }

    public func steppedLineHeight(by delta: Int) -> Double {
        let values = Self.lineHeights
        if let idx = values.firstIndex(where: { $0 >= lineHeight - 0.001 }) {
            let next = min(max(idx + delta, 0), values.count - 1)
            return values[next]
        }
        return min(max(lineHeight + Double(delta), values.first ?? 1.2), values.last ?? 2.6)
    }
}

// MARK: - Errors

public enum BookError: Error, LocalizedError, Sendable {
    case unsupported(String)
    case encrypted(String)
    case unreadable(String)
    case empty(String)
    case corrupted(String)

    public var errorDescription: String? {
        switch self {
        case .unsupported(let name):
            return "暂时读不了 \(name) 文件。可以换成 EPUB、TXT、PDF、MOBI、AZW3、FB2、HTML、Markdown、RTF 或 DOCX 再试。"
        case .encrypted(let detail):
            return detail.isEmpty ? "这本书带有 DRM 加密，吱吱无法直接打开它。" : detail
        case .unreadable(let detail):
            return detail
        case .empty(let detail):
            return detail
        case .corrupted(let detail):
            return detail
        }
    }
}

public struct LoadedBook: Sendable {
    public let book: EBook
    public init(book: EBook) { self.book = book }
}

// MARK: - Small shared helpers

enum TextUtil {
    static let softBreak = "\u{2028}"

    static func cleanInline(_ text: String) -> String {
        var value = text
        value = value.replacingOccurrences(of: "\u{FEFF}", with: "")
        value = value.replacingOccurrences(of: "\u{00A0}", with: " ")
        value = value.replacingOccurrences(of: "\r\n", with: "\n")
        value = value.replacingOccurrences(of: "\r", with: "\n")
        value = value.replacingOccurrences(of: "\t", with: " ")
        value = value.replacingOccurrences(of: "\u{2028}", with: softBreak)
        // Strip control characters except line feeds, soft breaks and tabs.
        value = String(value.unicodeScalars.filter { scalar in
            if scalar.value == 0x0A || scalar.value == 0x09 || scalar.value == 0x2028 { return true }
            return !CharacterSet.controlCharacters.contains(scalar)
        }.map(Character.init))
        // Keep explicit \n only where parsers intentionally inserted soft breaks.
        value = value.replacingOccurrences(of: "\n", with: softBreak)
        let lines = value.components(separatedBy: softBreak).map { normalizeWhitespace($0) }
        return lines.joined(separator: softBreak).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalizeWhitespace(_ text: String) -> String {
        let tokens = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return "" }
        let joined = tokens.joined(separator: " ")
        return removeCJKSpacing(joined)
    }

    /// Collapses whitespace but deliberately keeps spaces between CJK tokens.
    /// Chapter titles such as "第一章 旧书店" and names use that space.
    static func collapseWhitespace(_ text: String) -> String {
        let tokens = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return tokens.joined(separator: " ")
    }

    static func removeCJKSpacing(_ text: String) -> String {
        let chars = Array(text)
        var result: [Character] = []
        result.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " ", let prev = result.last, i + 1 < chars.count {
                let next = chars[i + 1]
                if noSpace(prev: prev, next: next) {
                    i += 1
                    continue
                }
            }
            result.append(c)
            i += 1
        }
        return String(result)
    }

    private static func noSpace(prev: Character, next: Character) -> Bool {
        func isCJK(_ c: Character) -> Bool {
            guard let scalar = c.unicodeScalars.first else { return false }
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F:
                return true
            default:
                return false
            }
        }
        let cjkPunctuation = Set("，。！？；：、（）《》【】「」『』〔〕〈〉“”‘’…—～·")
        if cjkPunctuation.contains(prev) && (isCJK(next) || cjkPunctuation.contains(next)) { return true }
        if cjkPunctuation.contains(next) && (isCJK(prev) || cjkPunctuation.contains(prev)) { return true }
        return isCJK(prev) && isCJK(next)
    }

    static func cleanTitle(_ text: String) -> String {
        var value = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: softBreak, with: " ")
        value = String(value.unicodeScalars.filter { scalar in
            if scalar.value == 0x20 { return true }
            return !CharacterSet.controlCharacters.contains(scalar)
        }.map(Character.init))
        return collapseWhitespace(value)
            .trimmingCharacters(in: CharacterSet(charactersIn: "《》〈〉\"“”'‘’ \n\t"))
    }

    static func normalizeAuthor(_ text: String) -> String {
        let cleaned = cleanTitle(text)
        return cleaned.isEmpty ? "佚名" : cleaned
    }

    static func cleanFileNameTitle(_ fileName: String) -> String {
        var base = (fileName as NSString).deletingPathExtension
        base = base.replacingOccurrences(of: "_", with: " ")
        let junkPatterns = [
            #"[（(\[【][^）)\]】]{0,20}(?:完结|精校|全集|全本|校对|精校版|典藏|下载|无删减|TXT|txt|EPUB|epub)[^）)\]】]{0,12}[）)\]】]"#,
            #"\s*[（(\[【](?:TXT|txt|EPUB|epub|精校版|完结版)[）)\]】]\s*"#,
            #"\s*(?:[（(]?\d+(?:\.\d+)?\s*(?:MB|mb|KB|kb)[）)]?)\s*"#,
        ]
        for pattern in junkPatterns {
            base = base.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        base = base.replacingOccurrences(of: #"\s*[（(]?\s*作者\s*[：:]\s*[^（(\[【\s]+.*$"#, with: "", options: .regularExpression)
        base = base.replacingOccurrences(of: #"^《([^》]+)》.*$"#, with: "$1", options: .regularExpression)
        let cleaned = normalizeWhitespace(base)
        return cleaned.isEmpty ? "未命名书稿" : cleaned
    }

    static func makeParagraphs(from text: String) -> [BookBlock] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        var blocks: [BookBlock] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let clean = cleanInline(line)
            if clean.isEmpty { continue }
            if isOrnament(clean) {
                blocks.append(BookBlock(kind: .separator, text: "·  ·  ·"))
            } else {
                blocks.append(BookBlock(kind: .body, text: clean))
            }
        }
        return blocks
    }

    static func isOrnament(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, compact.count <= 12 else { return false }
        let allowed = Set("*-—–=·＊◇◆❖✦✧")
        return compact.allSatisfy { allowed.contains($0) }
    }

    static func chineseOrdinal(_ number: Int) -> String {
        let digits = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        if number <= 0 { return "零" }
        if number < 10 { return digits[number] }
        if number < 20 { return number == 10 ? "十" : "十" + digits[number - 10] }
        if number < 100 {
            let tens = number / 10
            let ones = number % 10
            return digits[tens] + "十" + (ones == 0 ? "" : digits[ones])
        }
        return String(number)
    }
}
