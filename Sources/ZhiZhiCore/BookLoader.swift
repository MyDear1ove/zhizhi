import Foundation

public enum BookFormat: String, Sendable {
    case plainText = "TXT"
    case markdown = "Markdown"
    case html = "HTML"
    case epub = "EPUB"
    case mobi = "MOBI"
    case azw3 = "AZW3"
    case azw = "AZW"
    case prc = "PRC"
    case fb2 = "FB2"
    case rtf = "RTF"
    case pdf = "PDF"
    case docx = "DOCX"

    public static func detect(fileExtension raw: String) -> BookFormat? {
        switch raw.lowercased() {
        case "txt", "text": return .plainText
        case "md", "markdown", "mdown", "mkd": return .markdown
        case "html", "htm", "xhtml": return .html
        case "epub": return .epub
        case "mobi": return .mobi
        case "azw3": return .azw3
        case "azw": return .azw
        case "prc": return .prc
        case "fb2": return .fb2
        case "rtf": return .rtf
        case "pdf": return .pdf
        case "docx": return .docx
        default: return nil
        }
    }
}

public enum BookLoader {
    /// Extensions shown in the file picker and drop zone.
    public static let supportedExtensions: [String] = [
        "txt", "text", "md", "markdown", "mdown", "mkd",
        "epub", "mobi", "azw3", "azw", "prc",
        "pdf", "fb2", "html", "htm", "xhtml", "rtf", "docx",
    ]

    public static func load(url: URL) throws -> EBook {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BookError.unreadable("读不到「\(url.lastPathComponent)」。请确认文件还在原来的位置，并且你有读取它的权限。")
        }
        return try load(data: data, fileName: url.lastPathComponent)
    }

    public static func load(data: Data, fileName: String) throws -> EBook {
        let ext = (fileName as NSString).pathExtension.lowercased()
        guard let format = BookFormat.detect(fileExtension: ext) else {
            throw BookError.unsupported(ext.isEmpty ? "这种" : ".\(ext.uppercased())")
        }
        guard !data.isEmpty else {
            throw BookError.empty("「\(fileName)」是空文件，里面没有文字。")
        }

        let ebook: EBook
        switch format {
        case .plainText:
            ebook = try PlainTextParser.parse(data: data, fileName: fileName)
        case .markdown:
            ebook = try MarkdownParser.parse(data: data, fileName: fileName)
        case .html:
            ebook = try HTMLFileParser.parse(data: data, fileName: fileName)
        case .epub:
            ebook = try EPUBParser.parse(data: data, fileName: fileName)
        case .mobi, .azw3, .azw, .prc:
            ebook = try MOBIParser.parse(data: data, fileName: fileName, formatHint: format.rawValue)
        case .fb2:
            ebook = try FB2Parser.parse(data: data, fileName: fileName)
        case .rtf:
            ebook = try RTFParser.parse(data: data, fileName: fileName)
        case .pdf:
            ebook = try PDFParser.parse(data: data, fileName: fileName)
        case .docx:
            ebook = try DOCXParser.parse(data: data, fileName: fileName)
        }

        guard ebook.sections.contains(where: { !$0.blocks.isEmpty || !$0.title.isEmpty }) else {
            throw BookError.empty("「\(fileName)」里没有找到可以阅读的正文。")
        }
        return ebook
    }
}
