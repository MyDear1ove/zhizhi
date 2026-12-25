import AppKit
import ZhiZhiCore

/// Internal, in-process visual and behavioural smoke harness.
/// It is only started when the app is launched with `--snapshot-dir <folder>`.
/// It exercises real controller actions, keyboard events and views, writes PNG
/// renders of the actual view hierarchy, and quits. No screen recording or
/// external UI automation permission is needed because everything happens
/// inside the app under test.
@MainActor
final class SnapshotHarness {
    private let controller: ReaderController
    private let outputDir: URL
    private var logLines: [String] = []
    private var failures: [String] = []
    private var finished = false

    init(controller: ReaderController, outputDir: URL) {
        self.controller = controller
        self.outputDir = outputDir
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
    }

    func run() {
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                try await self.execute()
            } catch {
                self.fail("harness threw: \(error)")
                self.writeReport()
                NSApp.terminate(nil)
            }
        }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }

    private func log(_ line: String) {
        logLines.append(line)
        print("[ui-harness] \(line)")
    }

    private func check(_ condition: Bool, _ message: String) {
        if condition {
            log("PASS  \(message)")
        } else {
            fail(message)
        }
    }

    private func fail(_ message: String) {
        failures.append(message)
        log("FAIL  \(message)")
    }

    private func keyEvent(_ keyCode: UInt16, chars: String, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: controller.window.windowNumber,
            context: nil,
            characters: chars,
            charactersIgnoringModifiers: chars,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func sendKey(_ keyCode: UInt16, chars: String, modifiers: NSEvent.ModifierFlags = []) {
        controller.window.makeFirstResponder(nil)
        controller.window.sendEvent(keyEvent(keyCode, chars: chars, modifiers: modifiers))
    }

    private func findView<T: NSView>(identifier: String, as type: T.Type = NSView.self, in view: NSView? = nil) -> T? {
        let start = view ?? controller.root!
        if start.accessibilityIdentifier() == identifier, let match = start as? T { return match }
        for child in start.subviews {
            if let found = findView(identifier: identifier, as: type, in: child) { return found }
        }
        return nil
    }

    private func execute() async throws {
        await pause(0.9)
        let root = controller.root!
        let window = controller.window!
        guard let initialEntry = controller.currentEntry, let initialBook = controller.book else {
            fail("no initial book")
            writeReport()
            NSApp.terminate(nil)
            return
        }
        log("window frame: \(NSStringFromRect(window.frame)), styleMask=\(window.styleMask.rawValue), opaque=\(window.isOpaque), hasShadow=\(window.hasShadow), titleVisible=\(window.titleVisibility.rawValue)")
        window.makeFirstResponder(nil)
        log("key window=\(window.isKeyWindow), firstResponder after makeFirstResponder(nil)=\(String(describing: window.firstResponder))")
        check(initialEntry.isBuiltIn, "fresh data directory starts with the built-in guide")
        check(window.styleMask.contains(.borderless), "window is borderless")
        check(!window.isOpaque, "window is non-opaque")
        check(!window.hasShadow, "window has no rectangular system shadow")
        check(initialBook.title == BuiltInGuide.title, "initial book is \(BuiltInGuide.title)")
        check(controller.settings.theme == .frameless, "fresh settings default to frameless")
        log("initial section=\(controller.sectionIndex) page=\(controller.pageIndex)/\(controller.currentPages.count) offset=\(controller.currentCharOffset)")
        await pause(0.25)

        // 1. Pure reading view, no HUD, on a simulated desktop.
        capture(name: "01_reading_frameless", backdrops: ["desktop": .desktop, "light": .light, "split": .split])
        log("page 1 text: \(String((controller.paginator?.pagePlainString(section: controller.sectionIndex, page: controller.pageIndex) ?? "").prefix(120)).replacingOccurrences(of: "\n", with: " / "))")

        // 2. Keyboard navigation through the real window key handler.
        let pageBefore = controller.pageIndex
        let sectionBefore = controller.sectionIndex
        sendKey(49, chars: " ")
        await pause(0.45)
        log("after Space: section \(sectionBefore)->\(controller.sectionIndex), page \(pageBefore)->\(controller.pageIndex)")
        check(controller.sectionIndex != sectionBefore || controller.pageIndex == pageBefore + 1, "Space turns the page")
        sendKey(49, chars: " ")
        await pause(0.45)
        sendKey(123, chars: "\(UnicodeScalar(NSLeftArrowFunctionKey)!)")
        await pause(0.35)
        check(controller.sectionIndex == sectionBefore && controller.pageIndex == pageBefore + 1, "Left arrow goes back one page")
        check(!root.isHUDShown, "HUD is hidden in pure reading state")

        // 2b. Mouse click zones on the page itself.
        func clickPage(fractionX: CGFloat) {
            let local = NSPoint(x: root.pageView.bounds.width * fractionX, y: root.pageView.bounds.height * 0.5)
            let windowPoint = root.pageView.convert(local, to: nil)
            let event = NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: windowPoint,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1.0
            )!
            root.pageView.mouseDown(with: event)
        }
        let pageBeforeClick = controller.pageIndex
        // Return to the opening page so next/previous stay in this chapter.
        controller.goTo(section: 0, offset: 0, highlight: nil, animated: false)
        await pause(0.1)
        clickPage(fractionX: 0.86)
        await pause(0.35)
        check(controller.pageIndex == 1, "clicking the right side of the text turns the page (page \(controller.pageIndex), from \(pageBeforeClick))")
        clickPage(fractionX: 0.12)
        await pause(0.35)
        check(controller.pageIndex == 0, "clicking the left side turns back")
        clickPage(fractionX: 0.5)
        await pause(0.2)
        check(root.isHUDShown, "clicking the center of the text toggles the HUD")
        clickPage(fractionX: 0.5)
        await pause(0.2)
        check(!root.isHUDShown, "clicking the center again hides the HUD")

        // 2c. A mouse move near the top reveals the HUD.
        let hoverPoint = root.convert(NSPoint(x: root.bounds.width * 0.5, y: root.bounds.height - 24), to: nil)
        let move = NSEvent.mouseEvent(
            with: .mouseMoved,
            location: hoverPoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        )!
        root.mouseMoved(with: move)
        await pause(0.3)
        check(root.isHUDShown, "moving the pointer into the top strip reveals the HUD")
        root.hideHUD(animated: false)
        await pause(0.15)
        // Leave the guide on its second page for the later position-memory check.
        sendKey(49, chars: " ")
        await pause(0.35)

        // 3. Hover-style HUD with words only.
        root.onHUDNeedsUpdate?()
        root.showHUD(autoHideAfter: 30, animated: false)
        await pause(0.2)
        capture(name: "02_hud_frameless", backdrops: ["desktop": .desktop, "light": .light])
        check(root.isHUDShown, "HUD can be shown above the text")
        root.hideHUD(animated: false)
        await pause(0.15)

        // 4. Library panel.
        controller.showLibrary()
        await pause(0.35)
        capture(name: "03_library_frameless", backdrops: ["desktop": .desktop])
        check(controller.overlayMode == .library, "library panel is open")
        controller.closeOverlay()
        await pause(0.35)

        // 5. Import an EPUB through the real import pipeline.
        let fixtures = fixtureDirectoryURL()
        let epubURL = fixtures.appendingPathComponent("sample.epub")
        controller.importAndOpen([epubURL])
        await pause(1.0)
        check(controller.book?.title == "山谷里的灯", "EPUB imported and opened (title=\(controller.book?.title ?? "nil"))")
        check(controller.book?.author == "沈青禾", "EPUB author parsed")
        check(controller.book?.sections.count == 3, "EPUB has 3 chapters")
        check(controller.store.state.books.count == 2, "library now has two books")
        await pause(0.3)
        capture(name: "04_epub_frameless", backdrops: ["desktop": .desktop, "light": .light])
        log("EPUB first page: \(String((controller.paginator?.pagePlainString(section: controller.sectionIndex, page: controller.pageIndex) ?? "").prefix(140)).replacingOccurrences(of: "\n", with: " / "))")

        // 6. TOC panel.
        controller.showTOC()
        await pause(0.35)
        capture(name: "05_toc_frameless", backdrops: ["desktop": .desktop])
        check(controller.overlayMode == .toc, "TOC panel is open")
        let tocRow = findView(identifier: "toc.row.1", as: RowControl.self)
        let tocPressed = tocRow?.accessibilityPerformPress() ?? false
        await pause(0.45)
        check(tocPressed && controller.overlayMode == nil && controller.sectionIndex == 1 && controller.pageIndex == 0, "activating a TOC row jumps to that chapter")
        controller.goTo(section: 0, offset: 0, highlight: nil, animated: false)
        await pause(0.3)

        // 7. Search typing + first-result navigation.
        controller.showSearch()
        await pause(0.4)
        guard let searchPanel = root.overlayHost.panel as? SearchPanel else {
            fail("search panel not found")
            writeReport()
            NSApp.terminate(nil)
            return
        }
        check(window.firstResponder === searchPanel.searchField.currentEditor(), "search field automatically receives keyboard focus")
        searchPanel.searchField.stringValue = "灯"
        searchPanel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: searchPanel.searchField))
        searchPanel.searchField.currentEditor()?.selectedRange = NSRange(location: 1, length: 0)
        await pause(0.3)
        capture(name: "06_search_frameless", backdrops: ["desktop": .desktop])
        let handledEnter = searchPanel.control(searchPanel.searchField, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        await pause(0.55)
        check(handledEnter, "Enter was handled by the search field")
        check(controller.overlayMode == nil, "choosing a search result closes the panel")
        check(controller.sectionIndex == 0 && controller.pageIndex == 0, "first search hit jumps to the right page (section=\(controller.sectionIndex), page=\(controller.pageIndex))")
        capture(name: "07_search_hit_frameless", backdrops: ["desktop": .desktop, "light": .light])
        // Go back to the chapter opening for a clean reading shot.
        controller.goTo(section: 0, offset: 0, highlight: nil, animated: false)
        await pause(0.2)

        // 8. Typography panel, live settings changes.
        controller.showTypography()
        await pause(0.35)
        capture(name: "08_typography_frameless", backdrops: ["desktop": .desktop])

        // 8a. Exercise the new real typography buttons: typeface, ink,
        // size, line spacing and lines per page.
        findView(identifier: "settings.font.yuanti", as: NSButton.self)?.performClick(nil)
        await pause(0.35)
        check(controller.settings.fontFamily == .yuanti && controller.book?.title == "山谷里的灯", "the typeface button switches to 圆体 without losing the book")
        findView(identifier: "settings.ink.ink", as: NSButton.self)?.performClick(nil)
        await pause(0.4)
        check(controller.settings.framelessInk == .ink, "choosing 墨黑 switches transparent text to solid dark ink")
        controller.closeOverlay()
        await pause(0.35)
        capture(name: "08b_reading_frameless_ink", backdrops: ["light": .light, "desktop": .desktop])
        controller.showTypography()
        await pause(0.35)
        findView(identifier: "settings.ink.ivory", as: NSButton.self)?.performClick(nil)
        await pause(0.35)
        check(controller.settings.framelessInk == .ivory, "the ivory button restores the light transparent ink")
        findView(identifier: "settings.font.songti", as: NSButton.self)?.performClick(nil)
        await pause(0.35)
        check(controller.settings.fontFamily == .songti, "the typeface button switches back to 宋体")
        findView(identifier: "settings.fontSize.up", as: NSButton.self)?.performClick(nil)
        await pause(0.3)
        check(abs(controller.settings.fontSize - 24) < 0.01, "the A＋ button increases font size from 23 to 24 pt")
        findView(identifier: "settings.fontSize.down", as: NSButton.self)?.performClick(nil)
        await pause(0.3)
        check(abs(controller.settings.fontSize - 23) < 0.01, "the A− button returns font size to 23 pt")
        findView(identifier: "settings.lineHeight.up", as: NSButton.self)?.performClick(nil)
        await pause(0.3)
        check(abs(controller.settings.lineHeight - 1.9) < 0.001, "the spacing ＋ button changes line spacing to 1.9×")
        findView(identifier: "settings.lineHeight.down", as: NSButton.self)?.performClick(nil)
        await pause(0.3)
        check(abs(controller.settings.lineHeight - 1.8) < 0.001, "the spacing − button returns line spacing to 1.8×")

        // 8a. Text opacity is selectable and reaches the rendered body ink.
        findView(identifier: "settings.opacity.70", as: NSButton.self)?.performClick(nil)
        await pause(0.4)
        let fadedAttributed = controller.paginator?.attributedString(forSection: controller.sectionIndex)
        var fadedAlpha: CGFloat = 0
        if let fadedAttributed = fadedAttributed, fadedAttributed.length > 0 {
            let color = fadedAttributed.attribute(.foregroundColor, at: fadedAttributed.length - 1, effectiveRange: nil) as? NSColor
            fadedAlpha = color?.usingColorSpace(.sRGB)?.alphaComponent ?? 0
        }
        check(abs(controller.settings.textOpacity - 0.7) < 0.001 && abs(fadedAlpha - 0.7) < 0.001, "choosing 70% makes the rendered glyph ink 70% opaque (got \(fadedAlpha))")
        controller.closeOverlay()
        await pause(0.35)
        capture(name: "08a_opacity_70_frameless", backdrops: ["desktop": .desktop])
        controller.showTypography()
        await pause(0.35)
        findView(identifier: "settings.opacity.100", as: NSButton.self)?.performClick(nil)
        await pause(0.35)
        check(abs(controller.settings.textOpacity - 1.0) < 0.001, "choosing 100% restores solid ink")

        // 8a2. The narrower column option really narrows the page.
        findView(identifier: "settings.width.tiny", as: NSButton.self)?.performClick(nil)
        await pause(0.4)
        check(abs(controller.settings.contentWidth - 320) < 0.1 && abs(root.pageView.frame.width - 320) < 0.5, "the 极窄 column narrows the page to 320 pt (page width \(root.pageView.frame.width))")
        controller.closeOverlay()
        await pause(0.35)
        capture(name: "08e_reading_narrow_320", backdrops: ["desktop": .desktop])
        controller.showTypography()
        await pause(0.35)
        findView(identifier: "settings.width.medium", as: NSButton.self)?.performClick(nil)
        await pause(0.35)
        check(abs(controller.settings.contentWidth - 680) < 0.1, "the 适中 width button restores the 680 pt column")

        // 8a3. Page lines use a real dropdown offering auto and every integer.
        let initialMenu = findView(identifier: "settings.lines.dropdown", as: DropdownChoiceControl.self)
        let initialLineChoices = initialMenu?.choiceValues ?? []
        check(initialMenu != nil && initialLineChoices.contains(0) && (1...16).allSatisfy(initialLineChoices.contains), "the line dropdown offers 自动 and every whole number 1…16 (got \(initialLineChoices))")
        let menuTitles = initialMenu?.makeMenu().items.map(\.title) ?? []
        check(menuTitles.contains("自动（最多 16 行）") && menuTitles.contains("1 行") && menuTitles.contains("16 行"), "the dropdown really builds an NSMenu with every line choice")
        initialMenu?.chooseForTesting(1)
        await pause(0.35)
        let oneLineHeight = controller.paginator?.paginationHeight ?? 0
        check(controller.settings.linesPerPage == 1 && abs(oneLineHeight - 23 * 1.8) < 0.05, "choosing 1 line caps the page to one line, not one glyph")
        if let engine = controller.paginator {
            let pages = engine.pageRanges(forSection: controller.sectionIndex)
            let tooShort = (0..<min(3, pages.count)).filter { index in
                (engine.pagePlainString(section: controller.sectionIndex, page: index) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count <= 1
            }
            check(!pages.isEmpty && tooShort.isEmpty, "each one-line page contains a complete line of text (pages checked: \(min(3, pages.count)))")
        } else {
            fail("missing paginator for one-line check")
        }
        if let menu = findView(identifier: "settings.lines.dropdown", as: DropdownChoiceControl.self)?.makeMenu(),
           let itemIndex = menu.items.firstIndex(where: { $0.title == "12 行" }) {
            // Drive the real NSMenuItem target/action (its callback hops to the
            // next main-loop turn so the menu can finish closing first).
            menu.performActionForItem(at: itemIndex)
        } else {
            fail("dropdown menu item 12 行 missing")
        }
        await pause(0.35)
        let cappedHeight = controller.paginator?.paginationHeight ?? 0
        check(controller.settings.linesPerPage == 12 && abs(cappedHeight - 12 * 23 * 1.8) < 0.05, "choosing 12 from the line dropdown caps the page to 12 lines (height \(cappedHeight))")
        findView(identifier: "settings.lines.dropdown", as: DropdownChoiceControl.self)?.chooseForTesting(15)
        await pause(0.35)
        let oddHeight = controller.paginator?.paginationHeight ?? 0
        check(controller.settings.linesPerPage == 15 && abs(oddHeight - 15 * 23 * 1.8) < 0.05, "an arbitrary odd choice (15) works without any restriction (height \(oddHeight))")
        let heightBeforeGrowing = window.frame.height
        findView(identifier: "settings.lines.dropdown", as: DropdownChoiceControl.self)?.chooseForTesting(19)
        await pause(0.65)
        let tallHeight = controller.paginator?.paginationHeight ?? 0
        check(controller.settings.linesPerPage == 19, "choosing 19 lines is accepted, although the previous window only fitted 16")
        check(abs(tallHeight - 19 * 23 * 1.8) < 0.05, "19-line choice lays out a full 19-line page (height \(tallHeight))")
        check(window.frame.height > heightBeforeGrowing + 80 && window.frame.height >= 936, "window grows automatically to honour 19 lines (\(heightBeforeGrowing) → \(window.frame.height))")
        check(controller.overlayMode == .typography, "typography panel stays open after automatic window growth")
        capture(name: "08c_typography_many_lines", backdrops: ["desktop": .desktop])
        check(findView(identifier: "settings.lines.dropdown", as: DropdownChoiceControl.self)?.selectedValue == 19, "the dropdown shows the selected manual value")
        findView(identifier: "settings.lines.dropdown", as: DropdownChoiceControl.self)?.chooseForTesting(0)
        await pause(0.35)
        let uncappedHeight = controller.paginator?.paginationHeight ?? 0
        check(controller.settings.linesPerPage == 0 && abs(uncappedHeight - root.effectivePageSize.height) < 0.05, "自动 lines fills the grown window's height")
        // Return to the standard medium window for the remaining screenshots.
        controller.applyWindowPreset(CGSize(width: 900, height: 820))
        await pause(0.55)

        // 8b. Dense case: smaller type + tight spacing leaves room for many
        // lines. Every integer up to the largest reachable value is offered
        // (wrapping to another row if needed), and even the top value works.
        var dense = controller.settings
        dense.fontSize = 20
        dense.lineHeight = 1.2
        dense.linesPerPage = 0
        controller.applySettings(dense)
        await pause(0.45)
        let denseMenu = findView(identifier: "settings.lines.dropdown", as: DropdownChoiceControl.self)
        let denseChoices = denseMenu?.choiceValues ?? []
        let denseMissing = (1...33).filter { !denseChoices.contains($0) }
        check(denseMissing.isEmpty, "with 20 pt / 1.2× spacing the dropdown offers every count 1…33, odd values included (missing: \(denseMissing))")
        capture(name: "08d_typography_dense_choices", backdrops: ["desktop": .desktop])
        denseMenu?.chooseForTesting(33)
        await pause(0.65)
        let denseHeight = controller.paginator?.paginationHeight ?? 0
        check(controller.settings.linesPerPage == 33 && abs(denseHeight - 33 * 20 * 1.2) < 0.05, "33 lines is a real 792 pt page at 20 pt / 1.2× (got \(denseHeight))")
        check(window.frame.height >= 941, "window grows to 942 pt for the 33-line page (window height \(window.frame.height))")
        // Return to the default typography and medium window.
        controller.resetTypography()
        await pause(0.4)
        controller.applyWindowPreset(CGSize(width: 900, height: 820))
        await pause(0.55)

        if let paperButton = findView(identifier: "settings.theme.paper", as: NSButton.self) {
            paperButton.performClick(nil)
        } else {
            fail("typography paper button not found")
        }
        await pause(0.4)
        capture(name: "09_typography_paper", backdrops: ["desktop": .desktop])
        check(controller.settings.theme == .paper, "the real typography button switches to paper")
        check(controller.overlayMode == .typography, "typography stays open while changing theme")
        check(controller.book?.title == "山谷里的灯" && controller.sectionIndex == 0, "changing theme preserves book and position")
        controller.closeOverlay()
        await pause(0.35)
        capture(name: "10_reading_paper", backdrops: ["desktop": .desktop])

        // 9a. Combined stress: new rounded typeface, larger type, wider line
        // spacing and a fixed 10-line page.
        var styled = controller.settings
        styled.fontFamily = .yuanti
        styled.fontSize = 30
        styled.lineHeight = 2.1
        styled.linesPerPage = 10
        controller.applySettings(styled)
        await pause(0.45)
        let styledHeight = controller.paginator?.paginationHeight ?? 0
        check(controller.settings.fontFamily == .yuanti && controller.settings.fontSize == 30 && abs(controller.settings.lineHeight - 2.1) < 0.001 && controller.settings.linesPerPage == 10, "combined typography settings are applied")
        check(abs(styledHeight - 10 * 30 * 2.1) < 0.05, "30 pt × 2.1 spacing × 10 lines gives a 630 pt page (got \(styledHeight))")
        check(controller.book?.title == "山谷里的灯" && controller.sectionIndex == 0, "combined typography keeps the reading position")
        capture(name: "10b_reading_paper_styled", backdrops: ["desktop": .desktop, "light": .light])
        controller.showTypography()
        await pause(0.4)
        capture(name: "10c_typography_paper_styled", backdrops: ["desktop": .desktop])
        controller.closeOverlay()
        await pause(0.35)

        // 9. Change font, size, width and window together.
        var paper = controller.settings
        paper.theme = .night
        paper.fontFamily = .heiti
        paper.fontSize = 28
        paper.lineHeight = 2.0
        paper.contentWidth = 560
        paper.linesPerPage = 0
        controller.applySettings(paper)
        await pause(0.4)
        root.showHUD(autoHideAfter: 30, animated: false)
        await pause(0.2)
        capture(name: "11_reading_night_hud", backdrops: ["desktop": .desktop])
        check(controller.overlayMode == nil && controller.book?.title == "山谷里的灯", "night reading state is intact")
        root.hideHUD(animated: false)
        controller.applyWindowPreset(CGSize(width: 760, height: 660))
        await pause(0.5)
        log("after preset: window=\(NSStringFromRect(window.frame)), pageGeometry=\(root.effectivePageSize)")
        controller.showLibrary()
        await pause(0.4)
        capture(name: "12_library_small_night", backdrops: ["desktop": .desktop])
        controller.closeOverlay()
        await pause(0.3)

        // 10. Fragile small window / default reset.
        controller.resetTypography()
        await pause(0.35)
        controller.applyWindowPreset(CGSize(width: 900, height: 820))
        await pause(0.5)
        check(controller.settings.theme == .frameless && controller.settings.fontFamily == .songti && controller.settings.fontSize == 23 && abs(controller.settings.lineHeight - 1.8) < 0.001 && controller.settings.framelessInk == .ivory && controller.settings.linesPerPage == 0 && abs(controller.settings.textOpacity - 1.0) < 0.001 && abs(controller.settings.contentWidth - 680) < 0.1, "reset restores default typography including ink, opacity, width and automatic lines")

        // 10b. Toggles for always-on-top and text selection.
        controller.toggleAlwaysOnTop()
        await pause(0.15)
        check(controller.settings.alwaysOnTop && window.level == .floating, "always-on-top raises the window level")
        controller.toggleAlwaysOnTop()
        await pause(0.15)
        check(!controller.settings.alwaysOnTop && window.level == .normal, "turning always-on-top off restores normal level")
        var selectSettings = controller.settings
        selectSettings.allowSelection = true
        controller.applySettings(selectSettings)
        await pause(0.2)
        check(root.pageView.isSelectable && root.pageView.acceptsFirstResponder, "allow-selection enables selecting in the page")
        selectSettings.allowSelection = false
        controller.applySettings(selectSettings)
        await pause(0.2)
        check(!root.pageView.isSelectable && !root.pageView.acceptsFirstResponder, "disabling selection restores click-to-turn reading")

        // 11. Help panel.
        controller.showHelp()
        await pause(0.4)
        capture(name: "13_help_frameless", backdrops: ["desktop": .desktop])
        controller.closeOverlay()
        await pause(0.3)

        // 12. Context menu contents.
        let menu = controller.makeContextMenu()
        let titles = menu?.items.map(\.title) ?? []
        log("context menu: \(titles.joined(separator: " | "))")
        check(titles.contains("上一页　　← / Shift + 空格") && titles.contains("书架") && titles.contains("底色"), "context menu exposes navigation, library and theme choices")

        // 13. Import several more formats to verify library rendering and state.
        let more = ["sample.mobi", "sample.azw3", "sample_zh.txt", "sample.fb2", "sample.pdf", "sample.docx", "sample.md", "sample.html", "sample.rtf", "sample_cp1252.mobi"].map { fixtures.appendingPathComponent($0) }
        for (idx, url) in more.enumerated() {
            controller.importAndOpen([url])
            await pause(0.75)
            let expectedTitles: [String: String] = [
                "sample.mobi": "灯塔与潮汐", "sample.azw3": "苔痕", "sample_zh.txt": "雨停之前", "sample.fb2": "白塔上的钟",
                "sample.pdf": "雨夜来客", "sample.docx": "纸上的河", "sample.md": "一盏慢灯", "sample.html": "风从海上来",
                "sample.rtf": "山茶花开的时候", "sample_cp1252.mobi": "The Lantern Keeper",
            ]
            check(controller.book?.title == expectedTitles[url.lastPathComponent], "imported \(url.lastPathComponent) → \(controller.book?.title ?? "nil")")
            if idx == 0 { capture(name: "14_mobi_frameless", backdrops: ["desktop": .desktop]) }
        }
        await pause(0.3)
        log("library titles: \(controller.store.library.map(\.title).joined(separator: " | "))")
        check(controller.store.state.books.count == 12 || controller.store.state.books.count == 11, "library contains guide plus imported books (count=\(controller.store.state.books.count))")
        controller.showLibrary()
        await pause(0.5)
        capture(name: "15_library_full", backdrops: ["desktop": .desktop])
        controller.closeOverlay()
        await pause(0.35)

        // 14. Unsupported + encrypted friendly notices.
        controller.importAndOpen([fixtures.appendingPathComponent("unsupported.kfx")])
        await pause(0.55)
        check(controller.overlayMode == .notice, "unsupported KFX shows a friendly notice instead of crashing")
        capture(name: "16_notice_kfx", backdrops: ["desktop": .desktop])
        let noticeButton = findView(identifier: "notice.primary", as: PillButton.self)
        let noticeClosed = noticeButton?.accessibilityPerformPress() ?? false
        await pause(0.4)
        check(noticeClosed && controller.overlayMode == nil, "activating the notice primary button returns to reading")
        controller.importAndOpen([fixtures.appendingPathComponent("sample_encrypted.azw")])
        await pause(0.55)
        check(controller.overlayMode == .notice, "DRM-protected AZW shows an encrypted notice")
        capture(name: "17_notice_drm", backdrops: ["desktop": .desktop])
        controller.closeOverlay()
        await pause(0.3)
        check(controller.book?.title == "The Lantern Keeper", "failed imports keep the current readable book")

        // 15. Reopen library books and verify position memory across books.
        if let epubEntry = controller.store.library.first(where: { $0.title == "山谷里的灯" }),
           let txtEntry = controller.store.library.first(where: { $0.title == "雨停之前" }) {
            controller.openBook(epubEntry)
            await pause(0.35)
            sendKey(49, chars: " ")
            await pause(0.4)
            let savedSection = controller.sectionIndex
            let savedPage = controller.pageIndex
            check(savedSection == 1, "Space through window event dispatch advances to the next chapter")
            controller.openBook(txtEntry)
            await pause(0.35)
            controller.openBook(epubEntry)
            await pause(0.35)
            check(controller.book?.title == "山谷里的灯" && controller.sectionIndex == savedSection && controller.pageIndex == savedPage, "reopening a book restores its saved section/page (\(savedSection)/\(savedPage))")
        }
        if let guideEntry = controller.store.library.first(where: { $0.isBuiltIn }) {
            controller.openBook(guideEntry)
            await pause(0.35)
            check(controller.sectionIndex == 0 && controller.pageIndex == 1, "reopening the guide restores section 0 page 2 (section=\(controller.sectionIndex), page=\(controller.pageIndex))")
            if let epubEntry = controller.store.library.first(where: { $0.title == "山谷里的灯" }) {
                controller.openBook(epubEntry)
                await pause(0.3)
            }
        }

        // 16. Persisted state on disk.
        controller.flushPendingChanges()
        await pause(0.35)
        let stateURL = controller.store.stateURL
        check(FileManager.default.fileExists(atPath: stateURL.path), "state.json is written to the data directory")
        let stateData = try Data(contentsOf: stateURL)
        let stateText = String(data: stateData, encoding: .utf8) ?? ""
        check(stateText.contains("\"lastBookID\""), "saved state records the last book")
        check(stateText.contains("\"framelessInk\"") && stateText.contains("\"linesPerPage\"") && stateText.contains("\"textOpacity\""), "saved state includes the new ink, line-count and opacity settings")
        // A genuine cold decode from disk (not the in-memory store): catches
        // date-strategy or schema mismatches that would reset the library on
        // the next launch.
        do {
            let reloaded = try BookStore(dataDir: controller.store.dataDir)
            let noUnreadableBackups = (try? FileManager.default.contentsOfDirectory(atPath: controller.store.dataDir.path))?.contains(where: { $0.hasPrefix("state.unreadable-") }) == false
            check(noUnreadableBackups, "reloading state creates no unreadable-backup file")
            check(reloaded.state.books.count == controller.store.state.books.count && reloaded.state.lastBookID == controller.store.state.lastBookID, "cold reload keeps all books and the last opened book")
            check(reloaded.settings == controller.settings, "cold reload keeps the typography settings")
            let originalPositions = controller.store.state.positions
            let positionsMatch = reloaded.state.positions.count == originalPositions.count && originalPositions.allSatisfy { id, position in
                guard let restored = reloaded.state.positions[id] else { return false }
                return restored.sectionIndex == position.sectionIndex && restored.characterOffset == position.characterOffset && abs(restored.progress - position.progress) < 0.000001
            }
            // Compare the reading location, not sub-second timestamp precision:
            // JSON stores ISO-8601 dates to the second.
            check(positionsMatch, "cold reload keeps saved reading positions")
            log("cold reload check: books=\(reloaded.state.books.count), last=\(reloaded.state.lastBookID ?? "nil"), settingsInk=\(reloaded.settings.framelessInk.rawValue)")
        } catch {
            fail("cold state reload failed: \(error)")
        }
        verifyLegacyDataMigration()
        log("state.json bytes: \(stateData.count)")
        log("ui summary: books=\(controller.store.state.books.count), current=\(controller.book?.title ?? "nil"), format=\(controller.book?.format ?? "nil"), pagesInSection=\(controller.currentPages.count), section=\(controller.sectionIndex), page=\(controller.pageIndex)")
        writeReport()
        await pause(0.2)
        NSApp.terminate(nil)
    }

    /// Pure filesystem verification of the upgrade path from the app's
    /// former default data-folder name to the new 吱吱 folder. The app's own
    /// data lives elsewhere during this test.
    private func verifyLegacyDataMigration() {
        let fm = FileManager.default
        let sandbox = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("zhizhi-migration-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: sandbox) }
        do {
            let old = sandbox.appendingPathComponent(BookStore.legacyDataDirectoryName, isDirectory: true)
            let oldBook = old.appendingPathComponent("Books/imported.book.json")
            try fm.createDirectory(at: oldBook.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bookBytes = Data("unchanged-book-cache".utf8)
            let stateBytes = Data("unchanged-settings-and-position".utf8)
            try bookBytes.write(to: oldBook)
            try stateBytes.write(to: old.appendingPathComponent("state.json"))

            let migrated = try BookStore.migrateLegacyDefaultDataIfNeeded(base: sandbox)
            let expected = sandbox.appendingPathComponent(BookStore.dataDirectoryName, isDirectory: true)
            check(migrated.standardizedFileURL == expected.standardizedFileURL, "legacy default folder is migrated to the new 吱吱 Application Support name")
            let migratedBook = try Data(contentsOf: expected.appendingPathComponent("Books/imported.book.json"))
            let migratedState = try Data(contentsOf: expected.appendingPathComponent("state.json"))
            check(!fm.fileExists(atPath: old.path) && migratedBook == bookBytes && migratedState == stateBytes, "migration moves the old library, settings and positions byte-for-byte without reimporting")

            let repeated = try BookStore.migrateLegacyDefaultDataIfNeeded(base: sandbox)
            check(repeated.standardizedFileURL == expected.standardizedFileURL && fm.fileExists(atPath: expected.appendingPathComponent("state.json").path), "migration is idempotent on later launches")

            // If a new-branded folder with real contents already exists, the
            // old folder must not overwrite or replace it.
            let both = sandbox.appendingPathComponent("both", isDirectory: true)
            let oldBoth = both.appendingPathComponent(BookStore.legacyDataDirectoryName, isDirectory: true)
            let newBoth = both.appendingPathComponent(BookStore.dataDirectoryName, isDirectory: true)
            try fm.createDirectory(at: oldBoth, withIntermediateDirectories: true)
            try fm.createDirectory(at: newBoth, withIntermediateDirectories: true)
            try Data("old".utf8).write(to: oldBoth.appendingPathComponent("marker"))
            try Data("new".utf8).write(to: newBoth.appendingPathComponent("marker"))
            let winner = try BookStore.migrateLegacyDefaultDataIfNeeded(base: both)
            let winnerMarker = try Data(contentsOf: newBoth.appendingPathComponent("marker"))
            check(winner.standardizedFileURL == newBoth.standardizedFileURL && winnerMarker == Data("new".utf8) && fm.fileExists(atPath: oldBoth.appendingPathComponent("marker").path), "an existing non-empty 吱吱 data folder always wins and the old folder is left untouched")
        } catch {
            fail("legacy migration test threw: \(error)")
        }
    }

    private func fixtureDirectoryURL() -> URL {
        if let env = ProcessInfo.processInfo.environment["ZHIZHI_FIXTURES_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env, isDirectory: true)
        }
        let cwd = FileManager.default.currentDirectoryPath
        let candidates = [
            URL(fileURLWithPath: cwd).appendingPathComponent("Tests/Fixtures", isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Tests/Fixtures", isDirectory: true),
        ]
        return candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) ?? candidates[0]
    }

    // MARK: - Snapshots

    enum Backdrop {
        case desktop
        case light
        case split
    }

    private func capture(name: String, backdrops: [String: Backdrop]) {
        let root = controller.root!
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        guard let cached = root.bitmapImageRepForCachingDisplay(in: root.bounds) else {
            fail("could not create bitmap for snapshot \(name)")
            return
        }
        root.cacheDisplay(in: root.bounds, to: cached)

        for (suffix, backdrop) in backdrops {
            let fileName = suffix.isEmpty ? "\(name).png" : "\(name)_\(suffix).png"
            let image = composite(cached: cached, backdrop: backdrop, pointSize: root.bounds.size)
            if let data = image.representation(using: .png, properties: [:]) {
                do {
                    try data.write(to: outputDir.appendingPathComponent(fileName), options: .atomic)
                } catch {
                    fail("could not write \(fileName): \(error)")
                }
            } else {
                fail("could not encode \(fileName)")
            }
        }
        log("snapshot \(name) [\(backdrops.keys.sorted().joined(separator: ", "))]")
    }

    private func composite(cached: NSBitmapImageRep, backdrop: Backdrop, pointSize: CGSize) -> NSBitmapImageRep {
        let pixelWidth = cached.pixelsWide
        let pixelHeight = cached.pixelsHigh
        let result = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        result.size = NSSize(width: pointSize.width, height: pointSize.height)
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: result)!
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let bounds = NSRect(x: 0, y: 0, width: pointSize.width, height: pointSize.height)
        drawBackdrop(backdrop, in: bounds)

        let cachedImage = NSImage(size: pointSize)
        cachedImage.addRepresentation(cached)
        cachedImage.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()
        return result
    }

    private func drawBackdrop(_ kind: Backdrop, in rect: NSRect) {
        let w = rect.width, h = rect.height
        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(rect: rect)
        clip.addClip()

        switch kind {
        case .desktop:
            // A calm dusk lake wallpaper: medium-dark teal, warm sun and hills.
            NSGradient(colors: [
                NSColor(srgbRed: 0.20, green: 0.30, blue: 0.40, alpha: 1),
                NSColor(srgbRed: 0.38, green: 0.51, blue: 0.59, alpha: 1),
                NSColor(srgbRed: 0.74, green: 0.63, blue: 0.53, alpha: 1),
            ])?.draw(in: rect, angle: 90)
            let sunRect = NSRect(x: w * 0.70, y: h * 0.57, width: w * 0.30, height: w * 0.30)
            NSGradient(colors: [
                NSColor(srgbRed: 1.0, green: 0.87, blue: 0.64, alpha: 0.64),
                NSColor(srgbRed: 1.0, green: 0.80, blue: 0.55, alpha: 0.0),
            ])?.draw(in: NSBezierPath(ovalIn: sunRect), relativeCenterPosition: .zero)
            let hillBack = NSBezierPath()
            hillBack.move(to: NSPoint(x: 0, y: 0))
            hillBack.line(to: NSPoint(x: 0, y: h * 0.24))
            hillBack.curve(to: NSPoint(x: w * 0.46, y: h * 0.36), controlPoint1: NSPoint(x: w * 0.16, y: h * 0.36), controlPoint2: NSPoint(x: w * 0.30, y: h * 0.28))
            hillBack.curve(to: NSPoint(x: w, y: h * 0.23), controlPoint1: NSPoint(x: w * 0.64, y: h * 0.46), controlPoint2: NSPoint(x: w * 0.82, y: h * 0.26))
            hillBack.line(to: NSPoint(x: w, y: 0))
            hillBack.close()
            NSColor(srgbRed: 0.12, green: 0.20, blue: 0.25, alpha: 0.72).setFill()
            hillBack.fill()
            let hillFront = NSBezierPath()
            hillFront.move(to: NSPoint(x: 0, y: 0))
            hillFront.line(to: NSPoint(x: 0, y: h * 0.10))
            hillFront.curve(to: NSPoint(x: w * 0.55, y: h * 0.16), controlPoint1: NSPoint(x: w * 0.2, y: h * 0.2), controlPoint2: NSPoint(x: w * 0.34, y: h * 0.08))
            hillFront.curve(to: NSPoint(x: w, y: h * 0.08), controlPoint1: NSPoint(x: w * 0.74, y: h * 0.21), controlPoint2: NSPoint(x: w * 0.86, y: h * 0.09))
            hillFront.line(to: NSPoint(x: w, y: 0))
            hillFront.close()
            NSColor(srgbRed: 0.075, green: 0.12, blue: 0.15, alpha: 0.9).setFill()
            hillFront.fill()
            // A few soft foreground leaves/blur shapes to mimic an imperfect desktop.
            for idx in 0..<4 {
                let circle = NSRect(x: w * (0.02 + Double(idx) * 0.026), y: h * (0.06 + Double(idx) * 0.012), width: w * 0.16, height: w * 0.16)
                NSColor(srgbRed: 0.17, green: 0.27, blue: 0.24, alpha: 0.33).setFill()
                NSBezierPath(ovalIn: circle).fill()
            }
        case .light:
            NSGradient(colors: [
                NSColor(srgbRed: 0.97, green: 0.93, blue: 0.87, alpha: 1),
                NSColor(srgbRed: 0.87, green: 0.91, blue: 0.92, alpha: 1),
                NSColor(srgbRed: 0.74, green: 0.83, blue: 0.89, alpha: 1),
            ])?.draw(in: rect, angle: 90)
            let bloom = NSRect(x: w * 0.08, y: h * 0.58, width: w * 0.64, height: w * 0.64)
            NSGradient(colors: [
                NSColor(srgbRed: 1.0, green: 0.96, blue: 0.85, alpha: 0.85),
                NSColor(srgbRed: 1.0, green: 0.93, blue: 0.82, alpha: 0.0),
            ])?.draw(in: NSBezierPath(ovalIn: bloom), relativeCenterPosition: .zero)
            let hill = NSBezierPath()
            hill.move(to: NSPoint(x: 0, y: 0))
            hill.line(to: NSPoint(x: 0, y: h * 0.11))
            hill.curve(to: NSPoint(x: w, y: h * 0.18), controlPoint1: NSPoint(x: w * 0.30, y: h * 0.27), controlPoint2: NSPoint(x: w * 0.68, y: h * 0.03))
            hill.line(to: NSPoint(x: w, y: 0))
            hill.close()
            NSColor(srgbRed: 0.65, green: 0.76, blue: 0.80, alpha: 0.48).setFill()
            hill.fill()
            let sun = NSBezierPath(ovalIn: NSRect(x: w * 0.72, y: h * 0.70, width: w * 0.13, height: w * 0.13))
            NSColor(srgbRed: 1.0, green: 0.88, blue: 0.67, alpha: 0.5).setFill()
            sun.fill()
        case .split:
            NSColor(srgbRed: 0.92, green: 0.88, blue: 0.82, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: w / 2, height: h).fill()
            NSColor(srgbRed: 0.10, green: 0.14, blue: 0.19, alpha: 1).setFill()
            NSRect(x: w / 2, y: 0, width: w / 2, height: h).fill()
            let band = NSRect(x: w * 0.36, y: 0, width: w * 0.28, height: h)
            NSGradient(colors: [
                NSColor(srgbRed: 0.94, green: 0.90, blue: 0.84, alpha: 1),
                NSColor(srgbRed: 0.78, green: 0.86, blue: 0.90, alpha: 1),
                NSColor(srgbRed: 0.28, green: 0.38, blue: 0.46, alpha: 1),
                NSColor(srgbRed: 0.10, green: 0.14, blue: 0.19, alpha: 1),
            ])?.draw(in: NSRect(x: w * 0.38, y: 0, width: w * 0.24, height: h), angle: 0)
            _ = band
            // A couple of mid-tone bands on each side.
            NSColor(srgbRed: 0.69, green: 0.56, blue: 0.44, alpha: 0.42).setFill()
            NSRect(x: w * 0.08, y: h * 0.28, width: w * 0.22, height: h * 0.12).fill()
            NSColor(srgbRed: 0.32, green: 0.45, blue: 0.55, alpha: 0.45).setFill()
            NSRect(x: w * 0.72, y: h * 0.32, width: w * 0.20, height: h * 0.10).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func writeReport() {
        let status = failures.isEmpty ? "PASS" : "FAIL"
        var lines: [String] = [
            "ZhiZhi in-process UI harness — \(status)",
            "failures: \(failures.count)",
            "",
        ]
        lines.append(contentsOf: logLines)
        if !failures.isEmpty {
            lines.append("")
            lines.append("FAILURES:")
            lines.append(contentsOf: failures.map { "  - \($0)" })
        }
        let text = lines.joined(separator: "\n") + "\n"
        try? text.write(to: outputDir.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
    }
}
