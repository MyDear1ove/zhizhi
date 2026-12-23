import Foundation
import PDFKit

public enum PDFParser {
    public static func parse(data: Data, fileName: String) throws -> EBook {
        guard let document = PDFDocument(data: data) else {
            throw BookError.corrupted("这个 PDF 无法打开，文件可能已损坏。")
        }
        if document.isLocked {
            throw BookError.encrypted("这个 PDF 带有密码保护，吱吱无法直接打开它。")
        }
        guard document.pageCount > 0 else {
            throw BookError.empty("这个 PDF 没有任何页面。")
        }

        let attributes = document.documentAttributes ?? [:]
        var metaTitle = (attributes[PDFDocumentAttribute.titleAttribute] as? String) ?? ""
        var metaAuthor = (attributes[PDFDocumentAttribute.authorAttribute] as? String) ?? ""
        metaTitle = metaTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        metaAuthor = metaAuthor.trimmingCharacters(in: .whitespacesAndNewlines)
        if metaTitle.lowercased() == "untitled" || metaTitle == "无标题" || metaTitle == "未命名" {
            metaTitle = ""
        }
        if metaTitle.hasPrefix("Microsoft Word - ") {
            metaTitle = String(metaTitle.dropFirst("Microsoft Word - ".count))
        }
        metaTitle = TextUtil.cleanTitle(metaTitle)
        metaAuthor = TextUtil.cleanTitle(metaAuthor)
        let fileTitle = TextUtil.cleanFileNameText(fileName)

        var pageBlocks: [(pageNumber: Int, blocks: [BookBlock])] = []
        var totalCharacters = 0
        var recognizedChapterCount = 0

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            let raw = page.string ?? ""
            let blocks = parsePageText(raw)
            if blocks.isEmpty { continue }
            for block in blocks {
                totalCharacters += block.text.count
                if block.kind == .h2 { recognizedChapterCount += 1 }
            }
            pageBlocks.append((pageIndex + 1, blocks))
        }

        guard totalCharacters >= 8, !pageBlocks.isEmpty else {
            throw BookError.empty("这个 PDF 里没有找到可以提取的文字。它可能是扫描的图片，或者只包含图形。")
        }

        let drafts: [SectionDraft]
        if recognizedChapterCount > 0 {
            let allBlocks = pageBlocks.flatMap { $0.blocks }
            drafts = BookAssembler.groupDrafts(blocks: allBlocks, fallbackTitle: "正文")
        } else {
            // Group text into manageable virtual chapters labelled by PDF page.
            var result: [SectionDraft] = []
            let pagesPerSection = 6
            var batchBlocks: [BookBlock] = []
            var startPage = 0
            var endPage = 0
            var pageCountInBatch = 0

            func flushBatch() {
                guard !batchBlocks.isEmpty, startPage > 0 else { return }
                let label = startPage == endPage ? "第 \(startPage) 页" : "第 \(startPage)–\(endPage) 页"
                result.append(SectionDraft(explicitTitle: nil, fallbackTitle: label, blocks: batchBlocks))
                batchBlocks = []
                startPage = 0
                endPage = 0
                pageCountInBatch = 0
            }

            for entry in pageBlocks {
                if batchBlocks.isEmpty {
                    startPage = entry.pageNumber
                } else if pageCountInBatch >= pagesPerSection {
                    flushBatch()
                    startPage = entry.pageNumber
                }
                batchBlocks.append(contentsOf: entry.blocks)
                endPage = entry.pageNumber
                pageCountInBatch += 1
            }
            flushBatch()
            drafts = result
        }

        let book = BookAssembler.finalize(
            title: metaTitle.isEmpty ? fileTitle : metaTitle,
            author: metaAuthor.isEmpty ? "佚名" : metaAuthor,
            format: "PDF",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty else {
            throw BookError.empty("这个 PDF 里没有找到可以阅读的正文。")
        }
        return book
    }

    // MARK: - Reflowing extracted PDF lines

    private struct PDFLine {
        var text: String
        let indented: Bool
    }

    static func parsePageText(_ raw: String) -> [BookBlock] {
        guard !raw.isEmpty else { return [] }
        var normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{000C}", with: "\n\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{00AD}", with: "")
        normalized = normalized.replacingOccurrences(of: "\u{FEFF}", with: "")

        var lines: [PDFLine] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            let expanded = rawLine.replacingOccurrences(of: "\t", with: "    ")
            let trimmed = expanded.trimmingCharacters(in: .whitespacesAndNewlines)
            let indent = expanded.hasPrefix("  ") || expanded.hasPrefix("\u{3000}")
            lines.append(PDFLine(text: trimmed, indented: indent && !trimmed.isEmpty))
        }

        // Remove a bare page number at the top or bottom of the extracted page.
        // These running feet/heads are layout furniture, not reading text.
        let nonEmptyIndices = lines.indices.filter { !lines[$0].text.isEmpty }
        if let first = nonEmptyIndices.first, isPageFurniture(lines[first].text) {
            lines[first].text = ""
        }
        if let last = nonEmptyIndices.last, last != nonEmptyIndices.first, isPageFurniture(lines[last].text) {
            lines[last].text = ""
        }

        let nonEmpty = lines.filter { !$0.text.isEmpty }
        guard !nonEmpty.isEmpty else { return [] }

        let lengths = nonEmpty.map { $0.text.count }.sorted()
        let p80Index = min(lengths.count - 1, Int(Double(lengths.count - 1) * 0.80))
        let typicalWidth = max(8, lengths[p80Index])
        let terminalCount = nonEmpty.filter { endsTerminal($0.text) }.count
        let breakAtEverySentence = Double(terminalCount) / Double(nonEmpty.count) >= 0.58
        let shortDoc = nonEmpty.count <= 2

        var blocks: [BookBlock] = []
        var current = ""

        func flush() {
            let cleaned = TextUtil.normalizeWhitespace(current)
            current.removeAll()
            guard !cleaned.isEmpty else { return }
            blocks.append(BookBlock(kind: .body, text: cleaned))
        }

        for index in 0..<lines.count {
            let line = lines[index]
            if line.text.isEmpty {
                flush()
                continue
            }
            // A recognizable chapter heading becomes a real section boundary.
            let rawHeadingCandidate = TextUtil.collapseWhitespace(line.text)
            if let heading = PlainTextParser.chapterHeadingTitle(rawHeadingCandidate) {
                flush()
                blocks.append(BookBlock(kind: .h2, text: heading))
                continue
            }
            let text = TextUtil.normalizeWhitespace(line.text)
            guard !text.isEmpty else { continue }

            if !current.isEmpty, line.indented {
                flush()
            }

            // Look ahead to the next non-empty line.
            var next: PDFLine?
            if index + 1 < lines.count {
                var j = index + 1
                while j < lines.count, lines[j].text.isEmpty { j += 1 }
                if j < lines.count { next = lines[j] }
            }
            let nextIsChapter = next.map { PlainTextParser.chapterHeadingTitle($0.text) != nil } ?? false
            if nextIsChapter { flush() }

            if current.isEmpty {
                current = text
            } else {
                appendJoinedPDFLine(&current, text)
            }

            let ends = endsTerminal(text)
            var shouldBreak = false
            if next == nil {
                shouldBreak = true
            } else if ends {
                if breakAtEverySentence || shortDoc {
                    shouldBreak = true
                } else if text.count < Int(Double(typicalWidth) * 0.79) {
                    shouldBreak = true
                }
            }
            if let next = next, next.indented && ends { shouldBreak = true }
            if nextIsChapter { shouldBreak = true }
            if shouldBreak { flush() }
        }
        flush()
        return blocks
    }

    private static func endsTerminal(_ line: String) -> Bool {
        PlainTextParser.endsWithTerminalPunctuation(line)
    }

    private static func isPageFurniture(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count <= 18 else { return false }
        let patterns = [
            #"^(?:\d{1,4}|[ivxlcdm]{1,8})\s*(?:[/／·—–-]\s*(?:\d{1,4}|[ivxlcdm]{1,8}))?$"#,
            #"^第\s*\d{1,4}\s*页(?:\s*[/／·]?\s*共\s*\d{1,4}\s*页)?$"#,
            #"^(?:page|p\.)\s*\d{1,4}(?:\s*(?:of|/)\s*\d{1,4})?$"#,
        ]
        for pattern in patterns {
            if trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    private static func appendJoinedPDFLine(_ current: inout String, _ next: String) {
        guard let last = current.last, let first = next.first else {
            current += next
            return
        }
        // Join a word split by a hyphen at a line ending.
        if last == "-", first.isLowercase, current.count >= 2 {
            let beforeHyphen = current[current.index(before: current.endIndex)]
            _ = beforeHyphen
            current.removeLast()
            current += next
            return
        }
        if last.isASCII, first.isASCII,
           (last.isLetter || last.isNumber || ",.;:!?".contains(last)),
           (first.isLetter || first.isNumber || first == "(" || first == "[") {
            current += " " + next
        } else if last.isASCII && (last.isLetter || last == "." || last == "," || last == ";" || last == ":"),
                  !first.isASCII, first != "“", first != "‘" {
            current += " " + next
        } else {
            current += next
        }
    }
}

private extension TextUtil {
    static func cleanFileNameText(_ fileName: String) -> String {
        cleanFileNameTitle(fileName)
    }
}
