import Foundation

/// Reads unencrypted PalmDOC / MOBI / AZW3 (KF8) books. Only text is kept;
/// covers, embedded fonts and illustrations are intentionally discarded.
public enum MOBIParser {
    public static func parse(data: Data, fileName: String, formatHint: String) throws -> EBook {
        let bytes = [UInt8](data)
        guard bytes.count >= 86 else {
            throw BookError.corrupted("这个 \(formatHint) 文件内容不完整，无法打开。")
        }
        let type = ascii(bytes, 60, 4)
        let creator = ascii(bytes, 64, 4)
        let headerTextEncoding = u32(bytes, 0) // unused; kept for clarity of offsets
        _ = headerTextEncoding

        let isMobiContainer = type == "BOOK" && (creator == "MOBI" || ascii(bytes, 60, 4) == "BOOK")
            && ascii(bytes, 16, 4) == "MOBI"
        let isPalmDoc = (type == "TEXt" && creator == "REAd") || type == "BOOK"
        guard isMobiContainer || isPalmDoc else {
            throw BookError.corrupted("这不是有效的 MOBI、AZW 或 AZW3 文件。")
        }

        let numRecords = Int(be16(bytes, 76))
        guard numRecords >= 2, 78 + numRecords * 8 + 2 <= bytes.count else {
            throw BookError.corrupted("这个 \(formatHint) 文件的记录表不完整。")
        }
        var offsets: [Int] = []
        offsets.reserveCapacity(numRecords + 1)
        for i in 0..<numRecords {
            let off = Int(be32(bytes, 78 + i * 8))
            guard off >= 0, off <= bytes.count else {
                throw BookError.corrupted("这个 \(formatHint) 文件的数据位置无效。")
            }
            offsets.append(off)
        }
        offsets.append(bytes.count)
        for i in 0..<numRecords {
            guard offsets[i] <= offsets[i + 1] else {
                throw BookError.corrupted("这个 \(formatHint) 文件的记录顺序已损坏。")
            }
        }
        let record0 = Array(bytes[offsets[0]..<offsets[1]])
        guard record0.count >= 16 else {
            throw BookError.corrupted("这个 \(formatHint) 文件的文件头不完整。")
        }

        let compression = Int(be16(record0, 0))
        let textLength = Int(be32(record0, 4))
        let textRecordCount = Int(be16(record0, 8))
        let hasMobiHeader = record0.count >= 24 && ascii(record0, 16, 4) == "MOBI"

        if compression == 17480 {
            throw BookError.unreadable("这本 MOBI 使用了较旧的 Huff/CDIC 压缩，吱吱暂时无法解开。")
        }
        guard compression == 1 || compression == 2 else {
            throw BookError.corrupted("这个 \(formatHint) 文件使用了无法识别的压缩方式（\(compression)）。")
        }
        guard textLength > 0, textRecordCount > 0 else {
            throw BookError.empty("这个 \(formatHint) 文件没有可阅读的正文。")
        }

        // PalmDOC files have no MOBI header. Their bytes 12–15 are a current
        // position field, not encryption information.
        if !hasMobiHeader {
            guard type == "TEXt" || type == "BOOK" else {
                throw BookError.corrupted("这个 \(formatHint) 文件缺少 MOBI 标头。")
            }
            let rawText = try extractText(
                bytes: bytes,
                offsets: offsets,
                firstRecord: 1,
                recordCount: textRecordCount,
                compression: compression,
                textLength: textLength,
                extraDataFlags: 0
            )
            let decoded = TextDecoder.decode(Data(rawText))
            let plain = try PlainTextParser.parse(text: decoded, fileName: fileName)
            return EBook(title: plain.title, author: plain.author, format: formatHint, sections: plain.sections)
        }

        // ---- MOBI header (all offsets below are relative to "MOBI") ----
        guard record0.count >= 16 + 0xE8 - 1 || record0.count >= 16 + 0x94 else {
            throw BookError.corrupted("这个 \(formatHint) 文件的 MOBI 标头过短。")
        }
        let headerLength = Int(be32(record0, 16 + 4))
        guard headerLength >= 0x60, 16 + headerLength <= record0.count else {
            throw BookError.corrupted("这个 \(formatHint) 文件的 MOBI 标头长度无效。")
        }
        let mobiType = be32(record0, 16 + 8)
        let textEncoding = be32(record0, 16 + 12)
        let fileVersion = be32(record0, 16 + 20)
        let fullNameOffset = Int(be32(record0, 16 + 0x44))
        let fullNameLength = Int(be32(record0, 16 + 0x48))
        let exthFlags = headerLength >= 0x74 ? be32(record0, 16 + 0x70) : 0
        let drmOffset = headerLength >= 0x9C ? be32(record0, 16 + 0x98) : 0xFFFFFFFF
        let drmCount = headerLength >= 0xA0 ? be32(record0, 16 + 0x9C) : 0xFFFFFFFF
        let drmSize = headerLength >= 0xA4 ? be32(record0, 16 + 0xA0) : 0
        let encryptionType = be16(record0, 12)
        let extraDataFlags = headerLength >= 0xE4 ? be32(record0, 16 + 0xE0) : 0
        let firstContentRecordHeader = headerLength >= 0xB2 ? Int(be16(record0, 16 + 0xB0)) : 1

        let hasDRM = encryptionType != 0
            || (drmOffset != 0xFFFFFFFF && drmOffset != 0 && drmCount != 0 && drmCount != 0xFFFFFFFF && drmSize > 0)
        if hasDRM {
            throw BookError.encrypted("这本 \(formatHint) 书带有 DRM 加密，吱吱无法直接打开它。")
        }

        // ---- EXTH metadata ----
        var exthTitle: String?
        var exthAuthors: [String] = []
        let exthStart = 16 + headerLength
        if exthFlags & 0x40 != 0, exthStart + 12 <= record0.count, ascii(record0, exthStart, 4) == "EXTH" {
            let count = Int(be32(record0, exthStart + 8))
            var p = exthStart + 12
            var recordsRead = 0
            while recordsRead < count, p + 8 <= record0.count {
                let type = be32(record0, p)
                let length = Int(be32(record0, p + 4))
                guard length >= 8, p + length <= record0.count else { break }
                let payload = Array(record0[(p + 8)..<(p + length)])
                switch type {
                case 100:
                    let author = TextUtil.cleanTitle(TextDecoder.decode(Data(payload), mobileEncoding: textEncoding))
                    if !author.isEmpty, !exthAuthors.contains(author) { exthAuthors.append(author) }
                case 503:
                    let title = TextUtil.cleanTitle(TextDecoder.decode(Data(payload), mobileEncoding: textEncoding))
                    if !title.isEmpty { exthTitle = title }
                default:
                    break
                }
                p += length
                recordsRead += 1
            }
        }

        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        let rawFullName = (fullNameOffset >= 0 && fullNameLength > 0 &&
                           fullNameOffset + fullNameLength <= record0.count)
            ? TextDecoder.decode(Data(record0[fullNameOffset..<(fullNameOffset + fullNameLength)]), mobileEncoding: textEncoding)
            : ""
        let pdbNameRaw = Array(bytes[0..<min(32, bytes.count)]).prefix { $0 != 0 }
        let pdbName = TextDecoder.decode(Data(pdbNameRaw), mobileEncoding: textEncoding)
        let titleCandidates = [exthTitle ?? "", TextUtil.cleanTitle(rawFullName), TextUtil.cleanTitle(pdbName), fileTitle]
        let title = titleCandidates.first(where: { !$0.isEmpty }) ?? "未命名书稿"
        let author = exthAuthors.isEmpty ? "佚名" : exthAuthors.joined(separator: "、")

        // Text records start at record 1 in the Palm database. A sane header
        // value is honoured when present; otherwise fall back to 1.
        var firstTextRecord = 1
        if firstContentRecordHeader >= 1, firstContentRecordHeader < numRecords,
           firstContentRecordHeader + textRecordCount <= numRecords {
            firstTextRecord = firstContentRecordHeader
        }
        guard firstTextRecord + textRecordCount <= numRecords else {
            throw BookError.corrupted("这个 \(formatHint) 文件的正文记录数量与文件不符。")
        }

        let rawText = try extractText(
            bytes: bytes,
            offsets: offsets,
            firstRecord: firstTextRecord,
            recordCount: textRecordCount,
            compression: compression,
            textLength: textLength,
            extraDataFlags: extraDataFlags
        )
        var html = TextDecoder.decode(Data(rawText), mobileEncoding: textEncoding)
        html = html.replacingOccurrences(of: "\u{FEFF}", with: "")

        let hasMarkup = html.range(of: #"<\s*(?:html|body|p|div|h[1-6]|br|mbp:pagebreak|span)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let drafts: [SectionDraft]
        if hasMarkup {
            // Older Mobipocket books (and many KindleGen MOBI6 files) express
            // chapter titles only as centered <p><font size="7">…</font></p>,
            // never as <h1>-<h6>. Promote those paragraphs to real headings so
            // the table of contents and chapter pagination work.
            let prepared = promoteLegacyFontHeadings(in: html)
            let parsed = HTMLBlockParser.parse(prepared)
            guard !parsed.blocks.isEmpty else {
                throw BookError.empty("这本 \(formatHint) 书里没有找到可以阅读的文字。")
            }
            drafts = BookAssembler.groupDrafts(blocks: parsed.blocks, fallbackTitle: title)
        } else {
            let plain = try PlainTextParser.parse(text: html, fileName: fileName)
            guard !plain.sections.isEmpty else {
                throw BookError.empty("这本 \(formatHint) 书里没有找到可以阅读的文字。")
            }
            drafts = plain.sections.map { SectionDraft(explicitTitle: $0.title, fallbackTitle: title, blocks: $0.blocks) }
        }
        guard !drafts.isEmpty else {
            throw BookError.empty("这本 \(formatHint) 书里没有找到可以阅读的文字。")
        }

        let book = BookAssembler.finalize(
            title: title,
            author: author,
            format: formatHint,
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        _ = mobiType
        _ = fileVersion
        return book
    }

    static func promoteLegacyFontHeadings(in html: String) -> String {
        guard html.range(of: "font", options: .caseInsensitive) != nil else { return html }
        let pattern = #"(?is)<p\b[^>]*>\s*((?:<font\b[^>]*\bsize\s*=\s*["']?(?:[6-9]|\+[234])["']?[^>]*>.*?</font\s*>\s*(?:<br\s*/?>\s*)*)+)</p\s*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return html }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return html }
        let result = NSMutableString(string: html)
        for match in matches.reversed() {
            guard match.numberOfRanges > 1 else { continue }
            let inner = ns.substring(with: match.range(at: 1))
            var text = inner
            if let br = try? NSRegularExpression(pattern: #"(?is)<br\s*/?>"#) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = br.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
            }
            text = text.replacingOccurrences(of: #"(?is)<[^>]+>"#, with: " ", options: .regularExpression)
            text = TextUtil.cleanTitle(text.replacingOccurrences(of: TextUtil.softBreak, with: " "))
            guard !text.isEmpty, text.count <= 90 else { continue }
            result.replaceCharacters(in: match.range, with: "<h2>\(text)</h2>")
        }
        return result as String
    }

    // MARK: - Text record handling

    private static func extractText(
        bytes: [UInt8],
        offsets: [Int],
        firstRecord: Int,
        recordCount: Int,
        compression: Int,
        textLength: Int,
        extraDataFlags: UInt32
    ) throws -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(min(textLength, 64 * 1024 * 1024))
        for i in 0..<recordCount {
            let recordIndex = firstRecord + i
            guard recordIndex + 1 < offsets.count else { break }
            let start = offsets[recordIndex]
            let end = offsets[recordIndex + 1]
            guard start >= 0, end >= start, end <= bytes.count else { break }
            var record = Array(bytes[start..<end])
            if extraDataFlags != 0 {
                record = stripTrailingEntries(record, flags: extraDataFlags)
            }
            if compression == 2 {
                record = palmDocDecompress(record)
            }
            result.append(contentsOf: record)
            if result.count >= textLength { break }
        }
        guard !result.isEmpty else {
            throw BookError.corrupted("MOBI 文件的正文记录为空或已损坏。")
        }
        if result.count > textLength {
            result.removeLast(result.count - textLength)
        }
        return result
    }

    /// MOBI versions 5+ may append trailing entries after each compressed
    /// text record. Bits 1... of the extra-data flags select backward
    /// variable-width length entries (indexing data). Bit 0 adds a final
    /// multibyte overlap entry whose low two bits encode its size minus one.
    /// Both kinds must be removed before PalmDOC decompression; stripping a
    /// fixed number of bytes corrupts the last UTF-8 character in a record.
    static func stripTrailingEntries(_ record: [UInt8], flags: UInt32) -> [UInt8] {
        var out = record
        var bitFlags = flags >> 1
        while bitFlags != 0 {
            if bitFlags & 1 != 0 {
                guard !out.isEmpty else { return [] }
                var p = out.count
                var value = 0
                var bitPosition = 0
                var consumed = 0
                while p > 0 {
                    p -= 1
                    let byte = Int(out[p])
                    value |= (byte & 0x7F) << bitPosition
                    bitPosition += 7
                    consumed += 1
                    if byte & 0x80 != 0 || bitPosition >= 28 { break }
                }
                // The encoded size includes its own size prefix bytes.
                let removeCount = value > 0 ? value : consumed
                if removeCount > out.count { return [] }
                out.removeLast(removeCount)
            }
            bitFlags >>= 1
        }
        if flags & 1 != 0, let last = out.last {
            let size = Int(last & 0x03) + 1
            if size > out.count { return [] }
            out.removeLast(size)
        }
        return out
    }

    /// PalmDOC's LZ77 variant. This is also used for uncompressed-text AZW3
    /// containers, which almost universally select compression type 2.
    static func palmDocDecompress(_ input: [UInt8]) -> [UInt8] {
        guard !input.isEmpty else { return [] }
        var output: [UInt8] = []
        output.reserveCapacity(max(4096, input.count * 2))
        var i = 0
        while i < input.count {
            let c = input[i]
            i += 1
            switch c {
            case 0x00:
                output.append(0)
            case 0x01...0x08:
                let count = Int(c)
                let available = min(count, input.count - i)
                if available > 0 {
                    output.append(contentsOf: input[i..<(i + available)])
                    i += available
                }
            case 0x09...0x7F:
                output.append(c)
            case 0x80...0xBF:
                guard i < input.count else { break }
                let next = input[i]
                i += 1
                let pair = (Int(c) << 8) | Int(next)
                let distance = (pair >> 3) & 0x07FF
                let length = (pair & 0x07) + 3
                if distance > 0, distance <= output.count {
                    let start = output.count - distance
                    for k in 0..<length {
                        output.append(output[start + k])
                    }
                }
            default: // 0xC0...0xFF
                output.append(0x20)
                output.append(c ^ 0x80)
            }
        }
        return output
    }

    // MARK: - Byte helpers

    private static func be16(_ b: [UInt8], _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= b.count else { return 0 }
        return (UInt16(b[offset]) << 8) | UInt16(b[offset + 1])
    }

    private static func be32(_ b: [UInt8], _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= b.count else { return 0 }
        return (UInt32(b[offset]) << 24) | (UInt32(b[offset + 1]) << 16)
            | (UInt32(b[offset + 2]) << 8) | UInt32(b[offset + 3])
    }

    private static func u32(_ b: [UInt8], _ offset: Int) -> UInt32 { be32(b, offset) }

    private static func ascii(_ b: [UInt8], _ offset: Int, _ count: Int) -> String {
        guard offset >= 0, count > 0, offset + count <= b.count else { return "" }
        return String(bytes: b[offset..<(offset + count)], encoding: .ascii) ?? ""
    }
}
