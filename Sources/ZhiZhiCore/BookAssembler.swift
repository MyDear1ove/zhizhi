import Foundation

/// An intermediate chapter before long sections are split for fast pagination.
public struct SectionDraft: Sendable {
    public var explicitTitle: String?
    public var fallbackTitle: String
    public var blocks: [BookBlock]

    public init(explicitTitle: String?, fallbackTitle: String, blocks: [BookBlock]) {
        self.explicitTitle = explicitTitle
        self.fallbackTitle = fallbackTitle
        self.blocks = blocks
    }
}

public enum BookAssembler {
    private static let splitThreshold = 7200
    private static let splitTarget = 3600

    /// Splits a flat block stream at h1/h2 headings. h1/h2 become chapter titles
    /// and are removed from the body; h3 stays in the body as a subheading.
    public static func groupDrafts(blocks rawBlocks: [BookBlock], fallbackTitle: String) -> [SectionDraft] {
        let blocks = sanitize(rawBlocks)
        guard !blocks.isEmpty else { return [] }

        var drafts: [SectionDraft] = []
        var currentTitle: String?
        var currentBlocks: [BookBlock] = []
        var hasOpenDraft = false
        var sawHeading = false

        func emitCurrent(preamble: Bool = false) {
            guard hasOpenDraft || !currentBlocks.isEmpty else { return }
            let fallback: String
            if preamble, currentTitle == nil {
                fallback = "卷首"
            } else {
                fallback = TextUtil.cleanTitle(fallbackTitle).isEmpty ? "正文" : TextUtil.cleanTitle(fallbackTitle)
            }
            drafts.append(SectionDraft(explicitTitle: currentTitle, fallbackTitle: fallback, blocks: currentBlocks))
            currentBlocks = []
            currentTitle = nil
            hasOpenDraft = false
        }

        for block in blocks {
            if block.kind == .h1 || block.kind == .h2 {
                let title = TextUtil.cleanTitle(block.text.replacingOccurrences(of: TextUtil.softBreak, with: " "))
                if !title.isEmpty {
                    if currentTitle == title, currentBlocks.isEmpty, hasOpenDraft {
                        // Some converters emit the same chapter heading twice
                        // (for example a hidden title page heading plus the
                        // visible one). Keep a single chapter, not an empty one.
                        continue
                    }
                    emitCurrent(preamble: !sawHeading)
                    sawHeading = true
                    currentTitle = title
                    hasOpenDraft = true
                    continue
                }
            }
            if block.kind == .separator, currentBlocks.isEmpty || currentBlocks.last?.kind == .separator {
                continue
            }
            currentBlocks.append(block)
            hasOpenDraft = true
        }
        emitCurrent(preamble: !sawHeading)
        return drafts
    }

    /// Finalizes drafts into stored sections, splitting very long chapters so
    /// pagination stays quick even for multi-megabyte text files.
    public static func assemble(drafts: [SectionDraft], bookTitle: String) -> [BookSection] {
        var sections: [BookSection] = []
        let fallbackBook = TextUtil.cleanTitle(bookTitle).isEmpty ? "正文" : TextUtil.cleanTitle(bookTitle)

        for draft in drafts {
            let blocks = sanitize(draft.blocks)
            let explicit = draft.explicitTitle.map(TextUtil.cleanTitle) ?? ""
            let hasExplicit = !explicit.isEmpty
            var rawTitle = hasExplicit ? explicit : TextUtil.cleanTitle(draft.fallbackTitle)
            if rawTitle.isEmpty { rawTitle = fallbackBook }

            if blocks.isEmpty {
                if hasExplicit {
                    sections.append(makeSection(title: rawTitle, blocks: [], showsTitle: true, inTOC: true))
                }
                continue
            }

            let total = blocks.reduce(0) { $0 + $1.text.count + 1 }
            let chunks: [[BookBlock]]
            if total <= splitThreshold {
                chunks = [blocks]
            } else {
                chunks = splitBlocks(blocks, target: splitTarget)
            }

            if chunks.count == 1 {
                sections.append(makeSection(
                    title: rawTitle,
                    blocks: chunks[0],
                    showsTitle: hasExplicit,
                    inTOC: true
                ))
            } else if hasExplicit {
                for (idx, chunk) in chunks.enumerated() {
                    sections.append(makeSection(
                        title: idx == 0 ? rawTitle : "\(rawTitle)（续）",
                        blocks: chunk,
                        showsTitle: idx == 0,
                        inTOC: idx == 0
                    ))
                }
            } else {
                for (idx, chunk) in chunks.enumerated() {
                    let title = rawTitle == "卷首"
                        ? "卷首 · \(TextUtil.chineseOrdinal(idx + 1))"
                        : "\(rawTitle) · \(TextUtil.chineseOrdinal(idx + 1))"
                    sections.append(makeSection(
                        title: title,
                        blocks: chunk,
                        showsTitle: false,
                        inTOC: true
                    ))
                }
            }
        }
        return sections
    }

    private static func makeSection(title: String, blocks: [BookBlock], showsTitle: Bool, inTOC: Bool) -> BookSection {
        BookSection(
            id: "s\(UUID().uuidString)",
            title: title,
            blocks: blocks,
            showsTitle: showsTitle,
            inTOC: inTOC
        )
    }

    /// Reassigns stable, short IDs after a book has been assembled.
    public static func assignStableIDs(_ sections: inout [BookSection]) {
        for index in sections.indices {
            sections[index].id = "s\(index)"
        }
    }

    private static func sanitize(_ rawBlocks: [BookBlock]) -> [BookBlock] {
        var result: [BookBlock] = []
        for var block in rawBlocks {
            if block.kind == .separator {
                block.text = "·  ·  ·"
            } else {
                block.text = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !block.text.isEmpty else { continue }
            if block.kind == .separator {
                if result.isEmpty || result.last?.kind == .separator { continue }
            }
            result.append(block)
        }
        while let last = result.last, last.kind == .separator { result.removeLast() }
        return result
    }

    private static func splitBlocks(_ blocks: [BookBlock], target: Int) -> [[BookBlock]] {
        // Very long single blocks (often a chapter pasted as one paragraph) are
        // split near sentence boundaries before packing blocks into chunks.
        var prepared: [BookBlock] = []
        for block in blocks {
            if block.kind == .separator {
                prepared.append(block)
            } else if block.text.count > target * 3 / 2 {
                let pieces = splitText(block.text, target: target)
                for piece in pieces {
                    prepared.append(BookBlock(kind: block.kind, text: piece))
                }
            } else {
                prepared.append(block)
            }
        }

        var chunks: [[BookBlock]] = []
        var current: [BookBlock] = []
        var currentSize = 0
        for block in prepared {
            let blockSize = block.text.count + 1
            if !current.isEmpty, currentSize + blockSize > target {
                chunks.append(current)
                current = []
                currentSize = 0
            }
            current.append(block)
            currentSize += blockSize
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    static func splitText(_ text: String, target: Int) -> [String] {
        let chars = Array(text)
        guard chars.count > target else { return [text] }
        var pieces: [String] = []
        var start = 0
        let preferred: Set<Character> = ["。", "！", "？", "；", "…", ".", "!", "?", ";", "\u{2028}", "”", "」"]
        while start < chars.count {
            let remaining = chars.count - start
            if remaining <= Int(Double(target) * 1.25) {
                let piece = String(chars[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty { pieces.append(piece) }
                break
            }
            let hardEnd = min(chars.count, start + target)
            let softStart = min(hardEnd, start + target / 2)
            var cut = hardEnd
            var k = hardEnd - 1
            while k >= softStart {
                if preferred.contains(chars[k]) {
                    cut = k + 1
                    break
                }
                k -= 1
            }
            if cut <= start { cut = min(chars.count, start + target) }
            let piece = String(chars[start..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { pieces.append(piece) }
            start = cut
        }
        return pieces
    }

    public static func finalize(
        title: String,
        author: String,
        format: String,
        drafts: [SectionDraft],
        bookTitleForFallback: String? = nil
    ) -> EBook {
        let safeTitle = TextUtil.cleanTitle(title).isEmpty
            ? (bookTitleForFallback ?? "未命名书稿")
            : TextUtil.cleanTitle(title)
        var sections = assemble(drafts: drafts, bookTitle: safeTitle)
        assignStableIDs(&sections)
        return EBook(
            title: safeTitle,
            author: TextUtil.normalizeAuthor(author),
            format: format,
            sections: sections
        )
    }
}
