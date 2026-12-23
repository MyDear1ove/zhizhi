import Foundation

public enum EPUBParser {
    private struct ManifestItem {
        let id: String
        let href: String
        let mediaType: String
        let properties: String
        let path: String
    }

    public static func parse(data: Data, fileName: String) throws -> EBook {
        let archive: ZipArchive
        do {
            archive = try ZipArchive(data: data)
        } catch {
            throw BookError.corrupted("这本 EPUB 无法作为压缩包打开，文件可能已损坏。")
        }

        let opfPath = try findOPFPath(in: archive)
        let opfData: Data
        do {
            opfData = try archive.data(for: opfPath)
        } catch ZipError.encrypted {
            throw BookError.encrypted("这本 EPUB 的内容带有加密保护，吱吱无法直接打开它。")
        } catch {
            throw BookError.corrupted("这本 EPUB 缺少书籍信息文件（OPF），无法打开。")
        }
        guard let package = XMLTreeParser.parse(data: opfData) else {
            throw BookError.corrupted("这本 EPUB 的书籍信息文件无法解析，文件可能已损坏。")
        }

        // Metadata.
        let metadata = package.firstDescendant(named: "metadata")
        let rawTitle = metadata?.descendants(named: "title").first?.readableText ?? ""
        let creators = (metadata?.descendants(named: "creator") ?? [])
            .map { TextUtil.cleanTitle($0.readableText) }
            .filter { !$0.isEmpty }
        var uniqueCreators: [String] = []
        for creator in creators where !uniqueCreators.contains(creator) {
            uniqueCreators.append(creator)
        }

        // Manifest, keyed by item id.
        guard let manifestNode = package.firstDescendant(named: "manifest") else {
            throw BookError.corrupted("这本 EPUB 缺少目录清单，无法打开。")
        }
        let opfDir = directory(of: opfPath)
        var manifest: [String: ManifestItem] = [:]
        for item in manifestNode.children(named: "item") {
            guard let id = item.attr("id"), let href = item.attr("href") else { continue }
            let path = resolve(path: href, relativeTo: opfDir)
            manifest[id] = ManifestItem(
                id: id,
                href: href,
                mediaType: (item.attr("media-type") ?? "").lowercased(),
                properties: (item.attr("properties") ?? "").lowercased(),
                path: path
            )
        }

        let navLabels = extractNavigationLabels(archive: archive, manifest: manifest)

        // Spine in reading order.
        guard let spine = package.firstDescendant(named: "spine") else {
            throw BookError.corrupted("这本 EPUB 缺少正文阅读顺序，无法打开。")
        }
        var drafts: [SectionDraft] = []
        var chapterCounter = 0

        for itemRef in spine.children(named: "itemref") {
            if (itemRef.attr("linear") ?? "yes").lowercased() == "no" { continue }
            guard let idref = itemRef.attr("idref"), let item = manifest[idref] else { continue }
            // Navigation documents are not story text.
            if item.properties.split(separator: " ").contains("nav") { continue }
            if !item.mediaType.isEmpty,
               !item.mediaType.contains("html"),
               !item.mediaType.contains("xml") {
                continue
            }
            let docData: Data
            do {
                docData = try archive.data(for: item.path)
            } catch ZipError.entryNotFound {
                continue
            } catch ZipError.encrypted {
                throw BookError.encrypted("这本 EPUB 的正文带有 DRM 加密，吱吱无法直接打开它。")
            } catch {
                continue
            }
            guard let html = decodeMarkup(docData) else { continue }
            let parsed = HTMLBlockParser.parse(html)
            guard !parsed.blocks.isEmpty else { continue }
            chapterCounter += 1
            let parsedTitle = parsed.title.map(TextUtil.cleanTitle) ?? ""
            let navTitle = navLabels[item.path] ?? navLabels[item.href] ?? ""
            let fallback = !navTitle.isEmpty ? navTitle : (!parsedTitle.isEmpty ? parsedTitle : "第 \(chapterCounter) 节")
            let docDrafts = BookAssembler.groupDrafts(blocks: parsed.blocks, fallbackTitle: fallback)
            drafts.append(contentsOf: docDrafts)
        }

        guard !drafts.isEmpty else {
            throw BookError.empty("这本 EPUB 里没有找到可以阅读的文字。")
        }

        let fileTitle = TextUtil.cleanFileNameTitle(fileName)
        let title = TextUtil.cleanTitle(rawTitle)
        let book = BookAssembler.finalize(
            title: title.isEmpty ? fileTitle : title,
            author: uniqueCreators.isEmpty ? "佚名" : uniqueCreators.joined(separator: "、"),
            format: "EPUB",
            drafts: drafts,
            bookTitleForFallback: fileTitle
        )
        guard !book.sections.isEmpty else {
            throw BookError.empty("这本 EPUB 里没有找到可以阅读的文字。")
        }
        return book
    }

    // MARK: - Container / paths

    private static func findOPFPath(in archive: ZipArchive) throws -> String {
        if let containerData = try? archive.data(for: "META-INF/container.xml"),
           let container = XMLTreeParser.parse(data: containerData),
           let rootfile = container.descendants(named: "rootfile").first,
           let fullPath = rootfile.attr("full-path"), !fullPath.isEmpty {
            return normalizeArchivePath(fullPath)
        }
        if let fallback = archive.names.first(where: { $0.lowercased().hasSuffix(".opf") }) {
            return normalizeArchivePath(fallback)
        }
        throw BookError.corrupted("这本 EPUB 缺少 META-INF/container.xml，无法定位书籍内容。")
    }

    private static func normalizeArchivePath(_ path: String) -> String {
        resolve(path: path, relativeTo: "")
    }

    private static func directory(of path: String) -> String {
        let parts = normalizeArchivePath(path).split(separator: "/")
        guard parts.count > 1 else { return "" }
        return parts.dropLast().joined(separator: "/")
    }

    private static func resolve(path rawPath: String, relativeTo baseDir: String) -> String {
        var href = rawPath.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? rawPath
        if let q = href.firstIndex(of: "?") { href = String(href[..<q]) }
        href = href.replacingOccurrences(of: "\\", with: "/")
        let decoded = href.removingPercentEncoding ?? href
        var parts: [String] = []
        if !decoded.hasPrefix("/") {
            parts = baseDir.split(separator: "/").map(String.init)
        }
        for component in decoded.split(separator: "/", omittingEmptySubsequences: true) {
            let c = String(component)
            if c == "." || c.isEmpty { continue }
            if c == ".." {
                if !parts.isEmpty { parts.removeLast() }
            } else {
                parts.append(c)
            }
        }
        return parts.joined(separator: "/")
    }

    private static func decodeMarkup(_ data: Data) -> String? {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8.replacingOccurrences(of: "\u{FEFF}", with: "")
        }
        let text = TextDecoder.decode(data)
        return text.isEmpty ? nil : text
    }

    // MARK: - Navigation labels (EPUB3 nav / EPUB2 NCX)

    private static func extractNavigationLabels(archive: ZipArchive, manifest: [String: ManifestItem]) -> [String: String] {
        var labels: [String: String] = [:]

        func addLink(href: String, label: String, relativeTo baseDir: String) {
            let cleaned = TextUtil.cleanTitle(label)
            guard !cleaned.isEmpty else { return }
            let path = resolve(path: href, relativeTo: baseDir)
            if labels[path] == nil { labels[path] = cleaned }
        }

        // EPUB 3 navigation document.
        for item in manifest.values where item.properties.split(separator: " ").contains("nav") {
            guard let data = try? archive.data(for: item.path),
                  let root = XMLTreeParser.parse(data: data) else { continue }
            let navNodes = root.descendants(named: "nav")
            let tocNav = navNodes.first(where: { (($0.attr("type") ?? "").lowercased().contains("toc")) }) ?? navNodes.first
            guard let nav = tocNav else { continue }
            let base = directory(of: item.path)
            for link in nav.descendants(named: "a") {
                guard let href = link.attr("href") else { continue }
                addLink(href: href, label: link.readableText, relativeTo: base)
            }
        }

        // EPUB 2 NCX.
        for item in manifest.values where item.mediaType == "application/x-dtbncx+xml" || item.path.lowercased().hasSuffix(".ncx") {
            guard let data = try? archive.data(for: item.path),
                  let root = XMLTreeParser.parse(data: data) else { continue }
            let base = directory(of: item.path)
            for point in root.descendants(named: "navpoint") {
                guard let content = point.children(named: "content").first,
                      let src = content.attr("src") else { continue }
                let label = point.children(named: "navlabel").first?.readableText ?? ""
                addLink(href: src, label: label, relativeTo: base)
            }
        }
        return labels
    }
}
