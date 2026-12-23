import AppKit
import Foundation

let arguments = CommandLine.arguments
if arguments.contains("--help") || arguments.contains("-h") {
    print("""
    吱吱 — 把窗口留给文字的无框阅读器

    用法：
      吱吱 [--data-dir 文件夹] [--open 书籍路径 ...] [--no-welcome-hud]

    选项：
      --data-dir     使用指定的资料文件夹（默认 ~/Library/Application Support/吱吱）
      --open         启动后打开并导入这些书（可重复）
      --no-welcome-hud  首次启动时不自动浮现顶部菜单（用于展示/测试）
      --help         显示这段说明
    """)
    exit(0)
}

@MainActor
private func runReaderApplication() {
    let application = NSApplication.shared
    application.setActivationPolicy(.regular)
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.run()
}

MainActor.assumeIsolated {
    runReaderApplication()
}
