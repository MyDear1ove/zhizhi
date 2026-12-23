import Foundation

public enum DOCXParser {
    public static func parse(data: Data, fileName: String) throws -> EBook {
        let archive: ZipArchive
        do {
            archive = try ZipArchive(data: data)
        } catch {
            throw BookError.corrupted("这本 DOCX 无法打开。它可能已损坏，或带有密码保护。")
        }

        let documentData: Data
        do {
            documentData = try archive.data(for: "word/document.xml")
        } catch ZipError.encrypted {
            throw BookError.encrypted("这本 DOCX 带有密码保护，吱吱无法直接打开它。")
        } catch {
            throw BookError.corrupted("这个 DOCX 里缺少正文文件（word/document.xml）。")
        }

        let collector = DOCXDocumentCollector()
        let xmlParser = XMLParser(data: documentData)
        xmlParser.delegate = collector
        xmlParser.shouldProcessNamespaces = false
        xmlParser.shouldResolveExternalEntities = false
        guard xmlParser.parse() else {
            throw BookError.corrupted("这个 DOCX 的正文无法解析，文件可能已损坏。")
        }
        let blocks = collector.blocks
        guard !blocks.isEmpty else {
            throw BookError.empty("这个 DOCX 里没有找到可以阅读的文字。")
        }

        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        var metaTitle: String?
        var metaAuthor: String?
        if let coreData = try? archive.data(for: "docProps/core.xml"),
           let core = XMLTreeParser.parse(data: coreData) {
            metaTitle = TextUtil.cleanTitle(core.firstDescendant(named: "title")?.readableText ?? "")
            metaAuthor = TextUtil.cleanTitle(core.firstDescendant(named: "creator")?.readableText ?? "")
        }

        let drafts = BookAssembler.groupDrafts(blocks: blocks, fallbackTitle: fileTitle)
        let book = BookAssembler.finalize(
            title: (metaTitle?.isEmpty == false ? metaTitle! : fileTitle),
            author: (metaAuthor?.isEmpty == false ? metaAuthor! : "佚名"),
            format: "DOCX",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty else {
            throw BookError.empty("这个 DOCX 里没有找到可以阅读的文字。")
        }
        return book
    }
}

private final class DOCXDocumentCollector: NSObject, XMLParserDelegate {
    private struct Paragraph {
        var style: String = ""
        var outlineLevel: Int?
        var text: String = ""
    }

    private var stack: [Paragraph] = []
    private var inText = false
    private var inInstructionText = false
    var blocks: [BookBlock] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = localName(elementName)
        switch name {
        case "p":
            stack.append(Paragraph())
        case "pStyle":
            if !stack.isEmpty, let value = attribute(attributeDict, "val") {
                stack[stack.count - 1].style = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        case "outlineLvl":
            if !stack.isEmpty, let value = attribute(attributeDict, "val"), let level = Int(value) {
                stack[stack.count - 1].outlineLevel = level
            }
        case "t":
            if !stack.isEmpty, !inInstructionText { inText = true }
        case "instrText":
            inInstructionText = true
        case "tab":
            if !stack.isEmpty { stack[stack.count - 1].text += "\t" }
        case "br", "cr":
            if !stack.isEmpty {
                let type = (attribute(attributeDict, "type") ?? "").lowercased()
                if type == "page" || type == "column" {
                    // A page break becomes a visible blank soft line within the text
                    // flow rather than cutting the chapter into an empty page.
                    stack[stack.count - 1].text += "\n\n"
                } else {
                    stack[stack.count - 1].text += "\n"
                }
            }
        case "noBreakHyphen":
            if !stack.isEmpty { stack[stack.count - 1].text += "-" }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inText, !stack.isEmpty else { return }
        stack[stack.count - 1].text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard inText, !stack.isEmpty, let s = String(data: CDATABlock, encoding: .utf8) else { return }
        stack[stack.count - 1].text += s
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = localName(elementName)
        switch name {
        case "t":
            inText = false
        case "instrText":
            inInstructionText = false
        case "p":
            guard let paragraph = stack.popLast() else { return }
            appendParagraph(paragraph)
        default:
            break
        }
    }

    private func appendParagraph(_ paragraph: Paragraph) {
        let kind = classify(paragraph)
        let cleaned = TextUtil.cleanInline(paragraph.text)
        guard !cleaned.isEmpty else { return }
        if kind == .h1 || kind == .h2 || kind == .h3 {
            let title = TextUtil.normalizeWhitespace(cleaned.replacingOccurrences(of: TextUtil.softBreak, with: " "))
            guard !title.isEmpty else { return }
            blocks.append(BookBlock(kind: kind, text: title))
        } else {
            blocks.append(BookBlock(kind: kind, text: cleaned))
        }
    }

    private func classify(_ paragraph: Paragraph) -> BlockKind {
        let style = paragraph.style.lowercased().replacingOccurrences(of: " ", with: "")
        if style == "title" || style == "标题" || style == "heading1" || style == "标题1" || style == "1" {
            return .h1
        }
        if style == "subtitle" || style == "副标题" {
            return .h3
        }
        if style == "heading2" || style == "标题2" || style == "2" {
            return .h2
        }
        if style.hasPrefix("heading3") || style.hasPrefix("heading4") || style.hasPrefix("heading5") ||
            style.hasPrefix("heading6") || style.hasPrefix("heading7") || style.hasPrefix("heading8") ||
            style.hasPrefix("heading9") || style == "标题3" || style == "标题4" || style == "3" || style == "4" {
            return .h3
        }
        if style.contains("quote") || style.contains("引用") || style.contains("blocktext") {
            return .quote
        }
        if let level = paragraph.outlineLevel {
            switch level {
            case 0: return .h1
            case 1: return .h2
            case 2...8: return .h3
            default: break
            }
        }
        return .body
    }

    private func localName(_ qualified: String) -> String {
        qualified.split(separator: ":").last.map(String.init) ?? qualified
    }

    private func attribute(_ attrs: [String: String], _ name: String) -> String? {
        if let direct = attrs[name] { return direct }
        let wanted = name.lowercased()
        if let exact = attrs.first(where: { $0.key.lowercased() == wanted })?.value { return exact }
        return attrs.first(where: {
            ($0.key.split(separator: ":").last.map(String.init)?.lowercased() ?? "") == wanted
        })?.value
    }
}
