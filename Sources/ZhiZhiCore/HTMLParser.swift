import Foundation

public struct HTMLParseOutput: Sendable {
    public var title: String?
    public var blocks: [BookBlock]
}

/// A tolerant, small HTML-to-blocks reader. It deliberately discards styling,
/// scripts, images and links, keeping only the words and their rough structure.
public final class HTMLBlockParser {
    private struct Frame {
        let tag: String
        let kind: BlockKind
    }

    private let tagMap: [String: BlockKind]
    private let skipTags: Set<String>

    private static let implicitBlockTags: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "caption", "center",
        "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset",
        "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5",
        "h6", "header", "hgroup", "hr", "li", "main", "menu", "nav", "ol", "p",
        "pre", "section", "summary", "table", "tbody", "td", "tfoot", "th",
        "thead", "tr", "ul", "v", "stanza", "poem", "epigraph", "cite",
        "annotation", "text-author",
    ]

    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
        "meta", "param", "source", "track", "wbr", "image", "empty-line",
        "pagebreak",
    ]

    private static let defaultSkipTags: Set<String> = [
        "script", "style", "svg", "math", "noscript", "template", "iframe",
        "object", "canvas", "audio", "video", "map",
    ]

    private static let autoCloseTags: Set<String> = [
        "p", "li", "dt", "dd", "tr", "td", "th", "option",
    ]

    /// - Parameters:
    ///   - tagMap: Optional tag-to-block overrides (used by FB2).
    ///   - skipTags: Additional elements whose contents should be ignored.
    public init(tagMap: [String: BlockKind] = [:], skipTags: Set<String> = []) {
        self.tagMap = tagMap
        self.skipTags = skipTags
    }

    public static func parse(_ html: String, useBodyOnly: Bool = false) -> HTMLParseOutput {
        let parser = HTMLBlockParser()
        let source: String
        if useBodyOnly, let body = firstBody(in: html) {
            source = body
        } else {
            source = html
        }
        return parser.parseInternal(source)
    }

    /// Parses with this instance's custom tag map / skipped tags.
    public func parseDocument(_ html: String) -> HTMLParseOutput {
        parseInternal(html)
    }

    private func parseInternal(_ html: String) -> HTMLParseOutput {
        let chars = Array(html)
        let n = chars.count
        var i = 0

        var blocks: [BookBlock] = []
        var frames: [Frame] = [Frame(tag: "root", kind: .body)]
        var buffer = ""
        var skipTag: String?
        var title: String?
        var inTitle = false
        var titleBuffer = ""

        func isBlockTag(_ tag: String) -> Bool {
            tag == "hr" || Self.implicitBlockTags.contains(tag) || tagMap[tag] != nil
        }

        func effectiveKind(for tag: String, parent: BlockKind) -> BlockKind {
            if let mapped = tagMap[tag] { return mapped }
            switch tag {
            case "h1": return .h1
            case "h2": return .h2
            case "h3", "h4", "h5", "h6": return .h3
            case "blockquote", "cite", "epigraph": return .quote
            case "p", "li", "dd", "dt", "pre", "figcaption", "caption", "tr", "td", "th",
                 "v", "text-author":
                if parent == .quote || parent == .h1 || parent == .h2 || parent == .h3 {
                    return parent
                }
                return .body
            default:
                return parent
            }
        }

        func normalized(_ raw: String, kind: BlockKind) -> String {
            let decoded = HTMLEntities.decode(raw)
            let pieces = decoded.components(separatedBy: "\u{2028}")
            var lines: [String] = []
            let isHeading = kind == .h1 || kind == .h2 || kind == .h3
            for piece in pieces {
                let line = isHeading ? TextUtil.collapseWhitespace(piece) : TextUtil.normalizeWhitespace(piece)
                lines.append(line)
            }
            while let first = lines.first, first.isEmpty { lines.removeFirst() }
            while let last = lines.last, last.isEmpty { lines.removeLast() }
            guard !lines.isEmpty else { return "" }

            if isHeading {
                return TextUtil.collapseWhitespace(lines.joined(separator: " "))
            }
            // Collapse runs of blank soft-break lines, keeping deliberate stanza spacing.
            var compact: [String] = []
            var blankRun = 0
            for line in lines {
                if line.isEmpty {
                    blankRun += 1
                    if blankRun <= 1 { compact.append("") }
                } else {
                    blankRun = 0
                    compact.append(line)
                }
            }
            return compact.joined(separator: TextUtil.softBreak)
        }

        func flush(kind: BlockKind? = nil) {
            let raw = buffer
            buffer.removeAll(keepingCapacity: true)
            guard !raw.isEmpty else { return }
            let useKind = kind ?? frames.last?.kind ?? .body
            let text = normalized(raw, kind: useKind)
            guard !text.isEmpty else { return }
            if useKind == .separator {
                blocks.append(BookBlock(kind: .separator, text: "·  ·  ·"))
            } else {
                blocks.append(BookBlock(kind: useKind, text: text))
            }
        }

        while i < n {
            let c = chars[i]
            if c != "<" {
                if inTitle {
                    titleBuffer.append(c)
                } else if skipTag == nil {
                    buffer.append(c)
                }
                i += 1
                continue
            }

            // Comments and declarations.
            if starts(with: "<!--", at: i, in: chars) {
                i = skipUntil("-->", from: i + 4, in: chars)
                continue
            }
            if starts(with: "<![CDATA[", at: i, in: chars) {
                if let end = find("]]>", from: i + 9, in: chars) {
                    if skipTag == nil && !inTitle {
                        buffer.append(contentsOf: chars[(i + 9)..<end])
                    }
                    i = end + 3
                } else {
                    i = n
                }
                continue
            }
            if starts(with: "<!", at: i, in: chars) || starts(with: "<?", at: i, in: chars) {
                i = skipUntil(">", from: i + 2, in: chars)
                continue
            }
            if i + 1 >= n {
                if inTitle { titleBuffer.append(c) }
                else if skipTag == nil { buffer.append(c) }
                i += 1
                continue
            }
            let nextChar = chars[i + 1]
            if !(nextChar.isLetter || nextChar == "/" || nextChar == "!") {
                if inTitle { titleBuffer.append(c) }
                else if skipTag == nil { buffer.append(c) }
                i += 1
                continue
            }

            guard let tag = readTag(chars, i) else {
                if inTitle { titleBuffer.append(c) }
                else if skipTag == nil { buffer.append(c) }
                i += 1
                continue
            }
            i = tag.end
            let rawName = tag.name.lowercased()
            let name = rawName.split(separator: ":").last.map(String.init) ?? rawName

            // Reading <title> while skipping the document head.
            if inTitle {
                if tag.isClosing && name == "title" {
                    inTitle = false
                    if title == nil || title?.isEmpty == true {
                        let cleaned = TextUtil.cleanTitle(HTMLEntities.decode(titleBuffer))
                        if !cleaned.isEmpty { title = cleaned }
                    }
                    titleBuffer.removeAll()
                }
                continue
            }
            if let skipping = skipTag {
                if name == "title", skipping == "head", !tag.isClosing {
                    inTitle = true
                    titleBuffer.removeAll()
                    continue
                }
                if tag.isClosing && name == skipping {
                    skipTag = nil
                }
                continue
            }

            // A <title> element is metadata, not reading text.
            if name == "title" && !tag.isClosing && tagMap["title"] == nil {
                inTitle = true
                titleBuffer.removeAll()
                continue
            }

            if !tag.isClosing, skipTags.contains(name) || Self.defaultSkipTags.contains(name) || name == "head" {
                skipTag = name
                continue
            }

            if tag.isClosing {
                if name == "br" { continue }
                if isBlockTag(name), frames.count > 1, let idx = frames.lastIndex(where: { $0.tag == name }) {
                    flush(kind: frames.last?.kind)
                    frames.removeSubrange(idx...)
                }
                continue
            }

            if name == "br" {
                buffer.append("\u{2028}")
                continue
            }
            if name == "hr" {
                flush(kind: frames.last?.kind)
                blocks.append(BookBlock(kind: .separator, text: "·  ·  ·"))
                continue
            }
            if tag.isSelfClosing && !isBlockTag(name) {
                // Unknown empty inline element such as <a id="..."/>, ignore.
                continue
            }

            guard isBlockTag(name) else { continue }

            // Browsers close an open paragraph when another paragraph starts.
            if Self.autoCloseTags.contains(name), let top = frames.last, top.tag == name {
                flush(kind: top.kind)
                frames.removeLast()
            }

            // Whitespace-only inline buffer before a closing block should not leak.
            let parentKind = frames.last?.kind ?? .body
            let newKind = effectiveKind(for: name, parent: parentKind)
            flush(kind: parentKind)
            if !tag.isSelfClosing {
                frames.append(Frame(tag: name, kind: newKind))
            }
        }
        flush(kind: frames.last?.kind)

        // A handful of malformed pages put the text after </body>; content kept
        // above already covers everything until the final close tag.
        return HTMLParseOutput(title: title, blocks: blocks)
    }

    // MARK: - Low-level scanning

    private struct Tag {
        let name: String
        let isClosing: Bool
        let isSelfClosing: Bool
        let end: Int
    }

    private func readTag(_ chars: [Character], _ start: Int) -> Tag? {
        let n = chars.count
        guard start < n, chars[start] == "<" else { return nil }
        var i = start + 1
        var closing = false
        if i < n, chars[i] == "/" {
            closing = true
            i += 1
        }
        while i < n, chars[i].isWhitespace { i += 1 }
        let nameStart = i
        while i < n {
            let c = chars[i]
            if c.isWhitespace || c == ">" || c == "/" { break }
            i += 1
        }
        guard i > nameStart else { return nil }
        let name = String(chars[nameStart..<i])
        var quote: Character?
        var lastNonSpace: Character = " "
        while i < n {
            let c = chars[i]
            if let q = quote {
                if c == q { quote = nil }
                lastNonSpace = c
                i += 1
                continue
            }
            if c == "\"" || c == "'" {
                quote = c
                lastNonSpace = c
                i += 1
                continue
            }
            if c == ">" {
                let selfClosing = lastNonSpace == "/"
                return Tag(name: name, isClosing: closing, isSelfClosing: selfClosing, end: i + 1)
            }
            if !c.isWhitespace { lastNonSpace = c }
            i += 1
        }
        // Unclosed tag: treat the rest as text, not as a tag.
        return nil
    }

    private func starts(with needle: String, at index: Int, in chars: [Character]) -> Bool {
        let needleChars = Array(needle)
        guard index + needleChars.count <= chars.count else { return false }
        for k in 0..<needleChars.count where chars[index + k] != needleChars[k] {
            return false
        }
        return true
    }

    private func find(_ needle: String, from index: Int, in chars: [Character]) -> Int? {
        let needleChars = Array(needle)
        guard needleChars.count > 0, index + needleChars.count <= chars.count else { return nil }
        var j = index
        let limit = chars.count - needleChars.count
        while j <= limit {
            var match = true
            for k in 0..<needleChars.count where chars[j + k] != needleChars[k] {
                match = false
                break
            }
            if match { return j }
            j += 1
        }
        return nil
    }

    private func skipUntil(_ needle: String, from index: Int, in chars: [Character]) -> Int {
        if let found = find(needle, from: index, in: chars) {
            return found + needle.count
        }
        return chars.count
    }

    public static func firstBody(in html: String) -> String? {
        guard let openRange = html.range(of: #"<body\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let remainder = html[openRange.upperBound...]
        if let closeRange = remainder.range(of: #"</body\s*>"#, options: [.regularExpression, .caseInsensitive]) {
            return String(remainder[..<closeRange.lowerBound])
        }
        return String(remainder)
    }
}

// MARK: - Entity decoding

public enum HTMLEntities {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
        "nbsp": " ", "ensp": " ", "emsp": " ", "thinsp": " ", "zwnj": "", "zwj": "",
        "shy": "", "lrm": "", "rlm": "",
        "ndash": "–", "mdash": "—", "hellip": "…", "middot": "·", "bull": "•",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»",
        "lsaquo": "‹", "rsaquo": "›", "prime": "′", "Prime": "″",
        "copy": "©", "reg": "®", "trade": "™", "deg": "°", "plusmn": "±",
        "times": "×", "divide": "÷", "frac12": "½", "frac14": "¼", "frac34": "¾",
        "sect": "§", "para": "¶", "dagger": "†", "Dagger": "‡", "permil": "‰",
        "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "curren": "¤",
        "larr": "←", "uarr": "↑", "rarr": "→", "darr": "↓", "harr": "↔",
        "micro": "µ", "macr": "¯", "acute": "´", "cedil": "¸", "uml": "¨",
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε",
        "theta": "θ", "lambda": "λ", "mu": "μ", "pi": "π", "sigma": "σ",
        "tau": "τ", "phi": "φ", "omega": "ω", "Omega": "Ω",
        "iexcl": "¡", "iquest": "¿", "ordf": "ª", "ordm": "º", "not": "¬",
        "brvbar": "¦", "sup1": "¹", "sup2": "²", "sup3": "³",
        "Agrave": "À", "Aacute": "Á", "Acirc": "Â", "Atilde": "Ã", "Auml": "Ä", "Aring": "Å",
        "AElig": "Æ", "Ccedil": "Ç", "Egrave": "È", "Eacute": "É", "Ecirc": "Ê", "Euml": "Ë",
        "Igrave": "Ì", "Iacute": "Í", "Icirc": "Î", "Iuml": "Ï", "Ntilde": "Ñ",
        "Ograve": "Ò", "Oacute": "Ó", "Ocirc": "Ô", "Otilde": "Õ", "Ouml": "Ö", "Oslash": "Ø",
        "Ugrave": "Ù", "Uacute": "Ú", "Ucirc": "Û", "Uuml": "Ü", "Yacute": "Ý", "szlig": "ß",
        "agrave": "à", "aacute": "á", "acirc": "â", "atilde": "ã", "auml": "ä", "aring": "å",
        "aelig": "æ", "ccedil": "ç", "egrave": "è", "eacute": "é", "ecirc": "ê", "euml": "ë",
        "igrave": "ì", "iacute": "í", "icirc": "î", "iuml": "ï", "ntilde": "ñ",
        "ograve": "ò", "oacute": "ó", "ocirc": "ô", "otilde": "õ", "ouml": "ö", "oslash": "ø",
        "ugrave": "ù", "uacute": "ú", "ucirc": "û", "uuml": "ü", "yacute": "ý", "yuml": "ÿ",
        "OElig": "Œ", "oelig": "œ", "Scaron": "Š", "scaron": "š", "Yuml": "Ÿ", "fnof": "ƒ",
        "circ": "ˆ", "tilde": "˜",
    ]

    public static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let scalars = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        result.reserveCapacity(scalars.count)
        var i = 0
        while i < scalars.count {
            let scalar = scalars[i]
            if scalar == "&" {
                var j = i + 1
                let maxEnd = min(scalars.count, i + 16)
                while j < maxEnd && scalars[j] != ";" { j += 1 }
                if j < maxEnd, scalars[j] == ";" {
                    let body = String(String.UnicodeScalarView(scalars[(i + 1)..<j]))
                    if let decoded = decodeEntityBody(body) {
                        result.append(contentsOf: decoded.unicodeScalars)
                        i = j + 1
                        continue
                    }
                }
            }
            result.append(scalar)
            i += 1
        }
        return String(result)
    }

    private static func decodeEntityBody(_ body: String) -> String? {
        if body.hasPrefix("#") {
            let numberPart = String(body.dropFirst())
            let value: UInt32?
            if numberPart.hasPrefix("x") || numberPart.hasPrefix("X") {
                value = UInt32(numberPart.dropFirst(), radix: 16)
            } else {
                value = UInt32(numberPart, radix: 10)
            }
            guard let value = value else { return nil }
            if value == 0 { return "" }
            if let scalar = UnicodeScalar(value) {
                if scalar.value >= 0x80, scalar.value <= 0x9F {
                    // Windows-1252 remapping for numeric references in the C1 range.
                    let cp1252: [UInt32: UInt32] = [
                        0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
                        0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
                        0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019,
                        0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
                        0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153,
                        0x9E: 0x017E, 0x9F: 0x0178,
                    ]
                    if let mapped = cp1252[scalar.value], let replacement = UnicodeScalar(mapped) {
                        return String(replacement)
                    }
                }
                return String(scalar)
            }
            return nil
        }
        if let direct = named[body] { return direct }
        if body == "AMP" { return "&" }
        if body == "LT" { return "<" }
        if body == "GT" { return ">" }
        if body == "QUOT" { return "\"" }
        return nil
    }
}
