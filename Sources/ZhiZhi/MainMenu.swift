import AppKit

@MainActor
final class MainMenuBuilder {
    static func install(target: AppDelegate) {
        let mainMenu = NSMenu(title: "Main Menu")

        // Application menu
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "吱吱")
        appItem.submenu = appMenu
        appMenu.addItem(item("关于吱吱", #selector(AppDelegate.showAbout), target: target))
        appMenu.addItem(.separator())
        appMenu.addItem(item("隐藏吱吱", #selector(NSApplication.hide(_:)), key: "h", target: NSApp))
        let hideOthers = item("隐藏其他", #selector(NSApplication.hideOtherApplications(_:)), key: "h", target: NSApp)
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(item("全部显示", #selector(NSApplication.unhideAllApplications(_:)), target: NSApp))
        appMenu.addItem(.separator())
        appMenu.addItem(item("退出吱吱", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))

        // File menu
        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "文件")
        fileItem.submenu = fileMenu
        fileMenu.addItem(item("打开一本书…", #selector(AppDelegate.openFileAction), key: "o", target: target))
        fileMenu.addItem(.separator())
        fileMenu.addItem(item("关闭窗口", #selector(AppDelegate.closeWindowAction), key: "w", target: target))

        // Reading menu
        let readItem = NSMenuItem()
        mainMenu.addItem(readItem)
        let readMenu = NSMenu(title: "阅读")
        readItem.submenu = readMenu
        readMenu.addItem(item("上一页", #selector(AppDelegate.previousPageAction), key: "[", target: target))
        readMenu.addItem(item("下一页", #selector(AppDelegate.nextPageAction), key: "]", target: target))
        readMenu.addItem(.separator())
        readMenu.addItem(item("翻到开头", #selector(AppDelegate.goToStartAction), target: target))
        readMenu.addItem(item("翻到结尾", #selector(AppDelegate.goToEndAction), target: target))
        readMenu.addItem(.separator())
        readMenu.addItem(item("加大字号", #selector(AppDelegate.increaseFontAction), key: "+", target: target))
        readMenu.addItem(item("减小字号", #selector(AppDelegate.decreaseFontAction), key: "-", target: target))
        readMenu.addItem(item("恢复默认排版", #selector(AppDelegate.resetTypographyAction), target: target))
        readMenu.addItem(.separator())
        let frameless = item("无框", #selector(AppDelegate.themeFramelessAction), key: "1", target: target)
        frameless.keyEquivalentModifierMask = [.command, .shift]
        readMenu.addItem(frameless)
        let paper = item("纸页", #selector(AppDelegate.themePaperAction), key: "2", target: target)
        paper.keyEquivalentModifierMask = [.command, .shift]
        readMenu.addItem(paper)
        let night = item("夜读", #selector(AppDelegate.themeNightAction), key: "3", target: target)
        night.keyEquivalentModifierMask = [.command, .shift]
        readMenu.addItem(night)
        let onTop = item("保持在最前", #selector(AppDelegate.toggleAlwaysOnTopAction), key: "f", target: target)
        onTop.keyEquivalentModifierMask = [.command, .option]
        readMenu.addItem(onTop)
        readMenu.addItem(item("窗口居中", #selector(AppDelegate.recenterWindowAction), target: target))

        // View menu
        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "显示")
        viewItem.submenu = viewMenu
        viewMenu.addItem(item("书架", #selector(AppDelegate.showLibraryAction), key: "l", target: target))
        viewMenu.addItem(item("目录", #selector(AppDelegate.showTOCAction), key: "t", target: target))
        viewMenu.addItem(item("搜索", #selector(AppDelegate.showSearchAction), key: "f", target: target))
        viewMenu.addItem(item("排版与主题…", #selector(AppDelegate.showTypographyAction), key: ",", target: target))
        viewMenu.addItem(.separator())
        viewMenu.addItem(item("收起当前面板", #selector(AppDelegate.closeOverlayAction), target: target))

        // Window menu
        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "窗口")
        windowItem.submenu = windowMenu
        windowMenu.addItem(item("最小化", #selector(NSWindow.performMiniaturize(_:)), key: "m", target: nil))
        windowMenu.addItem(item("缩放", #selector(NSWindow.performZoom(_:)), target: nil))
        windowMenu.addItem(.separator())
        windowMenu.addItem(item("前置全部窗口", #selector(NSApplication.arrangeInFront(_:)), target: NSApp))
        NSApp.windowsMenu = windowMenu

        // Help menu
        let helpItem = NSMenuItem()
        mainMenu.addItem(helpItem)
        let helpMenu = NSMenu(title: "帮助")
        helpItem.submenu = helpMenu
        helpMenu.addItem(item("吱吱使用与格式", #selector(AppDelegate.showHelpAction), key: "?", target: target))
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
    }

    private static func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }
}
