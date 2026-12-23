import Foundation
import AppKit

public enum RTFParser {
    public static func parse(data: Data, fileName: String) throws -> EBook {
        var attributes: NSDictionary?
        let attributed: NSAttributedString
        do {
            attributed = try NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: &attributes
            )
        } catch {
            throw BookError.corrupted("这个 RTF 文件无法解析，可能已损坏或并非 RTF 格式。")
        }
        let text = attributed.string
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BookError.empty("这个 RTF 文件里没有可以阅读的文字。")
        }

        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        let metaTitle = (attributes?[NSAttributedString.DocumentAttributeKey.title] as? String)
            .map(TextUtil.cleanTitle) ?? ""
        let metaAuthor = (attributes?[NSAttributedString.DocumentAttributeKey.author] as? String)
            .map(TextUtil.cleanTitle) ?? ""

        // Dominant font size is treated as the body size. Larger standalone
        // lines become chapter or section headings.
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var sizeHistogram: [Double: Int] = [:]
        var boldHistogram: [Double: Int] = [:]
        attributed.enumerateAttributes(in: full, options: []) { attrs, range, _ in
            guard let font = attrs[.font] as? NSFont else { return }
            let slice = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !slice.isEmpty else { return }
            let key = (Double(font.pointSize) * 2).rounded() / 2
            sizeHistogram[key, default: 0] += slice.count
            let isBold = NSFontManager.shared.traits(of: font).contains(.boldFontMask)
            if isBold { boldHistogram[key, default: 0] += slice.count }
        }
        let bodySize = sizeHistogram.max(by: { $0.value < $1.value })?.key ?? 12.0

        var blocks: [BookBlock] = []
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var offset = 0
        for rawLine in lines {
            let lineLength = (rawLine as NSString).length
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            defer { offset += lineLength + 1 }
            guard !trimmed.isEmpty, offset < ns.length else { continue }

            // Locate the first non-whitespace UTF-16 position in this line.
            let lineNS = rawLine as NSString
            var local = 0
            while local < lineNS.length {
                let ch = lineNS.character(at: local)
                if ch != 32 && ch != 9 && ch != 0xA0 && ch != 0x3000 { break }
                local += 1
            }
            let attrIndex = min(offset + local, ns.length - 1)
            let attrs = attributed.attributes(at: attrIndex, effectiveRange: nil)
            let font = attrs[.font] as? NSFont
            let size = font.map { (Double($0.pointSize) * 2).rounded() / 2 } ?? bodySize
            let bold = font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false

            let kind: BlockKind
            if trimmed.count <= 48, !trimmed.contains("。"), size >= bodySize * 1.18 {
                if size >= bodySize * 1.5 { kind = .h1 }
                else if size >= bodySize * 1.25 || bold { kind = .h2 }
                else { kind = .h3 }
            } else {
                kind = .body
            }
            if kind == .h1 || kind == .h2 || kind == .h3 {
                let cleaned = TextUtil.cleanTitle(trimmed)
                if !cleaned.isEmpty { blocks.append(BookBlock(kind: kind, text: cleaned)) }
            } else {
                let cleaned = TextUtil.cleanInline(trimmed)
                if !cleaned.isEmpty { blocks.append(BookBlock(kind: .body, text: cleaned)) }
            }
        }
        guard !blocks.isEmpty else {
            throw BookError.empty("这个 RTF 文件里没有找到可以阅读的正文。")
        }
        let drafts = BookAssembler.groupDrafts(blocks: blocks, fallbackTitle: fileTitle)
        let book = BookAssembler.finalize(
            title: metaTitle.isEmpty ? fileTitle : metaTitle,
            author: metaAuthor.isEmpty ? "佚名" : metaAuthor,
            format: "RTF",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty else {
            throw BookError.empty("这个 RTF 文件里没有找到可以阅读的正文。")
        }
        return book
    }
}
