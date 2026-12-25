import AppKit
import ZhiZhiCore

final class HelpPanel: OverlayPanel {
    private let list: ScrollList
    private let helpBlock: TextBlockView
    private let helpContent: NSAttributedString
    private var lastLayoutWidth: CGFloat = -1

    init(palette: UIPalette, onClose: @escaping () -> Void) {
        let content = Self.buildContent(palette: palette)
        self.helpContent = content
        self.helpBlock = TextBlockView(attributed: content)
        self.list = ScrollList(theme: palette.theme)
        super.init(
            palette: palette,
            eyebrow: "吱吱 · 帮助",
            title: "使用与格式",
            subtitle: "快捷键、支持的书，以及它们存在哪里",
            onClose: onClose
        )
        setAccessibilityIdentifier("help.panel")
        list.applyTheme(palette.theme)
        contentView.addSubview(list)
        helpBlock.setAccessibilityIdentifier("help.content")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutContent() {
        list.frame = contentView.bounds
        let width = max(100, contentView.bounds.width)
        if abs(width - lastLayoutWidth) > 0.5 {
            lastLayoutWidth = width
            let height = TextBlockView.height(for: helpContent, width: width - 4)
            list.setRows([helpBlock], heights: [height], spacing: 0, topInset: 2, bottomInset: 14)
            list.scrollToTop()
        }
        list.needsLayout = true
        list.layoutSubtreeIfNeeded()
    }

    private static func buildContent(palette p: UIPalette) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var isFirstGroup = true

        func addGroup(_ title: String) {
            result.append(p.attributed(
                title,
                font: .ui(12, weight: .semibold),
                color: p.accent,
                kern: 2.2,
                lineBreak: .byWordWrapping,
                lineHeight: 18,
                paragraphSpacing: 6,
                paragraphSpacingBefore: isFirstGroup ? 0 : 24
            ))
            result.append(NSAttributedString(string: "\n"))
            isFirstGroup = false
        }

        func addItem(_ heading: String, _ body: String, headingBefore: CGFloat = 12) {
            result.append(p.attributed(
                heading,
                font: .serif(19.5, weight: .semibold),
                color: p.primary,
                kern: 0.3,
                lineBreak: .byWordWrapping,
                lineHeight: 28,
                paragraphSpacing: 4,
                paragraphSpacingBefore: headingBefore
            ))
            result.append(NSAttributedString(string: "\n"))
            let bodyAttr = NSMutableParagraphStyle()
            bodyAttr.alignment = .left
            bodyAttr.lineBreakMode = .byWordWrapping
            bodyAttr.minimumLineHeight = 27.5
            bodyAttr.maximumLineHeight = 27.5
            bodyAttr.paragraphSpacing = 4
            result.append(NSAttributedString(
                string: body + "\n",
                attributes: [
                    .font: NSFont.ui(15.5, weight: .regular),
                    .foregroundColor: p.primary.withAlphaComponent(0.92),
                    .paragraphStyle: bodyAttr,
                    .kern: 0.15,
                ]
            ))
        }

        addGroup("怎么翻页，怎么叫出菜单")
        addItem("翻页", "空格、J 或 →：往后翻。Shift + 空格、K 或 ←：往回翻。Page Up / Page Down、点文字左侧或右侧、在触控板上两指轻扫，也都能翻页。", headingBefore: 8)
        addItem("唤出菜单", "把鼠标移到窗口顶部，或按 Tab。鼠标离开顶部一会儿，菜单会自己收回去。点「回到阅读」或按 Esc 也能收起面板。")
        addItem("移动窗口", "按住窗口顶部，或文字两侧的空白处拖动。拖动窗口边缘可以缩放；「排版」里也有小 / 中 / 大和居中可选。")
        addItem("直接拖书", "把电子书文件从访达拖到这个窗口上，松手就会打开并放进书架。")
        addItem("右键速用", "在正文或窗口顶部点右键：上一页、下一页、换底色、保持在最前、居中窗口都在里面。")

        addGroup("把字排得舒服")
        addItem("排版", "点顶部的「排版」：可选底色和透明字色，换宋体、黑体、楷体、圆体、隶书或行楷，并调字体大小、行间距、文字透明度（100%–50%）、每页行数、版心与窗口。「每页行数」改成下拉菜单，点开可选自动或 1、2、3……任意整数；选得比窗口能放的多时，窗口会自动加高到够用。版心最窄可选 320 点，另有 440、560、680、800 点。", headingBefore: 8)

        addGroup("吱吱能读什么")
        addItem("常见电子书", "TXT、EPUB、MOBI、AZW3、AZW、PRC、FB2、PDF、HTML / XHTML、Markdown、RTF、DOCX。TXT 会自动识别 UTF-8、UTF-16、GB18030、Big5 等常见编码。", headingBefore: 8)
        addItem("只保留文字", "插图、漫画和排版装饰不会显示，换来干净稳定的版心。EPUB、MOBI、AZW3 目前支持没有 DRM 加密的书；带密码的 PDF / DOCX、扫描成图片的 PDF、KFX 暂时读不了。")
        addItem("会记住读到哪里", "翻页、换书或退出都会保存位置。换字体、换底色、改窗口大小以后，仍会回到原来的段落附近。")

        addGroup("快捷键")
        addItem("打开与查找", "⌘O 打开一本书　　⌘L 书架　　⌘T 目录　　⌘F 搜索　　⌘, 排版", headingBefore: 8)
        addItem("底色与置顶", "⇧⌘1 无框　　⇧⌘2 纸页　　⇧⌘3 夜读　　⌥⌘F 保持在最前")
        addItem("其他", "⌘C 拷贝选中文字（先在「排版」里打开「选择文字」）　　⌘W 关闭窗口　　⌘Q 退出吱吱")

        addGroup("书存在哪里")
        addItem("只在本机", "导入的书和处理后的正文都保存在这台 Mac 的「吱吱」资料文件夹里，不会上传网络，也不会改动原书。书架、阅读位置和排版偏好同样只留在这台电脑上。", headingBefore: 8)

        let footerStyle = NSMutableParagraphStyle()
        footerStyle.paragraphSpacingBefore = 26
        footerStyle.lineHeightMultiple = 1.2
        result.append(NSAttributedString(
            string: "吱吱 1.3 · 把窗口留给文字",
            attributes: [
                .font: NSFont.ui(12.5, weight: .medium),
                .foregroundColor: p.tertiary,
                .paragraphStyle: footerStyle,
                .kern: 0.6,
            ]
        ))
        return result
    }
}
