import Foundation

public enum PlainTextParser {
    public static func parse(data: Data, fileName: String) throws -> EBook {
        let text = TextDecoder.decode(data)
        return try parse(text: text, fileName: fileName)
    }

    public static func parse(text decoded: String, fileName: String) throws -> EBook {
        let normalized = decoded
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        let rawLines = normalized.components(separatedBy: "\n")
        let trimmedLines = rawLines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard trimmedLines.contains(where: { !$0.isEmpty }) else {
            throw BookError.empty("这个文本文件是空的，没有可以阅读的文字。")
        }

        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        var title: String?
        var author: String?
        var skipped = Set<Int>()

        // Metadata is common at the top of downloaded TXT novels. Only inspect
        // the opening lines; later "作者：" lines can belong to the story.
        var inspected = 0
        var firstContentLine: Int?
        for (index, line) in trimmedLines.enumerated() {
            if line.isEmpty { continue }
            if isChapterHeading(line) { break }
            inspected += 1
            if inspected > 18 { break }
            if firstContentLine == nil { firstContentLine = index }

            if let m = captures(#"^《([^》]{1,50})》(?:\s*(?:作\s*者|著\s*者|作者)\s*[：:]\s*(.+))?$"#, line) {
                if title == nil { title = TextUtil.cleanTitle(m[1]) }
                if m.count > 2, author == nil {
                    let embeddedAuthor = cleanAuthor(m[2])
                    if !embeddedAuthor.isEmpty { author = embeddedAuthor }
                }
                skipped.insert(index)
                continue
            }
            if let m = captures(#"^(?:书\s*名|标\s*题|Title)\s*[：:]\s*(.+)$"#, line, caseInsensitive: true) {
                if let both = captures(#"^(.{1,40}?)\s+(?:作\s*者|著\s*者)\s*[：:]\s*(.+)$"#, m[1]) {
                    if title == nil { title = TextUtil.cleanTitle(both[1]) }
                    if author == nil { author = cleanAuthor(both[2]) }
                } else if title == nil {
                    title = TextUtil.cleanTitle(m[1])
                }
                skipped.insert(index)
                continue
            }
            if let m = captures(#"^(?:作\s*者|著\s*者|Author)\s*[：:]\s*(.+)$"#, line, caseInsensitive: true) {
                if author == nil { author = cleanAuthor(m[1]) }
                skipped.insert(index)
                continue
            }
            if let m = captures(#"^(.{1,30}?)\s+(?:作\s*者|著\s*者)\s*[：:]\s*(.+)$"#, line) {
                if title == nil { title = TextUtil.cleanTitle(m[1]) }
                if author == nil { author = cleanAuthor(m[2]) }
                skipped.insert(index)
                continue
            }
            if let m = captures(#"^(.{1,28}?)\s*[（(]\s*(?:作\s*者|著)\s*[：:]?\s*([^）)]+)\s*[）)]\s*$"#, line) {
                if title == nil { title = TextUtil.cleanTitle(m[1]) }
                if author == nil { author = cleanAuthor(m[2]) }
                skipped.insert(index)
                continue
            }
            // A bare "by Author" at the very top, when there is a separate title.
            if inspected <= 3, let m = captures(#"^[Bb]y\s+(.{1,40})$"#, line) {
                if author == nil { author = cleanAuthor(m[1]) }
                skipped.insert(index)
                continue
            }
        }

        // A first line wrapped in 《》 or followed by an author line is a title
        // even when the file did not label it.
        if title == nil, let firstIdx = firstContentLine {
            let first = trimmedLines[firstIdx]
            if let m = captures(#"^《([^》]{1,48})》$"#, first), !isChapterHeading(first) {
                title = TextUtil.cleanTitle(m[1])
                skipped.insert(firstIdx)
            } else if first.count <= 28,
                      !first.contains(where: { "。！？，,；;：:".contains($0) }),
                      !isChapterHeading(first),
                      nextNonEmptyLine(after: firstIdx, in: trimmedLines).map({ captures(#"^(?:作\s*者|著\s*者|Author)\s*[：:]\s*(.+)$"#, $0, caseInsensitive: true) != nil }) == true {
                title = TextUtil.cleanTitle(first)
                skipped.insert(firstIdx)
            }
        }

        var blocks: [BookBlock] = []
        var pendingParagraph = ""

        func flushParagraph() {
            guard !pendingParagraph.isEmpty else { return }
            blocks.append(BookBlock(kind: .body, text: pendingParagraph))
            pendingParagraph.removeAll(keepingCapacity: true)
        }

        func appendWrapped(_ next: String) {
            if pendingParagraph.isEmpty {
                pendingParagraph = next
            } else {
                if let last = pendingParagraph.unicodeScalars.last,
                   let first = next.unicodeScalars.first,
                   last.isASCII, first.isASCII,
                   (CharacterSet.alphanumerics.contains(last) || CharacterSet.alphanumerics.contains(first)) {
                    pendingParagraph += " "
                }
                pendingParagraph += next
            }
        }

        for (index, line) in trimmedLines.enumerated() {
            if line.isEmpty {
                flushParagraph()
                continue
            }
            if skipped.contains(index) {
                flushParagraph()
                continue
            }
            if isOrnamentLine(line) {
                flushParagraph()
                blocks.append(BookBlock(kind: .separator, text: "·  ·  ·"))
                continue
            }
            if let heading = chapterHeadingTitle(line) {
                flushParagraph()
                // Avoid duplicate consecutive chapter headings.
                if let last = blocks.last, last.kind == .h1, TextUtil.cleanTitle(last.text) == heading {
                    continue
                }
                if let last = blocks.last, last.kind == .h1, blocks.count >= 2 {
                    // Two identical headings back to back are harmless to grouping,
                    // but do not let an empty duplicate create an empty chapter.
                }
                blocks.append(BookBlock(kind: .h1, text: heading))
                continue
            }

            let clean = TextUtil.normalizeWhitespace(line)
            guard !clean.isEmpty else { continue }
            if pendingParagraph.isEmpty {
                pendingParagraph = clean
            } else if endsWithTerminalPunctuation(pendingParagraph) {
                flushParagraph()
                pendingParagraph = clean
            } else {
                appendWrapped(clean)
            }
        }
        flushParagraph()

        let baseTitle = title ?? fileTitle
        let drafts = BookAssembler.groupDrafts(blocks: blocks, fallbackTitle: baseTitle)
        let book = BookAssembler.finalize(
            title: baseTitle,
            author: author ?? "佚名",
            format: "TXT",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty, !book.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BookError.empty("这个文本文件里没有找到可以阅读的正文。")
        }
        return book
    }

    // MARK: - Heading detection

    private static let headingPatterns: [String] = [
        #"^(?:正文\s*)?第\s*[0-9零〇一二两三四五六七八九十百千万]+\s*[章节卷回部篇集幕折](?:$|[\s：:、.．·—-].*|[^\s。！？；，,]{1,32}$)"#,
        #"^(?:序章|序言|自序|代序|楔子|引子|引言|前言|后记|尾声|终章|完本感言|完结感言|上架感言|新书感言|作者的话|内容简介|作品简介)(?:$|[\s：:·—-].*|[^\s。！？；，,]{1,24}$)"#,
        #"^(?:Chapter|CHAPTER|Part|PART|Book|BOOK)\s+(?:\d+|[IVXLCDM]+|One|Two|Three|Four|Five|Six|Seven|Eight|Nine|Ten|Eleven|Twelve)\b.*$"#,
        #"^(?:[0-9]{1,4}|[零〇一二三四五六七八九十百]{1,5})[、.．]\s*[^\s].*$"#,
        #"^(?:[上中下]卷|[卷部]\s*[零〇一二两三四五六七八九十百千万0-9]{1,10})(?:$|[\s：:、.．·—-].*|[^\s。！？；，,]{1,28}$)"#,
    ]

    static func chapterHeadingTitle(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 48 else { return nil }
        guard !trimmed.contains("。") else { return nil }
        // A heading normally does not end with a comma or colon; allow question
        // and exclamation marks because chapter titles sometimes use them.
        guard !trimmed.hasSuffix("，") && !trimmed.hasSuffix(",") && !trimmed.hasSuffix("：") && !trimmed.hasSuffix(":") else { return nil }
        for pattern in headingPatterns {
            if captures(pattern, trimmed, caseInsensitive: true) != nil {
                let title = TextUtil.cleanTitle(trimmed)
                return title.isEmpty ? nil : title
            }
        }
        return nil
    }

    static func isChapterHeading(_ line: String) -> Bool {
        chapterHeadingTitle(line) != nil
    }

    private static func isOrnamentLine(_ line: String) -> Bool {
        TextUtil.isOrnament(TextUtil.normalizeWhitespace(line))
    }

    static func endsWithTerminalPunctuation(_ text: String) -> Bool {
        var chars = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        let closing: Set<Character> = ["”", "’", "」", "』", "）", ")", "》", "】", "\"", "'"]
        while let last = chars.last, closing.contains(last) { chars.removeLast() }
        guard let last = chars.last else { return true }
        return "。！？!?….".contains(last)
    }

    private static func nextNonEmptyLine(after index: Int, in lines: [String]) -> String? {
        guard index + 1 < lines.count else { return nil }
        for j in (index + 1)..<lines.count {
            if !lines[j].isEmpty { return lines[j] }
        }
        return nil
    }

    private static func cleanAuthor(_ raw: String) -> String {
        var s = TextUtil.cleanTitle(raw)
        s = s.replacingOccurrences(of: #"\s*(?:著|编著|原著|作品)$"#, with: "", options: .regularExpression)
        return s
    }

    static func captures(_ pattern: String, _ text: String, caseInsensitive: Bool = false) -> [String]? {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        var groups: [String] = []
        for i in 0..<match.numberOfRanges {
            let r = match.range(at: i)
            if r.location == NSNotFound {
                groups.append("")
            } else {
                groups.append(ns.substring(with: r))
            }
        }
        return groups
    }
}

public enum MarkdownParser {
    public static func parse(data: Data, fileName: String) throws -> EBook {
        let text = TextDecoder.decode(data)
        return try parse(text: text, fileName: fileName)
    }

    public static func parse(text decoded: String, fileName: String) throws -> EBook {
        let normalized = decoded
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        var lines = normalized.components(separatedBy: "\n")
        var metaTitle: String?
        var metaAuthor: String?

        // YAML front matter.
        if let first = lines.first?.trimmingCharacters(in: .whitespaces), first == "---" {
            if let closing = lines.dropFirst().prefix(30).firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
                let header = lines[1..<closing]
                for line in header {
                    if let m = PlainTextParser.captures(#"^\s*title\s*:\s*(.+?)\s*$"#, line, caseInsensitive: true) {
                        metaTitle = stripYAMLQuotes(m[1])
                    } else if let m = PlainTextParser.captures(#"^\s*author\s*:\s*(.+?)\s*$"#, line, caseInsensitive: true) {
                        metaAuthor = stripYAMLQuotes(m[1])
                    }
                }
                lines.removeFirst(closing + 1)
            }
        }

        var blocks: [BookBlock] = []
        var paragraphLines: [String] = []
        var quoteLines: [String] = []
        var inFence = false
        var fenceLines: [String] = []
        var codeLang = ""

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let joined = joinMarkdownLines(paragraphLines)
            paragraphLines.removeAll()
            let clean = stripInline(joined)
            if !clean.isEmpty { blocks.append(BookBlock(kind: .body, text: clean)) }
        }

        func flushQuote() {
            guard !quoteLines.isEmpty else { return }
            if let last = quoteLines.last, last.isEmpty { quoteLines.removeLast() }
            // Consecutive quote lines form one or more paragraph(s); each quote
            // line in this simple reader is kept as its own soft paragraph group.
            var group: [String] = []
            func emitGroup() {
                guard !group.isEmpty else { return }
                let joined = joinMarkdownLines(group)
                group.removeAll()
                let clean = stripInline(joined)
                if !clean.isEmpty { blocks.append(BookBlock(kind: .quote, text: clean)) }
            }
            for q in quoteLines {
                if q.isEmpty { emitGroup() } else { group.append(q) }
            }
            emitGroup()
            quoteLines.removeAll()
        }

        var i = 0
        while i < lines.count {
            let raw = lines[i]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            if inFence {
                let fenceCheck = raw.trimmingCharacters(in: .whitespaces)
                if fenceCheck.hasPrefix("```") || fenceCheck.hasPrefix("~~~") {
                    inFence = false
                    let content = fenceLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    fenceLines.removeAll()
                    if !content.isEmpty {
                        // Code/verse blocks keep their line breaks as soft breaks.
                        let cleaned = content.components(separatedBy: "\n")
                            .map { TextUtil.normalizeWhitespace(stripInline($0)) }
                            .joined(separator: TextUtil.softBreak)
                        if !cleaned.isEmpty { blocks.append(BookBlock(kind: .quote, text: cleaned)) }
                    }
                    i += 1
                    continue
                }
                fenceLines.append(raw)
                i += 1
                continue
            }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                flushQuote()
                inFence = true
                codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                _ = codeLang
                i += 1
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                flushQuote()
                i += 1
                continue
            }

            // Setext heading: the underline belongs to the previous line.
            if !paragraphLines.isEmpty, i + 1 < lines.count || !paragraphLines.isEmpty {
                // handled when we look ahead from the underline line below
            }
            if trimmed.range(of: #"^=+\s*$"#, options: .regularExpression) != nil, !paragraphLines.isEmpty {
                let heading = paragraphLines.joined(separator: " ")
                paragraphLines.removeAll()
                flushQuote()
                let clean = stripInline(heading)
                if !clean.isEmpty { blocks.append(BookBlock(kind: .h1, text: clean)) }
                i += 1
                continue
            }
            if trimmed.range(of: #"^-{2,}\s*$"#, options: .regularExpression) != nil, !paragraphLines.isEmpty {
                let heading = paragraphLines.joined(separator: " ")
                paragraphLines.removeAll()
                flushQuote()
                let clean = stripInline(heading)
                if !clean.isEmpty { blocks.append(BookBlock(kind: .h2, text: clean)) }
                i += 1
                continue
            }

            if let heading = markdownHeading(trimmed) {
                flushParagraph()
                flushQuote()
                let clean = stripInline(heading.text)
                if !clean.isEmpty { blocks.append(BookBlock(kind: heading.kind, text: clean)) }
                i += 1
                continue
            }

            if isThematicBreak(trimmed) {
                flushParagraph()
                flushQuote()
                blocks.append(BookBlock(kind: .separator, text: "·  ·  ·"))
                i += 1
                continue
            }

            if let m = PlainTextParser.captures(#"^\s{0,3}>\s?(.*)$"#, raw) {
                flushParagraph()
                quoteLines.append(m[1])
                i += 1
                continue
            } else if !quoteLines.isEmpty {
                flushQuote()
            }

            if let m = PlainTextParser.captures(#"^\s{0,3}[-+*]\s+(.*)$"#, raw) {
                flushParagraph()
                let clean = stripInline(m[1])
                if !clean.isEmpty { blocks.append(BookBlock(kind: .body, text: "• " + clean)) }
                i += 1
                continue
            }
            if let m = PlainTextParser.captures(#"^\s{0,3}\d+[.)]\s+(.*)$"#, raw) {
                flushParagraph()
                let clean = stripInline(m[1])
                if !clean.isEmpty { blocks.append(BookBlock(kind: .body, text: clean)) }
                i += 1
                continue
            }

            // Setext headings with one or more text lines immediately before an
            // underline are dealt with above when the underline is encountered.
            paragraphLines.append(trimmed)
            i += 1
        }
        if inFence {
            let content = fenceLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !content.isEmpty { blocks.append(BookBlock(kind: .quote, text: stripInline(content))) }
        }
        flushParagraph()
        flushQuote()

        guard !blocks.isEmpty else {
            throw BookError.empty("这个 Markdown 文件里没有找到可以阅读的正文。")
        }

        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        let h1Blocks = blocks.filter { $0.kind == .h1 }
        let titleFromH1: String? = (h1Blocks.count == 1 && blocks.first?.kind == .h1) ? h1Blocks[0].text : nil
        let baseTitle = metaTitle ?? titleFromH1 ?? fileTitle
        let drafts = BookAssembler.groupDrafts(blocks: blocks, fallbackTitle: fileTitle)
        let book = BookAssembler.finalize(
            title: baseTitle,
            author: metaAuthor ?? "佚名",
            format: "Markdown",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty else {
            throw BookError.empty("这个 Markdown 文件里没有找到可以阅读的正文。")
        }
        return book
    }

    private static func markdownHeading(_ trimmed: String) -> (kind: BlockKind, text: String)? {
        guard let m = PlainTextParser.captures(#"^(#{1,6})\s+(.+?)\s*#*\s*$"#, trimmed) else { return nil }
        let level = m[1].count
        let kind: BlockKind = level == 1 ? .h1 : (level == 2 ? .h2 : .h3)
        return (kind, m[2])
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        let set = Set(compact)
        return set.count == 1 && (set.contains("-") || set.contains("*") || set.contains("_"))
    }

    private static func joinMarkdownLines(_ lines: [String]) -> String {
        var result = ""
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if result.isEmpty {
                result = line
            } else if endsWithHardBreak(result) {
                result.removeLast(2)
                result += TextUtil.softBreak + line
            } else {
                let last = result.unicodeScalars.last
                let first = line.unicodeScalars.first
                if let a = last, let b = first, a.isASCII, b.isASCII,
                   (CharacterSet.alphanumerics.contains(a) || CharacterSet.alphanumerics.contains(b)) {
                    result += " "
                }
                result += line
            }
        }
        return result
    }

    private static func endsWithHardBreak(_ s: String) -> Bool {
        s.hasSuffix("  ") || s.hasSuffix("\\")
    }

    private static func stripInline(_ input: String) -> String {
        var s = input
        // Backslash escapes.
        s = s.replacingOccurrences(of: #"\\([\\`*{}\[\]()#+\-.!_>])"#, with: "$1", options: .regularExpression)
        // Images and links: keep their human-readable label.
        s = s.replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\[[^\]]*\]"#, with: "$1", options: .regularExpression)
        // Raw HTML tags.
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        // Emphasis and inline code markers.
        for marker in ["***", "___", "**", "__", "~~", "`", "*"] {
            s = s.replacingOccurrences(of: marker, with: "")
        }
        s = HTMLEntities.decode(s)
        s = s.replacingOccurrences(of: "\u{2028}", with: TextUtil.softBreak)
        // Normalise source whitespace while preserving explicit hard breaks.
        let lines = s.components(separatedBy: TextUtil.softBreak).map { TextUtil.normalizeWhitespace($0) }
        return lines.joined(separator: TextUtil.softBreak).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripYAMLQuotes(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 2, (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            s.removeFirst()
            s.removeLast()
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}
