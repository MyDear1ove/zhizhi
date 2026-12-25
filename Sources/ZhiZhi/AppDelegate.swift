import AppKit
import ZhiZhiCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: BookStore?
    private var controller: ReaderController?
    private var pendingURLs: [URL] = []
    private var showWelcomeHUD = true
    private var snapshotHarness: SnapshotHarness?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let args = CommandLine.arguments
        if args.contains("--no-welcome-hud") { showWelcomeHUD = false }

        var dataDir: URL?
        if let explicit = value(after: "--data-dir", in: args) {
            dataDir = URL(fileURLWithPath: (explicit as NSString).expandingTildeInPath, isDirectory: true)
        } else if let env = ProcessInfo.processInfo.environment["ZHIZHI_DATA_DIR"], !env.isEmpty {
            dataDir = URL(fileURLWithPath: (env as NSString).expandingTildeInPath, isDirectory: true)
        }

        var cliURLs: [URL] = []
        var argIndex = 1
        while argIndex < args.count {
            if args[argIndex] == "--open", argIndex + 1 < args.count {
                cliURLs.append(URL(fileURLWithPath: args[argIndex + 1]))
                argIndex += 2
                continue
            }
            argIndex += 1
        }

        do {
            if dataDir == nil {
                dataDir = try BookStore.migrateLegacyDefaultDataIfNeeded()
            }
            let store = try BookStore(dataDir: dataDir!)
            let controller = ReaderController(store: store)
            self.store = store
            self.controller = controller
            MainMenuBuilder.install(target: self)
            let urls = pendingURLs + cliURLs
            pendingURLs = []
            controller.start(with: urls, showWelcomeHUD: showWelcomeHUD)
            if let snapDir = value(after: "--snapshot-dir", in: args) {
                let harness = SnapshotHarness(
                    controller: controller,
                    outputDir: URL(fileURLWithPath: (snapDir as NSString).expandingTildeInPath, isDirectory: true)
                )
                self.snapshotHarness = harness
                harness.run()
            }
        } catch {
            let failedPath = dataDir?.path ?? BookStore.defaultDataDirectory().path
            let alert = NSAlert()
            alert.messageText = "吱吱无法启动"
            alert.informativeText = "无法创建或读取阅读资料文件夹：\n\(failedPath)\n\n\(error.localizedDescription)"
            alert.alertStyle = .critical
            alert.addButton(withTitle: "退出")
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let controller = controller {
            controller.handleOpenURLsFromSystem(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.flushPendingChanges()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, let window = controller?.window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    private func value(after flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    // MARK: - Menu actions

    @objc func showAbout() {
        let credits = NSAttributedString(
            string: "把窗口留给文字。\n\n一本只保留文字的无框阅读器。",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "吱吱",
            .applicationVersion: "1.3.0",
            .credits: credits,
        ])
    }

    @objc func openFileAction() { controller?.openFilePanel() }
    @objc func closeWindowAction() { controller?.window.close() }
    @objc func previousPageAction() { controller?.previousPage() }
    @objc func nextPageAction() { controller?.nextPage() }
    @objc func goToStartAction() { controller?.goToBookStart() }
    @objc func goToEndAction() { controller?.goToBookEnd() }
    @objc func increaseFontAction() { controller?.adjustFontSize(by: 1) }
    @objc func decreaseFontAction() { controller?.adjustFontSize(by: -1) }
    @objc func resetTypographyAction() { controller?.resetTypography() }
    @objc func themeFramelessAction() { controller?.setTheme(.frameless) }
    @objc func themePaperAction() { controller?.setTheme(.paper) }
    @objc func themeNightAction() { controller?.setTheme(.night) }
    @objc func toggleAlwaysOnTopAction() { controller?.toggleAlwaysOnTop() }
    @objc func recenterWindowAction() { controller?.recenterWindow() }
    @objc func showLibraryAction() { controller?.showLibrary() }
    @objc func showTOCAction() { controller?.showTOC() }
    @objc func showSearchAction() { controller?.showSearch() }
    @objc func showTypographyAction() { controller?.showTypography() }
    @objc func showHelpAction() { controller?.showHelp() }
    @objc func closeOverlayAction() { controller?.closeOverlay() }
}
