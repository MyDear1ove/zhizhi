import Foundation
import AppKit
import CoreGraphics
import CoreText

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let fixtures = root.appendingPathComponent("Tests/Fixtures")
let samples = root.appendingPathComponent("samples")

func font(_ size: CGFloat, bold: Bool = false) -> CTFont {
    let name = bold ? "STSongti-SC-Bold" : "STSongti-SC-Regular"
    let candidate = CTFontCreateWithName(name as CFString, size, nil)
    let actual = CTFontCopyPostScriptName(candidate) as String
    if actual.lowercased().contains("song") { return candidate }
    return CTFontCreateWithName("Songti SC" as CFString, size, nil)
}

func drawPage(_ ctx: CGContext, heading: String, body: String, pageNumber: Int, pageCount: Int) {
    let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(pageRect)

    let black = CGColor(gray: 0.08, alpha: 1)
    let headingAttrs: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font(21, bold: true),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): black,
    ]
    let headingString = NSAttributedString(string: heading + "\n", attributes: headingAttrs)
    let bodyAttrs: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font(13.5),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): black,
    ]
    let bodyString = NSAttributedString(string: body, attributes: bodyAttrs)
    let combined = NSMutableAttributedString(attributedString: headingString)
    combined.append(bodyString)
    let framesetter = CTFramesetterCreateWithAttributedString(combined as CFAttributedString)
    let textRect = CGRect(x: 64, y: 70, width: 467, height: 714)
    let path = CGPath(rect: textRect, transform: nil)
    let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
    ctx.textMatrix = .identity
    CTFrameDraw(frame, ctx)

    guard !heading.isEmpty || !body.isEmpty else { return }
    let foot = NSAttributedString(
        string: "\(pageNumber) / \(pageCount)",
        attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font(9),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.35, alpha: 1),
        ]
    )
    let line = CTLineCreateWithAttributedString(foot as CFAttributedString)
    ctx.textPosition = CGPoint(x: 297, y: 36)
    CTLineDraw(line, ctx)
}

func makeDocument(url: URL, pages: [(String, String)]) {
    var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
    let info: [CFString: Any] = [
        kCGPDFContextTitle: "雨夜来客",
        kCGPDFContextAuthor: "吱吱示例",
        kCGPDFContextCreator: "吱吱示例生成器",
    ]
    guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, info as CFDictionary) else { fatalError("Cannot create PDF") }
    for (index, page) in pages.enumerated() {
        ctx.beginPDFPage(nil)
        drawPage(ctx, heading: page.0, body: page.1, pageNumber: index + 1, pageCount: pages.count)
        ctx.endPDFPage()
    }
    ctx.closePDF()
}

let pages: [(String, String)] = [
    (
        "雨夜来客",
        """
        雨从傍晚下起，到了夜里仍旧没有停的意思。临街的钟表铺早早关了门，只有橱窗后面那座老座钟还在走，一下，一下，把时间敲得很慢。

        沈砚坐在柜台后面，借着台灯的光修理一只怀表。门铃忽然响了一声，一个披着深蓝色雨衣的人站在门口，怀里的纸包被雨水打湿了一角。

        “还能修吗？”来人把纸包放在柜台上。里面是一只停了许多年的小钟，表盘泛黄，指针却稳稳地停在十二点。

        沈砚抬头看了一眼墙上的钟，说：“能修。不过要等雨停。”
        """,
    ),
    (
        "第一章 灯下",
        """
        那人没有问要等多久，只是道了谢，推门走进雨幕。沈砚把钟翻过来，在底座上发现一行很小的刻字：赠给晚归的人。

        他忽然想起父亲从前说过的话：修钟不是让它重新走快，而是替它把丢掉的时间慢慢找回来。

        窗外的雨声忽远忽近。沈砚拆开表壳，小心地取出齿轮，把它们一枚一枚排在绒布上，像摆开一副沉默的棋局。
        """,
    ),
    (
        "第二章 清晨",
        """
        天快亮的时候，雨终于小了。沈砚把最后一枚齿轮装回去，轻轻拨动摆锤。小钟先是一顿，随后发出清脆的滴答声。

        就在这时，门铃又响了。昨夜那个人摘下兜帽，露出一张被雨水和岁月磨得有些疲惫的脸。他看了看柜台上的钟，很久没有说话。

        “它走了。”沈砚说。

        “我知道。”那人笑了笑，把钟捧在手里，“我只是想再听一听，父亲回家的声音。”
        """,
    ),
]

try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
makeDocument(url: fixtures.appendingPathComponent("sample.pdf"), pages: pages)
makeDocument(url: samples.appendingPathComponent("雨夜来客_示例.pdf"), pages: pages)
makeDocument(url: fixtures.appendingPathComponent("sample_scanned.pdf"), pages: [("", "")])
print("PDF fixtures written.")
