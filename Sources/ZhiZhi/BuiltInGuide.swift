import Foundation
import ZhiZhiCore

enum BuiltInGuide {
    static let id = "builtin-guide"
    static let title = "使用手记"
    static let author = "吱吱"
    static let format = "内置"

    static let book: EBook = {
        func body(_ text: String) -> BookBlock { BookBlock(kind: .body, text: text) }
        func quote(_ text: String) -> BookBlock { BookBlock(kind: .quote, text: text) }

        let sections: [BookSection] = [
            BookSection(
                id: "s0",
                title: "把窗口，留给文字",
                blocks: [
                    body("这不是一个把按钮挂满窗口的阅读器。打开一本书以后，窗口就成了书页：没有标题栏，没有边框，只有字。若你身后是桌面、网页或另一份文档，书就读在它们上面。"),
                    quote("少一点界面，多一点读。吱吱想做的，是把「工具」收起来，让「阅读」留在眼前。"),
                    body("翻页很简单。按一下空格，或方向键、Page Down，也可以直接点文字左边和右边；往回翻就按 Shift + 空格、Page Up，或者点文字的左侧。Mac 的触控板也能用：两根手指轻轻一扫，就是一页。"),
                    body("把鼠标移到窗口顶部，会浮出一行轻巧的菜单：书架、目录、搜索、排版。不用的时候，它会自己退回去。按 Tab 也可以把它叫出来。"),
                    body("想把它挪开？按住窗口顶部，或者文字两侧的空白处，就能拖动。屏幕正中央太挤，也可以打开「排版」，在「窗口」里选择大小或居中。"),
                ]
            ),
            BookSection(
                id: "s1",
                title: "书从哪里来",
                blocks: [
                    body("按 ⌘O，或者打开顶部的「书架」再点「打开一本书…」，选中文件就行。也可以直接把电子书从访达拖进这个窗口。"),
                    body("吱吱能读 TXT、EPUB、MOBI、AZW3、AZW、PRC、FB2、PDF、HTML/XHTML、Markdown、RTF 和 DOCX。导入后，书会保存在这台 Mac 的「吱吱」资料里，下次打开还在。"),
                    body("电子书里的插图不会显示。这是一本以文字为主角的阅读器；PDF 的文字会被重新排版，扫描成图片的 PDF 读不了；带 DRM 加密的书和 KFX 格式也暂时打不开。"),
                ]
            ),
            BookSection(
                id: "s2",
                title: "让眼睛舒服一点",
                blocks: [
                    body("打开「排版」，可以随时换底色。「无框」只让文字浮在桌面上，象牙白的字只带一层很淡的贴字暗影，不再有一圈发光的描边；如果壁纸偏白，把「透明字色」换成墨黑，就和平常看的黑字一样。如果桌上太花，就换成「纸页」或「夜读」，文字会回到一张安静的圆角纸面上。"),
                    body("字体格式有宋体、黑体、楷体、圆体、隶书和行楷；字体大小、行间距、文字透明度、每页行数和版心宽窄也都能调。「文字透明度」有 100% 到 50%，数字越小，字和贴字暗影越淡。「每页行数」是个下拉菜单：选自动会按窗口排满，点开还能选 1、2、3……任意整数，让每页最多只排这么多行；选得比当前窗口能放的行数多时，窗口会自动加高到够用。「版心」最窄可以调到 320 点。改完立刻生效，也会自动记住。"),
                    body("你可以选「保持在最前」，让它像一张便笺一样留在别的窗口上方；需要摘抄时，打开「允许选择文字」，再拖选、按 ⌘C 拷贝。"),
                    body("读到哪里，吱吱会自己记住。换字体、换底色或改窗口大小以后，仍会停在你刚才读的那一段。"),
                ]
            ),
            BookSection(
                id: "s3",
                title: "一些不用记的快捷键",
                blocks: [
                    quote("空格 / J / →　　下一页"),
                    quote("Shift + 空格 / K / ←　　上一页"),
                    quote("Tab　　显示或收起顶部菜单"),
                    quote("Esc　　收起菜单或面板"),
                    quote("⌘O　　打开一本书"),
                    quote("⌘L / ⌘T / ⌘F　　书架 / 目录 / 搜索"),
                    quote("⌘,　　打开排版"),
                    quote("⇧⌘1 / ⇧⌘2 / ⇧⌘3　　无框 / 纸页 / 夜读"),
                    quote("⌥⌘F　　保持在最前"),
                    body("剩下的，就交给阅读吧。"),
                ]
            ),
        ]
        return EBook(title: title, author: author, format: format, sections: sections)
    }()
}
