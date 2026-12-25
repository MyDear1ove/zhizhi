import Foundation
import AppKit
@testable import ZhiZhiCore

final class ReaderTests {
    private func fixtureURL(_ name: String, _ ext: String) throws -> URL {
        let url = fixtureDirectory.appendingPathComponent("\(name).\(ext)")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw TestFailure(message: "missing fixture \(name).\(ext) at \(url.path)")
        }
        return url
    }

    private func loadFixture(_ name: String, _ ext: String) throws -> EBook {
        try BookLoader.load(url: try fixtureURL(name, ext))
    }

    private func expectLoadError<T>(
        _ expression: @autoclosure () throws -> T,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ match: (BookError) -> Bool
    ) {
        do {
            _ = try expression()
            fail("expected a BookError", file: file, line: line)
        } catch let error as BookError {
            testAssertions += 1
            if !match(error) {
                recordFailure("unexpected BookError: \(error)", file: file, line: line)
            }
        } catch {
            fail("expected BookError, got \(error)", file: file, line: line)
        }
    }

    // MARK: TXT

    func testTXTUTF8MetadataChaptersAndWrappedLines() throws {
        let book = try loadFixture("sample_zh", "txt")
        expectEqual(book.title, "雨停之前")
        expectEqual(book.author, "林见鹿")
        expectEqual(book.format, "TXT")
        expectEqual(book.sections.count, 5)
        expectEqual(book.sections.first?.title, "第一章 旧书店")
        expectTrue(book.sections[0].showsTitle)
        expectTrue(book.sections[0].inTOC)
        expectTrue(book.plainText.contains("留白旧书店"))
        expectTrue(book.plainText.contains("最后几滴雨落在青石板上"))
        expectFalse(book.plainText.contains("作者：林见鹿"))
        let wrapped = try PlainTextParser.parse(
            text: "书名：测试之书\n作者：某甲\n\n第一章 开端\n这一句在下一行\n继续写完。\n下一段开始了。\n",
            fileName: "x.txt"
        )
        expectEqual(wrapped.title, "测试之书")
        expectEqual(wrapped.author, "某甲")
        expectTrue(wrapped.plainText.contains("这一句在下一行继续写完。"))
    }

    func testTXTEncodingDetection() throws {
        let utf8 = try loadFixture("sample_zh", "txt")
        for ext in ["sample_gb18030", "sample_utf16"] {
            let book = try loadFixture(ext, "txt")
            expectEqual(book.title, utf8.title, ext)
            expectEqual(book.author, utf8.author, ext)
            expectEqual(book.sections.map(\.title), utf8.sections.map(\.title), ext)
            expectEqual(book.plainText, utf8.plainText, ext)
        }
    }

    func testTXTWithoutHeadingsIsChunkedWithUsefulTOC() throws {
        let sentence = "春水初生，春林初盛。"
        let paragraph = String(repeating: sentence, count: 140) + "。"
        let text = (0..<8).map { _ in paragraph }.joined(separator: "\n")
        let book = try PlainTextParser.parse(text: text, fileName: "无章节长文.txt")
        expectEqual(book.title, "无章节长文")
        expectGreaterThan(book.sections.count, 1)
        expectTrue(book.sections.allSatisfy { $0.inTOC && !$0.showsTitle })
        expectTrue(book.sections[0].title.contains("一"))
        let stripped = book.plainText.replacingOccurrences(of: "\n", with: "")
        expectEqual(stripped.count, text.replacingOccurrences(of: "\n", with: "").count)
    }

    func testEmptyAndUnsupportedFiles() throws {
        expectLoadError(try BookLoader.load(data: Data(" \n ".utf8), fileName: "empty.txt")) { error in
            if case .empty = error { return true }
            return false
        }
        let unsupported = try fixtureURL("unsupported", "kfx")
        expectLoadError(try BookLoader.load(url: unsupported)) { error in
            if case .unsupported(let name) = error { return name.contains("KFX") }
            return false
        }
    }

    func testHTMLBlockParser() {
        let html = """
        <html><head><title>测试 &amp; 标题</title><style>.x{color:red}</style>
        <script>var x = "<p>bad</p>";</script></head>
        <body><div>开头<span>连在一起</span>的文字<div><p>第二&nbsp;段&mdash;继续&#x4E2D;&#25991;</p></div>
        <blockquote><p>引用一句。</p></blockquote><p>第一行<br/>第二行</p>
        <hr/><ul><li>条目一</li><li>条目二</li></ul><!-- 注释 --></div></body></html>
        """
        let parsed = HTMLBlockParser.parse(html)
        expectEqual(parsed.title, "测试 & 标题")
        let texts = parsed.blocks.map(\.text)
        expectTrue(texts.contains("开头连在一起的文字"))
        expectTrue(texts.contains("第二段—继续中文"))
        expectTrue(parsed.blocks.contains(where: { $0.kind == .quote && $0.text == "引用一句。" }))
        expectTrue(texts.contains("第一行\u{2028}第二行"))
        expectEqual(parsed.blocks.filter { $0.kind == .separator }.count, 1)
        expectTrue(parsed.blocks.contains(where: { $0.kind == .body && $0.text == "条目一" }))
        expectFalse(texts.joined().contains("bad"))
        expectFalse(texts.joined().contains("color:red"))
    }

    // MARK: EPUB and ZIP

    func testEPUBMetadataSpineDecodingAndNavigation() throws {
        let book = try loadFixture("sample", "epub")
        expectEqual(book.title, "山谷里的灯")
        expectEqual(book.author, "沈青禾")
        expectEqual(book.format, "EPUB")
        expectEqual(book.sections.count, 3)
        expectEqual(book.sections.map(\.title), ["第一章 山脚", "第二章 第一盏灯", "第三章 灯与归人"])
        expectTrue(book.sections.allSatisfy { $0.showsTitle && $0.inTOC })
        expectTrue(book.plainText.contains("学校里只有十二个学生"))
        expectTrue(book.plainText.contains("算上月亮，今晚有两盏灯"))
        expectTrue(book.plainText.contains("最远的那一盏，已经在每个人心里亮了"))
        expectFalse(book.plainText.contains("目录"))
        expectFalse(book.plainText.contains("font-family"))
    }

    func testZipEntriesAndCorruptEPUB() throws {
        let data = try Data(contentsOf: try fixtureURL("sample", "epub"))
        let zip = try ZipArchive(data: data)
        let mime = try zip.string(for: "mimetype").trimmingCharacters(in: .whitespacesAndNewlines)
        expectEqual(mime, "application/epub+zip")
        expectNotNil(zip.entry(named: "OEBPS/Text/Chapter 1.xhtml"))
        expectNotNil(zip.entry(named: "OEBPS/Text/Chapter%201.xhtml"))
        expectThrows(try zip.data(for: "no/such/file"))
        expectLoadError(try EPUBParser.parse(data: Data("not a zip".utf8), fileName: "broken.epub")) { error in
            if case .corrupted = error { return true }
            return false
        }
    }

    // MARK: MOBI / AZW3

    func testMOBIPalmDocAndTrailingEntry() throws {
        let book = try loadFixture("sample", "mobi")
        expectEqual(book.title, "灯塔与潮汐")
        expectEqual(book.author, "陆遥")
        expectEqual(book.format, "MOBI")
        expectEqual(book.sections.map(\.title), ["第一章 灯塔", "第二章 潮汐", "第三章 归港"])
        expectTrue(book.plainText.contains("守塔人把灯芯剪短了一截"))
        expectTrue(book.plainText.contains("像有人在黑板上慢慢画着圆"))
        expectTrue(book.plainText.contains("身后的雾，不知什么时候散开了。"))
    }

    func testAZW3TwoTrailingEntriesAndKF8Markup() throws {
        let book = try loadFixture("sample", "azw3")
        expectEqual(book.title, "苔痕")
        expectEqual(book.author, "顾南枝")
        expectEqual(book.format, "AZW3")
        expectEqual(book.sections.map(\.title), ["第一章 石阶", "第二章 木窗", "第三章 灯亮"])
        expectTrue(book.plainText.contains("石阶两旁生着薄薄的青苔"))
        expectTrue(book.plainText.contains("有些路走一次就记住了"))
    }

    func testMOBICP1252AndEncryptedErrors() throws {
        let book = try loadFixture("sample_cp1252", "mobi")
        expectEqual(book.title, "The Lantern Keeper")
        expectEqual(book.author, "M. A. Reed")
        expectTrue(book.plainText.contains("“A small light is enough,” he said"))
        expectLoadError(try loadFixture("sample_encrypted", "azw")) { error in
            if case .encrypted(let detail) = error { return detail.contains("DRM") }
            return false
        }
    }

    func testPalmDocPrimitives() {
        expectEqual(MOBIParser.palmDocDecompress([0x05, 0x00, 0x0A, 0x0B, 0x0C, 0x0D, 0x0A]), [0, 0x0A, 0x0B, 0x0C, 0x0D, 0x0A])
        expectEqual(MOBIParser.palmDocDecompress([0xC1]), [0x20, 0x41])
        expectEqual(MOBIParser.palmDocDecompress([0x41, 0x80, 0x0A]), Array(repeating: 0x41, count: 6))
        expectEqual(MOBIParser.palmDocDecompress(Array("Hello".utf8) + [0x80, 0x2A]), Array("HelloHello".utf8))
        expectEqual(MOBIParser.stripTrailingEntries([10, 20, 30, 0x80], flags: 1), [10, 20, 30])
        expectEqual(MOBIParser.stripTrailingEntries([10, 20, 30, 0x00, 0x81], flags: 3), [10, 20, 30])
    }

    // MARK: FB2 / HTML / Markdown

    func testFB2() throws {
        let book = try loadFixture("sample", "fb2")
        expectEqual(book.title, "白塔上的钟")
        expectEqual(book.author, "清和 顾")
        expectEqual(book.sections.map(\.title), ["白塔上的钟", "第一章 钟楼", "第二章 远行的人"])
        expectTrue(book.plainText.contains("钟声并不催促谁，它只是提醒人抬头。"))
        expectTrue(book.plainText.contains("等待不是站在原地不动，而是把该擦的铜擦亮"))
        expectTrue(book.plainText.contains("“等风来的时候，钟会自己开口。”"))
        expectTrue(book.plainText.contains("关于等待"))
        expectFalse(book.plainText.contains("这里是不应进入正文的注释"))
    }

    func testHTMLFile() throws {
        let book = try loadFixture("sample", "html")
        expectEqual(book.title, "风从海上来")
        expectEqual(book.author, "佚名")
        expectEqual(book.sections.map(\.title), ["风从海上来", "一、潮水留下的东西", "二、灯塔下的名字"])
        let text = book.plainText
        expectTrue(text.contains("“船今天会来吗？”阿澄问。"))
        expectTrue(text.contains("釉色发青的贝壳"))
        expectTrue(text.contains("海从不解释它带来了什么"))
        expectTrue(text.contains("傍晚的船"))
        expectTrue(text.contains("像一只刚刚学会飞的鸟"))
        expectTrue(text.contains("阿澄沿着防波堤跑起来"))
        expectFalse(text.contains("不应出现在正文里的脚本"))
        expectFalse(text.contains("display:none"))
        expectFalse(text.contains("这是注释"))
    }

    func testMarkdown() throws {
        let book = try loadFixture("sample", "md")
        expectEqual(book.title, "一盏慢灯")
        expectEqual(book.author, "周行")
        expectEqual(book.sections.map(\.title), ["一盏慢灯", "一、夜行", "二、三个旅人", "三、灯下"])
        let text = book.plainText
        expectTrue(text.contains("陈叔"))
        expectTrue(text.contains("笔记本"))
        expectFalse(text.contains("https://example.com"))
        expectFalse(text.contains("**"))
        expectFalse(text.contains("`"))
        expectTrue(text.contains("• 一个背着旧提琴的音乐家"))
        expectTrue(text.contains("“你们要去的地方，其实都在自己身上。”"))
        expectTrue(text.contains("灯还亮着。"))
        expectFalse(text.contains("title: 一盏慢灯"))
    }

    // MARK: RTF / DOCX / PDF

    func testRTF() throws {
        let book = try loadFixture("sample", "rtf")
        expectEqual(book.format, "RTF")
        expectEqual(book.title, "山茶花开的时候")
        expectEqual(book.author, "苏禾")
        expectEqual(book.sections.map(\.title), ["山茶花开的时候", "一、清晨", "二、花开", "三、后来"])
        expectTrue(book.plainText.contains("南方的冬天来得晚"))
        expectTrue(book.plainText.contains("急不得"))
    }

    func testDOCX() throws {
        let book = try loadFixture("sample", "docx")
        expectEqual(book.title, "纸上的河")
        expectEqual(book.author, "程野")
        expectEqual(book.format, "DOCX")
        expectEqual(book.sections.map(\.title), ["纸上的河", "一、地图上的水声", "二、钥匙", "三、下游"])
        expectTrue(book.plainText.contains("祖父留下的书桌有三只抽屉"))
        expectTrue(book.plainText.contains("“河会改道，写字的人也会老"))
        expectTrue(book.plainText.contains("如今我也开始写故事"))
    }

    func testPDFReflowAndChapters() throws {
        let url = try fixtureURL("sample", "pdf")
        let data = try Data(contentsOf: url)
        let book = try PDFParser.parse(data: data, fileName: "雨夜来客.pdf")
        expectEqual(book.title, "雨夜来客")
        expectEqual(book.author, "吱吱示例")
        expectEqual(book.format, "PDF")
        let text = book.plainText.replacingOccurrences(of: "\n", with: "")
        expectTrue(text.contains("雨从傍晚下起"))
        expectTrue(text.contains("赠给晚归的人"))
        expectTrue(text.contains("齿轮"))
        expectTrue(text.contains("父亲回家的声音"))
        expectTrue(book.sections.contains(where: { $0.title == "第一章 灯下" }))
        expectTrue(book.sections.contains(where: { $0.title == "第二章 清晨" }))
        expectFalse(book.plainText.contains("1 / 3"))
    }

    func testScannedPDFReportsNoText() throws {
        let url = try fixtureURL("sample_scanned", "pdf")
        expectLoadError(try BookLoader.load(url: url)) { error in
            if case .empty(let detail) = error { return detail.contains("扫描") || detail.contains("提取") }
            return false
        }
    }

    // MARK: Text rendering, pagination, search

    private func makePaginationBook() -> EBook {
        let sections = (0..<3).map { chapter in
            var blocks: [BookBlock] = []
            for p in 0..<7 {
                let sentence = "第\(chapter + 1)章第\(p + 1)段。山间的雾在清晨漫过石桥，卖茶的老人把木门一扇一扇打开，屋檐下的风铃轻轻响了两声。远处的渡船还没有来，岸边的柳枝垂进水里，画出一圈又一圈细小的涟漪。"
                blocks.append(BookBlock(kind: .body, text: sentence + String(repeating: "他把昨夜收到的信读了一遍，又小心地折好，放进胸前的口袋。", count: 3 + p)))
            }
            return BookSection(id: "s\(chapter)", title: "第\(chapter + 1)章 渡口", blocks: blocks, showsTitle: true, inTOC: true)
        }
        return EBook(title: "测试分页", author: "测试", format: "TXT", sections: sections)
    }

    func testPaginationPreservesEveryCharacter() throws {
        let book = makePaginationBook()
        let typography = Typography(theme: .paper, fontFamily: .songti, fontSize: 23, lineHeight: 1.8)
        let paginator = Paginator(book: book, typography: typography, width: 680, height: 704)
        let full = paginator.attributedString(forSection: 0)
        let pages = paginator.pageRanges(forSection: 0)
        expectGreaterThan(pages.count, 3, "Chapter should span several pages")
        var combined = ""
        var previousStart = -1
        for (index, page) in pages.enumerated() {
            expectGreaterThan(page.end, page.start)
            expectGreaterThan(page.start, previousStart)
            expectLessThanOrEqual(page.end, full.length)
            previousStart = page.start
            let string = try unwrap(paginator.pageAttributedString(section: 0, page: index))
            let ns = string.string as NSString
            if ns.length > 0 {
                expectNotEqual(ns.character(at: 0), 0x000A, "page must not start with dangling paragraph break")
                expectNotEqual(ns.character(at: 0), 0x2028, "page must not start with dangling soft break")
            }
            if index + 1 < pages.count {
                expectLessThanOrEqual(pages[index + 1].start, pages[index].end + 4, "pages should not skip meaningful text")
            }
            combined += string.string
        }
        let strip: (String) -> [UInt32] = { s in
            s.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && $0.value != 0x2028 }.map(\.value)
        }
        expectEqual(strip(combined), strip(full.string))
        expectTrue(paginator.pagePlainString(section: 0, page: 0)!.contains("第1章 渡口"))
        expectFalse(paginator.pagePlainString(section: 0, page: 1)!.contains("第1章 渡口"))
    }

    func testPaginationOffsetMappingAndRelayout() throws {
        let book = makePaginationBook()
        let paginator = Paginator(book: book, typography: Typography(), width: 680, height: 704)
        let pages = paginator.pageRanges(forSection: 0)
        for (idx, range) in pages.enumerated() {
            expectEqual(paginator.pageIndex(forSection: 0, offset: range.start), idx)
            expectEqual(paginator.pageIndex(forSection: 0, offset: range.start + 1), idx)
            expectEqual(paginator.pageIndex(forSection: 0, offset: range.end - 1), idx)
        }
        let oldOffset = pages[min(2, pages.count - 1)].start
        paginator.update(typography: Typography(theme: .night, fontFamily: .heiti, fontSize: 30, lineHeight: 2.0), width: 560, height: 520)
        let newPages = paginator.pageRanges(forSection: 0)
        expectNotEqual(newPages.map(\.start), pages.map(\.start))
        expectGreaterThan(newPages.count, pages.count)
        let mapped = paginator.pageIndex(forSection: 0, offset: oldOffset)
        expectTrue(newPages[mapped].start <= oldOffset && oldOffset < newPages[mapped].end)
        expectTrue(paginator.renderedString(forSection: 0).contains("第1章 渡口"))
    }

    func testRenderThemes() {
        let section = BookSection(id: "s0", title: "第一章", blocks: [BookBlock(kind: .body, text: "这是正文。")])
        let frameless = TextRenderer(typography: Typography(theme: .frameless, fontSize: 23, lineHeight: 1.8)).attributedString(for: section)
        let bodyRange = (frameless.string as NSString).range(of: "这是正文。")
        let attrs = frameless.attributes(at: bodyRange.location, effectiveRange: nil)
        expectNil(attrs[.strokeColor])
        let contactShadow = attrs[.shadow] as? NSShadow
        expectNotNil(contactShadow)
        // A subtle tight contact shadow, not the wide halo that made glyphs
        // look hollow or double-edged in the first transparent theme.
        expectLessThan(contactShadow?.shadowBlurRadius ?? 99, 3.0)
        expectGreaterThan(contactShadow?.shadowBlurRadius ?? 0, 0.5)
        let paragraph = attrs[.paragraphStyle] as? NSParagraphStyle
        expectEqual(paragraph?.firstLineHeadIndent ?? 0, 46, accuracy: 0.01)
        expectEqual(paragraph?.minimumLineHeight ?? 0, 41.4, accuracy: 0.01)

        // Dark ink option: ordinary solid glyphs with no shadow/stroke at all.
        let dark = TextRenderer(typography: Typography(theme: .frameless, fontSize: 23, lineHeight: 1.8, framelessInk: .ink)).attributedString(for: section)
        let darkAttrs = dark.attributes(at: (dark.string as NSString).range(of: "这是正文。").location, effectiveRange: nil)
        expectNil(darkAttrs[.shadow])
        expectNil(darkAttrs[.strokeColor])
        let darkColor = darkAttrs[.foregroundColor] as? NSColor
        let lightColor = attrs[.foregroundColor] as? NSColor
        expectNotEqual(darkColor, lightColor)
        if let darkRGB = darkColor?.usingColorSpace(.sRGB), let lightRGB = lightColor?.usingColorSpace(.sRGB) {
            expectLessThan(darkRGB.brightnessComponent, 0.25, "墨黑 must be dark")
            expectGreaterThan(lightRGB.brightnessComponent, 0.9, "象牙白 must be light")
        } else {
            fail("colors should convert to sRGB")
        }

        let paper = TextRenderer(typography: Typography(theme: .paper, fontSize: 23, lineHeight: 1.8)).attributedString(for: section)
        let pAttrs = paper.attributes(at: (paper.string as NSString).range(of: "这是正文。").location, effectiveRange: nil)
        expectNil(pAttrs[.strokeColor])
        expectNil(pAttrs[.shadow])
        expectNotEqual(pAttrs[.foregroundColor] as? NSColor, attrs[.foregroundColor] as? NSColor)
        let paper2 = TextRenderer(typography: Typography(theme: .paper, fontSize: 23, lineHeight: 1.8, framelessInk: .ink)).attributedString(for: section)
        expectEqual(paper.string, paper2.string)
        expectNil(paper2.attributes(at: (paper2.string as NSString).range(of: "这是正文。").location, effectiveRange: nil)[.shadow])

        // Text opacity fades the fill and the contact shadow uniformly; it
        // works on the solid ink and paper themes too (where there is no shadow).
        let faded = TextRenderer(typography: Typography(theme: .frameless, fontSize: 23, lineHeight: 1.8, textOpacity: 0.5)).attributedString(for: section)
        let fadedAttrs = faded.attributes(at: (faded.string as NSString).range(of: "这是正文。").location, effectiveRange: nil)
        let fadedColor = (fadedAttrs[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB)
        let fadedShadow = (fadedAttrs[.shadow] as? NSShadow)?.shadowColor?.usingColorSpace(.sRGB)
        expectEqual(fadedColor?.alphaComponent ?? 0, 0.5, accuracy: 0.001)
        expectEqual(fadedShadow?.alphaComponent ?? 0, 0.37, accuracy: 0.001)
        let fadedInk = TextRenderer(typography: Typography(theme: .frameless, fontSize: 23, lineHeight: 1.8, framelessInk: .ink, textOpacity: 0.6)).attributedString(for: section)
        let fadedInkAttrs = fadedInk.attributes(at: (fadedInk.string as NSString).range(of: "这是正文。").location, effectiveRange: nil)
        expectEqual((fadedInkAttrs[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB)?.alphaComponent ?? 0, 0.6, accuracy: 0.001)
        expectNil(fadedInkAttrs[.shadow])
        let fadedPaper = TextRenderer(typography: Typography(theme: .paper, fontSize: 23, lineHeight: 1.8, textOpacity: 0.7)).attributedString(for: section)
        let fadedPaperAttrs = fadedPaper.attributes(at: (fadedPaper.string as NSString).range(of: "这是正文。").location, effectiveRange: nil)
        expectEqual((fadedPaperAttrs[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB)?.alphaComponent ?? 0, 0.7, accuracy: 0.001)

        // Every offered typeface resolves at the requested size.
        for family in FontFamily.allCases {
            let bodyFont = FontResolver.font(family: family, size: 23)
            expectEqual(bodyFont.pointSize, 23, accuracy: 0.01)
            expectFalse(bodyFont.fontName.isEmpty)
            for ink in FramelessInk.allCases {
                let rendered = TextRenderer(typography: Typography(theme: .frameless, fontFamily: family, fontSize: 23, lineHeight: 1.8, framelessInk: ink)).attributedString(for: section)
                expectTrue(rendered.string.contains("这是正文。"), "\(family.rawValue)/\(ink.rawValue) renders text")
            }
        }
    }

    func testSettingsMigrationAndStepping() throws {
        // Settings written by 1.0.0 (before ink and linesPerPage existed) must
        // decode with new defaults, without losing the user's old choices.
        let legacy = Data(#"{"theme":"paper","fontFamily":"kaiti","fontSize":28,"lineHeight":2.1,"contentWidth":560,"alwaysOnTop":true,"allowSelection":false}"#.utf8)
        let decoded = try JSONDecoder().decode(ReaderSettings.self, from: legacy)
        expectEqual(decoded.theme, .paper)
        expectEqual(decoded.fontFamily, .kaiti)
        expectEqual(decoded.fontSize, 28)
        expectEqual(decoded.lineHeight, 2.1)
        expectEqual(decoded.contentWidth, 560)
        expectTrue(decoded.alwaysOnTop)
        expectEqual(decoded.framelessInk, .ivory)
        expectEqual(decoded.linesPerPage, 0)
        expectEqual(decoded.textOpacity, 1.0)

        var chosen = ReaderSettings()
        chosen.fontFamily = .yuanti
        chosen.fontSize = 36
        chosen.lineHeight = 2.6
        chosen.framelessInk = .ink
        chosen.linesPerPage = 12
        chosen.textOpacity = 0.7
        let data = try JSONEncoder().encode(chosen)
        let roundTripped = try JSONDecoder().decode(ReaderSettings.self, from: data)
        expectEqual(roundTripped, chosen)

        var defaults = ReaderSettings()
        defaults.fontSize = 23
        expectEqual(defaults.steppedFontSize(by: 1), 24)
        expectEqual(defaults.steppedFontSize(by: -1), 22)
        for _ in 0..<80 { defaults.fontSize = defaults.steppedFontSize(by: 1) }
        expectEqual(defaults.fontSize, 36)
        for _ in 0..<80 { defaults.fontSize = defaults.steppedFontSize(by: -1) }
        expectEqual(defaults.fontSize, 16)
        var spacing = ReaderSettings()
        expectEqual(spacing.steppedLineHeight(by: 1), 1.9, accuracy: 0.0001)
        expectEqual(spacing.steppedLineHeight(by: -1), 1.7, accuracy: 0.0001)
        for _ in 0..<80 { spacing.lineHeight = spacing.steppedLineHeight(by: 1) }
        expectEqual(spacing.lineHeight, 2.6, accuracy: 0.0001)
        for _ in 0..<80 { spacing.lineHeight = spacing.steppedLineHeight(by: -1) }
        expectEqual(spacing.lineHeight, 1.2, accuracy: 0.0001)
        expectEqual(ReaderSettings().linesPerPage, 0)
        expectEqual(ReaderSettings(linesPerPage: 999).linesPerPage, ReaderSettings.maximumLineSetting)
        expectEqual(ReaderSettings(linesPerPage: -1).linesPerPage, 0)
        expectEqual(ReaderSettings(textOpacity: 0.05).textOpacity, 0.2)
        expectEqual(ReaderSettings(textOpacity: 1.8).textOpacity, 1.0)
        expectEqual(ReaderSettings.contentWidths.min(), 320)
        expectTrue(ReaderSettings.contentWidths.contains(560), "legacy width remains selectable")
        expectTrue(ReaderSettings.textOpacities.contains(0.5) && ReaderSettings.textOpacities.contains(1.0))
    }

    func testLinesPerPagePagination() throws {
        let paragraph = String(repeating: "山间清晨常有薄雾，渡口的灯火在风里轻轻摇晃。", count: 500)
        let section = BookSection(id: "long", title: "长段", blocks: [BookBlock(kind: .body, text: paragraph)], showsTitle: false, inTOC: false)
        let book = EBook(title: "行数测试", author: "", format: "TXT", sections: [section])
        let auto = Paginator(book: book, typography: Typography(), width: 680, height: 704)
        expectEqual(auto.paginationHeight, 704, accuracy: 0.01)

        let typo = Typography(fontSize: 23, lineHeight: 1.8, framelessInk: .ink, linesPerPage: 10)
        let capped = Paginator(book: book, typography: typo, width: 680, height: 704)
        expectEqual(capped.paginationHeight, 10 * 23 * 1.8, accuracy: 0.01)
        let autoPages = auto.pageRanges(forSection: 0)
        let cappedPages = capped.pageRanges(forSection: 0)
        expectGreaterThan(autoPages.count, 2)
        expectGreaterThan(cappedPages.count, autoPages.count)

        // Independently count laid-out lines in every capped page.
        var lineCounts: [Int] = []
        var rebuilt = ""
        for index in 0..<cappedPages.count {
            let page = try unwrap(capped.pageAttributedString(section: 0, page: index))
            rebuilt += page.string
            let storage = NSTextStorage(attributedString: page)
            let manager = NSLayoutManager()
            let container = NSTextContainer(size: CGSize(width: 680, height: 10_000_000))
            container.lineFragmentPadding = 0
            manager.addTextContainer(container)
            storage.addLayoutManager(manager)
            manager.ensureLayout(for: container)
            var lines = 0
            var glyph = 0
            let glyphCount = manager.numberOfGlyphs
            while glyph < glyphCount {
                var glyphRange = NSRange(location: 0, length: 0)
                _ = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphRange)
                guard glyphRange.length > 0 else { break }
                lines += 1
                glyph = NSMaxRange(glyphRange)
            }
            lineCounts.append(lines)
            expectLessThanOrEqual(lines, 10, "page \(index) exceeded the requested line cap")
            expectGreaterThan(lines, 0)
            if index + 1 < cappedPages.count {
                expectEqual(lines, 10, "full pages should use all ten lines (page \(index))")
            }
        }
        let normalize: (String) -> String = { $0.filter { !$0.isWhitespace } }
        expectEqual(normalize(rebuilt), normalize(auto.attributedString(forSection: 0).string))
        expectEqual(Paginator.maximumLines(availableHeight: 704, fontSize: 23, lineHeight: 1.8), 17)

        // A short window wins over an overly ambitious line setting.
        let squeezed = Paginator(book: book, typography: typo, width: 680, height: 300)
        expectEqual(squeezed.paginationHeight, 300, accuracy: 0.01)
        expectTrue(squeezed.pageRanges(forSection: 0).count > cappedPages.count)

        // Regression: choosing one line per page at the tightest font/leading
        // must advance by a whole line, never fall back to one character.
        let oneLineBook = makePaginationBook()
        let oneLine = Paginator(
            book: oneLineBook,
            typography: Typography(theme: .frameless, fontSize: 16, lineHeight: 1.2, linesPerPage: 1),
            width: 360,
            height: 704
        )
        expectEqual(oneLine.paginationHeight, 16 * 1.2, accuracy: 0.01)
        let onePages = oneLine.pageRanges(forSection: 0)
        expectGreaterThan(onePages.count, 5)
        var oneText = ""
        for index in 0..<onePages.count {
            let text = oneLine.pagePlainString(section: 0, page: index) ?? ""
            oneText += text
            let visible = text.trimmingCharacters(in: .whitespacesAndNewlines)
            expectGreaterThan(visible.count, 1, "a one-line page must contain a whole line, not a single glyph (page \(index))")
        }
        expectTrue(onePages[0].start == 0 && (oneLine.pagePlainString(section: 0, page: 0) ?? "").contains("第1章 渡口"))
        expectEqual(normalize(oneText), normalize(oneLine.attributedString(forSection: 0).string))
        for page in onePages { expectLessThanOrEqual(page.end - page.start, 50, "a one-line page should not exceed page width in characters") }

        // Updating or resizing invalidates pages, just like other typography.
        capped.update(typography: Typography(fontSize: 23, lineHeight: 1.8, linesPerPage: 0), width: 680, height: 704)
        expectEqual(capped.pageRanges(forSection: 0).count, autoPages.count)
    }

    func testSearchHitsMapBackToPages() throws {
        let book = makePaginationBook()
        let paginator = Paginator(book: book, typography: Typography(), width: 680, height: 704)
        let hits = BookSearcher.search(paginator: paginator, query: "渡船", limit: 80)
        expectEqual(hits.count, 21)
        for hit in hits {
            expectTrue(hit.snippet.contains("渡船"))
            expectEqual((hit.snippet as NSString).substring(with: hit.snippetMatchRange), "渡船")
            let pageIndex = paginator.pageIndex(forSection: hit.sectionIndex, offset: hit.offset)
            let page = paginator.pagePlainString(section: hit.sectionIndex, page: pageIndex) ?? ""
            expectTrue(page.contains("渡船"))
        }
        expectTrue(BookSearcher.search(paginator: paginator, query: "不存在的词语", limit: 80).isEmpty)
        expectEqual(BookSearcher.search(paginator: paginator, query: "渡船", limit: 5).count, 5)
        let ascii = try BookLoader.load(data: Data("Chapter One\nHello World. hello again.".utf8), fileName: "ascii.txt")
        let p2 = Paginator(book: ascii, typography: Typography(), width: 500, height: 600)
        expectEqual(BookSearcher.search(paginator: p2, query: "HELLO", limit: 10).count, 2)
    }

    func testAssemblerSplitsLongChapter() {
        let longParagraph = String(repeating: "山高水长，风轻云淡。", count: 250)
        let blocks = (0..<4).map { _ in BookBlock(kind: .body, text: longParagraph) }
        let drafts = [SectionDraft(explicitTitle: "很长的一章", fallbackTitle: "很长的一章", blocks: blocks)]
        let sections = BookAssembler.assemble(drafts: drafts, bookTitle: "测试")
        expectGreaterThan(sections.count, 1)
        expectTrue(sections[0].showsTitle)
        expectTrue(sections[0].inTOC)
        expectTrue(sections.dropFirst().allSatisfy { !$0.showsTitle && !$0.inTOC })
        expectEqual(sections.reduce(0) { $0 + $1.blocks.reduce(0) { $0 + $1.text.count } }, blocks.reduce(0) { $0 + $1.text.count })
    }

    func testNovelScaleSmoke() throws {
        let paragraph = String(repeating: "山间清晨常有薄雾，渡口的灯火在风里轻轻摇晃。", count: 5)
        let chapter = (0..<60).map { _ in paragraph }.joined(separator: "\n")
        var chapters: [String] = []
        for i in 1...100 { chapters.append("第\(i)章 出发\n" + chapter) }
        let text = chapters.joined(separator: "\n\n")
        let start = Date()
        let book = try PlainTextParser.parse(text: text, fileName: "长篇测试.txt")
        let parseTime = Date().timeIntervalSince(start)
        expectGreaterThan(book.sections.count, 90)
        expectGreaterThan(book.sections.reduce(0) { $0 + $1.blocks.count }, 5000)
        let paginator = Paginator(book: book, typography: Typography(), width: 680, height: 704)
        let pageStart = Date()
        let pages = paginator.pageRanges(forSection: 0)
        let paginateTime = Date().timeIntervalSince(pageStart)
        expectGreaterThan(pages.count, 1)
        expectLessThan(parseTime, 8.0, "parsing a long novel should stay interactive")
        expectLessThan(paginateTime, 2.0, "paginating one chapter should be fast")
    }
}
