import Foundation

public enum HTMLFileParser {
    public static func parse(data: Data, fileName: String) throws -> EBook {
        var html = TextDecoder.decode(data)
        html = html.replacingOccurrences(of: "\u{FEFF}", with: "")
        let parsed = HTMLBlockParser.parse(html)
        guard !parsed.blocks.isEmpty else {
            throw BookError.empty("这个网页文件里没有找到可以阅读的文字。")
        }
        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        let parsedTitle = parsed.title.map(TextUtil.cleanTitle) ?? ""
        let title = parsedTitle.isEmpty ? fileTitle : parsedTitle
        let drafts = BookAssembler.groupDrafts(blocks: parsed.blocks, fallbackTitle: fileTitle)
        let book = BookAssembler.finalize(
            title: title,
            author: "佚名",
            format: "HTML",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty else {
            throw BookError.empty("这个网页文件里没有找到可以阅读的正文。")
        }
        return book
    }
}

public enum FB2Parser {
    public static func parse(data: Data, fileName: String) throws -> EBook {
        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        let decoded = TextDecoder.decode(data).replacingOccurrences(of: "\u{FEFF}", with: "")
        guard !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BookError.empty("这个 FB2 文件是空的。")
        }

        // Metadata: XMLParser uses the encoding declared in the XML header.
        // The description comes before embedded base64 binaries in FB2. Stop
        // parsing as soon as the metadata closes so large illustrated books
        // do not build a DOM for their images.
        let tree = XMLTreeParser.parse(data: data, stopAfterClosing: "description")
        var rawTitle = ""
        var authors: [String] = []
        if let root = tree {
            let titleInfo = root.firstDescendant(named: "title-info")
            rawTitle = titleInfo?.children(named: "book-title").first?.readableText ?? ""
            if rawTitle.isEmpty {
                rawTitle = root.firstDescendant(named: "book-title")?.readableText ?? ""
            }
            let authorNodes = titleInfo?.children(named: "author") ?? root.descendants(named: "author")
            for author in authorNodes {
                let parts = ["first-name", "middle-name", "last-name"]
                    .compactMap { author.children(named: $0).first?.readableText }
                    .map { TextUtil.cleanTitle($0) }
                    .filter { !$0.isEmpty }
                var name = parts.joined(separator: " ")
                if name.isEmpty {
                    name = TextUtil.cleanTitle(author.children(named: "nickname").first?.readableText ?? "")
                }
                if !name.isEmpty, !authors.contains(name) { authors.append(name) }
            }
        }
        let title = TextUtil.cleanTitle(rawTitle).isEmpty ? fileTitle : TextUtil.cleanTitle(rawTitle)
        let author = authors.isEmpty ? "佚名" : authors.joined(separator: "、")

        // The story lives in the first <body> (skip notes and description).
        let bodyHTML: String
        if let body = firstBodyXML(decoded) {
            bodyHTML = body
        } else {
            var stripped = decoded
            for pattern in [
                #"(?is)<description\b[^>]*>.*?</description\s*>"#,
                #"(?is)<binary\b[^>]*>.*?</binary\s*>"#,
                #"(?is)<!--.*?-->"#,
                #"(?is)<\?.*?\?>"#,
                #"(?is)<!DOCTYPE[^>]*>"#,
            ] {
                stripped = stripped.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            }
            bodyHTML = stripped
        }

        let parser = HTMLBlockParser(
            tagMap: [
                "title": .h1,
                "subtitle": .h3,
                "cite": .quote,
                "epigraph": .quote,
            ],
            skipTags: ["empty-line", "binary", "description"]
        )
        let parsed = parser.parseDocument(bodyHTML)
        guard !parsed.blocks.isEmpty else {
            throw BookError.empty("这本 FB2 里没有找到可以阅读的正文。")
        }
        // Join adjacent heading blocks (multi-line FB2 titles) before grouping.
        var merged: [BookBlock] = []
        for block in parsed.blocks {
            if let last = merged.last, last.kind == block.kind,
               block.kind == .h1 || block.kind == .h2 || block.kind == .h3 {
                let joined = TextUtil.collapseWhitespace(last.text + " " + block.text)
                merged[merged.count - 1] = BookBlock(kind: block.kind, text: joined)
            } else {
                merged.append(block)
            }
        }
        let drafts = BookAssembler.groupDrafts(blocks: merged, fallbackTitle: title)
        let book = BookAssembler.finalize(
            title: title,
            author: author,
            format: "FB2",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty else {
            throw BookError.empty("这本 FB2 里没有找到可以阅读的正文。")
        }
        return book
    }

    private static func firstBodyXML(_ xml: String) -> String? {
        let pattern = #"(?is)<(?:[A-Za-z_][\w.-]*:)?body\b[^>]*>(.*?)</(?:[A-Za-z_][\w.-]*:)?body\s*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = xml as NSString
        guard let match = regex.firstMatch(in: xml, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }
}
