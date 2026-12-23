import AppKit
import UniformTypeIdentifiers
import ZhiZhiCore

enum OverlayKind {
    case library
    case toc
    case search
    case typography
    case help
    case notice
}

private enum PageDirection {
    case forward
    case backward
    case none
}

struct HighlightRange {
    let sectionIndex: Int
    let range: NSRange
}

/// Owns the reading session: library, pagination position, settings, overlay
/// panels, file import and every command reachable from keys or menus.
@MainActor
final class ReaderController: NSObject, NSWindowDelegate {
    let store: BookStore
    var window: ReaderWindow!
    var root: ReaderRootView!
    var settings: ReaderSettings
    var paginator: Paginator?
    var book: EBook?
    var currentEntry: LibraryEntry?
    var sectionIndex = 0
    var pageIndex = 0
    var currentPages: [PageRange] = []
    var currentCharOffset = 0
    var overlayMode: OverlayKind?
    var searchQuery = ""
    private var highlight: HighlightRange?
    private var noticeFileName = ""
    private var noticeMessage = ""
    private(set) var isBusy = false
    private var geometryTask: Task<Void, Never>?
    private var hasAutoShownHUD = false

    init(store: BookStore) {
        self.store = store
        self.settings = store.settings
        super.init()
    }

    // MARK: - Launch and window

    func start(with pendingURLs: [URL] = [], showWelcomeHUD: Bool = true) {
        let hadBooks = store.state.books.contains(where: { !$0.isBuiltIn })
        let hadPositions = !store.state.positions.isEmpty
        let savedFrame = store.windowFrame
        let initialFrame = validatedFrame(savedFrame) ?? centeredFrame(size: CGSize(width: 900, height: 820))
        // A frame saved by an older build that is now below the minimum height
        // is replaced by the comfortable medium frame above. Persist the repair
        // so every later launch opens in the same place.
        if savedFrame != nil, validatedFrame(savedFrame) == nil { store.windowFrame = initialFrame }
        settings = store.settings
        root = ReaderRootView(frame: NSRect(origin: .zero, size: initialFrame.size))
        root.applyVisualSettings(settings)
        configureRootCallbacks()

        window = ReaderWindow(frame: initialFrame)
        window.contentView = root
        window.delegate = self
        window.onKeyDown = { [weak self] event in self?.handleKeyDown(event) ?? false }
        window.onDropURLs = { [weak self] urls in self?.importAndOpen(urls) }
        window.onDragActiveChanged = { [weak self] active in self?.dragActiveChanged(active) }
        window.level = settings.alwaysOnTop ? .floating : .normal

        root.frame = NSRect(origin: .zero, size: initialFrame.size)
        root.layoutSubtreeIfNeeded()
        root.onHUDNeedsUpdate = { [weak self] in self?.updateHUDContent() }

        // Choose last book, or the built-in guide on a fresh install.
        var entryToOpen: LibraryEntry?
        if let lastID = store.state.lastBookID, let candidate = store.entry(id: lastID), (try? store.loadBook(candidate)) != nil {
            entryToOpen = candidate
        } else if let candidate = store.library.first(where: { (try? store.loadBook($0)) != nil }) {
            entryToOpen = candidate
        }
        guard let initialEntry = entryToOpen ?? store.library.first else { return }
        openBook(initialEntry, showErrors: false)
        if !pendingURLs.isEmpty {
            window.makeKeyAndOrderFront(nil)
            importAndOpen(pendingURLs)
        } else {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(nil)
            if showWelcomeHUD, !hadBooks, !hadPositions, !hasAutoShownHUD, initialEntry.isBuiltIn {
                hasAutoShownHUD = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                    guard let self = self, self.book != nil, self.overlayMode == nil, !self.isBusy else { return }
                    self.root.onHUDNeedsUpdate?()
                    self.root.showHUD(autoHideAfter: 4.6, animated: true)
                }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureRootCallbacks() {
        root.onHUDNeedsUpdate = { [weak self] in self?.updateHUDContent() }
        root.onHUDAction = { [weak self] command in
            switch command {
            case .library: self?.showLibrary()
            case .toc: self?.showTOC()
            case .search: self?.showSearch()
            case .typography: self?.showTypography()
            }
        }
        root.onPageTurn = { [weak self] intent in
            switch intent {
            case .next: self?.nextPage()
            case .previous: self?.previousPage()
            case .center: self?.root.toggleHUD()
            }
        }
        root.onKeyDown = { [weak self] event in self?.handleKeyDown(event) ?? false }
        root.onMenuProvider = { [weak self] in self?.makeContextMenu() }
        root.onPageGeometryChanged = { [weak self] size in self?.pageGeometryChanged(size) }
        root.onDragActivityChanged = { [weak self] active in self?.dragActiveChanged(active) }
    }

    private func screenForWindow() -> NSScreen? {
        window?.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func centeredFrame(size: CGSize, on screen: NSScreen? = nil) -> CGRect {
        guard let visible = (screen ?? screenForWindow())?.visibleFrame else {
            return CGRect(x: 200, y: 120, width: size.width, height: size.height)
        }
        let w = min(size.width, max(560, visible.width - 24))
        let h = min(size.height, max(600, visible.height - 24))
        return CGRect(x: visible.midX - w / 2, y: visible.midY - h / 2, width: w, height: h).integral
    }

    private func validatedFrame(_ frame: CGRect?) -> CGRect? {
        guard let frame = frame, frame.width >= 560, frame.height >= 600, frame.width.isFinite, frame.height.isFinite else { return nil }
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.visibleFrame.intersects(frame) }) ?? NSScreen.main ?? screens.first else { return nil }
        let visible = screen.visibleFrame
        let w = min(frame.width, visible.width)
        let h = min(frame.height, visible.height)
        let x = min(max(frame.minX, visible.minX), visible.maxX - w)
        let y = min(max(frame.minY, visible.minY), visible.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h).integral
    }

    // MARK: - Window delegate

    func windowDidMove(_ notification: Notification) {
        guard let window = window else { return }
        store.windowFrame = window.frame
    }

    func windowDidResize(_ notification: Notification) {
        guard let window = window else { return }
        store.windowFrame = window.frame
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        root.layoutSubtreeIfNeeded()
        if overlayMode != nil, overlayMode != .notice {
            rebuildCurrentOverlay()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        root.needsLayout = true
    }

    // MARK: - Book state and persistence

    private var currentProgress: Double {
        computeProgress(section: sectionIndex, page: pageIndex)
    }

    private func computeProgress(section: Int, page: Int) -> Double {
        guard let book = book, let paginator = paginator, section >= 0, section < book.sections.count else { return 0 }
        let sectionWeight = book.sections[section].weight
        let renderedLength = max(1, paginator.attributedString(forSection: section).length)
        var fraction = Double(currentCharOffset) / Double(renderedLength)
        let pages = paginator.pageRanges(forSection: section)
        if section == book.sections.count - 1, !pages.isEmpty, page >= pages.count - 1 {
            fraction = 1.0
        }
        fraction = min(max(fraction, 0), 1)
        let before = book.weightBefore(section: section)
        let total = max(1, book.totalWeight)
        return min(max((Double(before) + fraction * Double(sectionWeight)) / Double(total), 0), 1)
    }

    private func persistPosition() {
        guard let entry = currentEntry, let book = book, sectionIndex >= 0, sectionIndex < book.sections.count else { return }
        let pos = ReadingPosition(
            sectionIndex: sectionIndex,
            characterOffset: currentCharOffset,
            progress: currentProgress,
            updatedAt: Date()
        )
        store.setPosition(pos, for: entry.id)
    }

    func flushPendingChanges() {
        persistPosition()
        store.flush()
    }

    private func updateHUDContent() {
        guard root != nil else { return }
        root.updateHUD(bookTitle: currentEntry?.title ?? "", progress: currentProgress)
    }

    /// Loads a library entry and restores its previous reading position.
    func openBook(_ entry: LibraryEntry, showErrors: Bool = true) {
        if currentEntry != nil { persistPosition() }
        let ebook: EBook
        do {
            ebook = try store.loadBook(entry)
        } catch {
            if showErrors {
                showNotice(fileName: entry.fileName.isEmpty ? entry.title : entry.fileName, message: friendlyMessage(error))
            }
            return
        }
        guard !ebook.sections.isEmpty else {
            if showErrors { showNotice(fileName: entry.fileName, message: "这本书里没有可以阅读的正文。") }
            return
        }
        root.layoutSubtreeIfNeeded()
        var geometry = root.effectivePageSize
        if geometry.width < 20 || geometry.height < 20 {
            let f = window.frame
            geometry = CGSize(
                width: min(CGFloat(settings.contentWidth), max(240, f.width - 48)),
                height: max(120, f.height - ReaderMetrics.pageTopInset - ReaderMetrics.pageBottomInset)
            )
        }
        let engine = Paginator(
            book: ebook,
            typography: Typography(settings: settings),
            width: geometry.width,
            height: geometry.height
        )
        book = ebook
        paginator = engine
        currentEntry = entry
        highlight = nil

        let saved = store.position(for: entry.id)
        var section = min(max(saved?.sectionIndex ?? 0, 0), ebook.sections.count - 1)
        var pages = engine.pageRanges(forSection: section)
        var remaining = section
        while pages.isEmpty, remaining + 1 < ebook.sections.count {
            remaining += 1
            pages = engine.pageRanges(forSection: remaining)
        }
        if pages.isEmpty {
            remaining = max(0, section - 1)
            pages = engine.pageRanges(forSection: remaining)
        }
        section = remaining
        sectionIndex = section
        currentPages = pages
        let offset = saved?.characterOffset ?? 0
        pageIndex = pages.isEmpty ? 0 : min(max(engine.pageIndex(forSection: section, offset: offset), 0), pages.count - 1)
        currentCharOffset = pages.isEmpty ? 0 : pages[pageIndex].start

        store.markOpened(id: entry.id)
        displayCurrentPage(animated: false, direction: .none)
        persistPosition()
        updateHUDContent()
    }

    // MARK: - Page display and navigation

    private func displayCurrentPage(animated: Bool, direction: PageDirection) {
        guard let engine = paginator, let book = book,
              sectionIndex >= 0, sectionIndex < book.sections.count,
              pageIndex >= 0, pageIndex < currentPages.count,
              var page = engine.pageAttributedString(section: sectionIndex, page: pageIndex) else { return }
        if let highlight = highlight, highlight.sectionIndex == sectionIndex {
            let pageRange = currentPages[pageIndex]
            let pageNSRange = NSRange(location: pageRange.start, length: pageRange.end - pageRange.start)
            let intersection = NSIntersectionRange(highlight.range, pageNSRange)
            if intersection.length > 0 {
                let local = NSRange(location: intersection.location - pageRange.start, length: intersection.length)
                if NSMaxRange(local) <= page.length {
                    let mutable = NSMutableAttributedString(attributedString: page)
                    let accent = root.palette.accent
                    mutable.addAttributes([
                        .backgroundColor: accent.withAlphaComponent(root.palette.isTransparent ? 0.26 : 0.20),
                        .underlineStyle: NSUnderlineStyle.thick.rawValue,
                        .underlineColor: accent.withAlphaComponent(0.8),
                    ], range: local)
                    page = mutable
                }
            }
        }
        root.pageView.setPage(page)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated, !reduceMotion {
            root.pageView.alphaValue = 0.3
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.17
                root.pageView.animator().alphaValue = 1.0
            }
        } else {
            root.pageView.alphaValue = 1.0
        }
        updateHUDContent()
    }

    private func showPageToast() {
        guard !root.isHUDShown, overlayMode == nil, let book = book else { return }
        let percent = Int((currentProgress * 100).rounded())
        let title = book.sections[sectionIndex].title
        let shortTitle = title.count > 12 ? String(title.prefix(12)) + "…" : title
        let text = "\(shortTitle)  ·  第 \(pageIndex + 1) / \(currentPages.count) 页  ·  全书 \(percent)%"
        root.showStatus(text, duration: 1.65)
    }

    func nextPage() {
        guard !isBusy, overlayMode == nil, let engine = paginator, let book = book else { return }
        if pageIndex + 1 < currentPages.count {
            pageIndex += 1
        } else {
            var nextSection = sectionIndex + 1
            var nextPages: [PageRange] = []
            while nextSection < book.sections.count {
                nextPages = engine.pageRanges(forSection: nextSection)
                if !nextPages.isEmpty { break }
                nextSection += 1
            }
            guard nextSection < book.sections.count, !nextPages.isEmpty else {
                root.showStatus("已经是最后一页了 · 按 ⌘L 打开书架", duration: 1.8)
                return
            }
            sectionIndex = nextSection
            currentPages = nextPages
            pageIndex = 0
        }
        highlight = nil
        currentCharOffset = currentPages[pageIndex].start
        displayCurrentPage(animated: true, direction: .forward)
        persistPosition()
        showPageToast()
    }

    func previousPage() {
        guard !isBusy, overlayMode == nil, let engine = paginator else { return }
        if pageIndex > 0 {
            pageIndex -= 1
        } else {
            var prevSection = sectionIndex - 1
            var prevPages: [PageRange] = []
            while prevSection >= 0 {
                prevPages = engine.pageRanges(forSection: prevSection)
                if !prevPages.isEmpty { break }
                prevSection -= 1
            }
            guard prevSection >= 0, !prevPages.isEmpty else {
                root.showStatus("已经是最前面了", duration: 1.4)
                return
            }
            sectionIndex = prevSection
            currentPages = prevPages
            pageIndex = prevPages.count - 1
        }
        highlight = nil
        currentCharOffset = currentPages[pageIndex].start
        displayCurrentPage(animated: true, direction: .backward)
        persistPosition()
        showPageToast()
    }

    func goTo(section: Int, offset: Int = 0, highlight newHighlight: HighlightRange? = nil, animated: Bool = true) {
        guard let engine = paginator, let book = book, section >= 0, section < book.sections.count else { return }
        let pages = engine.pageRanges(forSection: section)
        guard !pages.isEmpty else { return }
        sectionIndex = section
        currentPages = pages
        pageIndex = min(max(engine.pageIndex(forSection: section, offset: offset), 0), pages.count - 1)
        currentCharOffset = pages[pageIndex].start
        highlight = newHighlight
        displayCurrentPage(animated: animated, direction: .forward)
        persistPosition()
        showPageToast()
    }

    func goToBookStart() {
        guard overlayMode == nil, !isBusy else { return }
        goTo(section: 0, offset: 0, highlight: nil)
    }

    func goToBookEnd() {
        guard overlayMode == nil, !isBusy, let engine = paginator, let book = book else { return }
        var section = book.sections.count - 1
        var pages = engine.pageRanges(forSection: section)
        while pages.isEmpty, section > 0 {
            section -= 1
            pages = engine.pageRanges(forSection: section)
        }
        guard !pages.isEmpty else { return }
        let last = pages.count - 1
        goTo(section: section, offset: pages[last].start, highlight: nil)
    }

    // MARK: - Layout and settings

    private func pageGeometryChanged(_ size: CGSize) {
        geometryTask?.cancel()
        geometryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard let self = self, !Task.isCancelled, let engine = self.paginator else { return }
            let geometry = self.root.effectivePageSize
            if abs(engine.width - geometry.width) > 0.25 || abs(engine.height - geometry.height) > 0.25 {
                self.relayoutPreservingOffset()
            }
        }
    }

    private func relayoutPreservingOffset() {
        guard let engine = paginator, let book = book, sectionIndex >= 0, sectionIndex < book.sections.count else { return }
        root.layoutSubtreeIfNeeded()
        let geometry = root.effectivePageSize
        guard geometry.width > 10, geometry.height > 10 else { return }
        engine.update(typography: Typography(settings: settings), width: geometry.width, height: geometry.height)
        let anchor = currentCharOffset
        let pages = engine.pageRanges(forSection: sectionIndex)
        guard !pages.isEmpty else { return }
        currentPages = pages
        pageIndex = min(max(engine.pageIndex(forSection: sectionIndex, offset: anchor), 0), pages.count - 1)
        currentCharOffset = pages[pageIndex].start
        displayCurrentPage(animated: false, direction: .none)
        persistPosition()
    }

    func applySettings(_ newSettings: ReaderSettings) {
        guard newSettings != settings else {
            rebuildCurrentOverlayIfNeeded()
            return
        }
        settings = newSettings
        store.settings = newSettings
        window.level = newSettings.alwaysOnTop ? .floating : .normal
        root.applyVisualSettings(newSettings)
        root.layoutSubtreeIfNeeded()
        growWindowForChosenLinesIfNeeded(newSettings)
        root.layoutSubtreeIfNeeded()
        relayoutPreservingOffset()
        rebuildCurrentOverlayIfNeeded()
    }

    /// A page-line choice is a promise, not a hint. When the requested number
    /// of whole lines needs more vertical room than the current window offers,
    /// grow the window upward (inside the screen's usable area) before
    /// paginating. The typography picker only offers counts up to this ceiling
    /// for the current font and spacing, so every offered value is realisable.
    private func growWindowForChosenLinesIfNeeded(_ newSettings: ReaderSettings) {
        guard newSettings.linesPerPage > 0, let window = window else { return }
        let lineBox = max(1, CGFloat(newSettings.fontSize)) * max(1, CGFloat(newSettings.lineHeight))
        let neededPageHeight = CGFloat(newSettings.linesPerPage) * lineBox
        guard neededPageHeight > root.effectivePageSize.height + 0.75 else { return }
        let insets = ReaderMetrics.pageTopInset + ReaderMetrics.pageBottomInset
        let targetHeight = ceil(neededPageHeight + insets)
        guard targetHeight > window.frame.height + 0.5 else { return }
        guard let screen = screenForWindow() else { return }
        // centredFrame / the resize presets leave 24 pt of breathing room
        // between the window and the usable desktop; never exceed that.
        let maximumHeight = max(600, screen.visibleFrame.height - 24)
        guard targetHeight <= maximumHeight + 0.01 else { return }
        var frame = window.frame
        let oldTop = frame.maxY
        frame.size.height = targetHeight
        frame.origin.y = oldTop - targetHeight
        guard let fitted = validatedFrame(frame) else { return }
        window.setFrame(fitted, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        store.windowFrame = window.frame
    }

    func adjustFontSize(by delta: Int) {
        var next = settings
        next.fontSize = next.steppedFontSize(by: delta)
        applySettings(next)
    }

    func resetTypography() {
        applySettings(ReaderSettings())
    }

    func setTheme(_ theme: ThemeName) {
        var next = settings
        next.theme = theme
        applySettings(next)
    }

    func toggleAlwaysOnTop() {
        var next = settings
        next.alwaysOnTop.toggle()
        applySettings(next)
    }

    func toggleAllowSelection() {
        var next = settings
        next.allowSelection.toggle()
        applySettings(next)
    }

    func applyWindowPreset(_ size: CGSize) {
        let frame = centeredFrame(size: size)
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        store.windowFrame = window.frame
        root.layoutSubtreeIfNeeded()
        relayoutPreservingOffset()
        rebuildCurrentOverlayIfNeeded()
    }

    func recenterWindow() {
        guard let window = window else { return }
        let frame = centeredFrame(size: window.frame.size)
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        store.windowFrame = window.frame
        root.layoutSubtreeIfNeeded()
        relayoutPreservingOffset()
        rebuildCurrentOverlayIfNeeded()
    }

    // MARK: - Overlay panels

    private func focusOverlayIfNeeded() {
        guard let mode = overlayMode else {
            window.makeFirstResponder(nil)
            return
        }
        if mode == .search, let panel = root.overlayHost.panel as? SearchPanel {
            window.makeFirstResponder(panel.searchField)
        } else {
            window.makeFirstResponder(nil)
        }
    }

    private func openOverlay(_ mode: OverlayKind) {
        guard !isBusy, overlayMode == nil, book != nil else { return }
        overlayMode = mode
        if mode != .search { searchQuery = "" }
        root.hideStatus()
        root.setHUDEnabled(false)
        let panel = makePanel(for: mode)
        root.showOverlay(panel, animated: true)
        DispatchQueue.main.async { [weak self] in self?.focusOverlayIfNeeded() }
    }

    func closeOverlay() {
        guard overlayMode != nil else { return }
        overlayMode = nil
        searchQuery = ""
        noticeMessage = ""
        root.hideOverlay(animated: true)
        root.setHUDEnabled(true)
        window.makeFirstResponder(nil)
    }

    private func rebuildCurrentOverlayIfNeeded() {
        guard let mode = overlayMode, mode != .notice else { return }
        rebuildCurrentOverlay()
    }

    private func rebuildCurrentOverlay() {
        guard let mode = overlayMode, mode != .notice, book != nil else { return }
        let panel = makePanel(for: mode)
        root.replaceOverlay(panel)
        focusOverlayIfNeeded()
    }

    private func makePanel(for mode: OverlayKind) -> OverlayPanel {
        switch mode {
        case .library: return makeLibraryPanel()
        case .toc: return makeTOCPanel()
        case .search: return makeSearchPanel()
        case .typography: return makeTypographyPanel()
        case .help: return makeHelpPanel()
        case .notice: return makeNoticePanel()
        }
    }

    private func makeLibraryPanel() -> OverlayPanel {
        let items = store.library.map { entry -> LibraryPanelItem in
            let progress: Double
            if entry.id == currentEntry?.id {
                progress = currentProgress
            } else {
                progress = store.position(for: entry.id)?.progress ?? 0
            }
            return LibraryPanelItem(entry: entry, progress: progress, isCurrent: entry.id == currentEntry?.id)
        }
        return LibraryPanel(
            palette: root.palette,
            items: items,
            onOpen: { [weak self] entry in
                guard let self = self else { return }
                self.closeOverlay()
                self.openBook(entry)
            },
            onOpenFile: { [weak self] in self?.openFilePanel() },
            onClose: { [weak self] in self?.closeOverlay() }
        )
    }

    private func makeTOCPanel() -> OverlayPanel {
        guard let book = book else { return makeNoticePanel() }
        let items: [TOCPanelItem] = book.sections.enumerated().compactMap { index, section in
            guard section.inTOC else { return nil }
            return TOCPanelItem(sectionIndex: index, title: section.title, isCurrent: index == sectionIndex)
        }
        return TOCPanel(
            palette: root.palette,
            bookTitle: currentEntry?.title ?? book.title,
            items: items.isEmpty ? [TOCPanelItem(sectionIndex: sectionIndex, title: book.sections[sectionIndex].title, isCurrent: true)] : items,
            onSelect: { [weak self] section in
                guard let self = self else { return }
                self.closeOverlay()
                self.goTo(section: section, offset: 0, highlight: nil, animated: true)
                self.root.showStatus("翻到 · \(book.sections[section].title)", duration: 1.5)
            },
            onClose: { [weak self] in self?.closeOverlay() }
        )
    }

    private func makeSearchPanel() -> OverlayPanel {
        SearchPanel(
            palette: root.palette,
            bookTitle: currentEntry?.title ?? book?.title ?? "",
            initialQuery: searchQuery,
            onSearch: { [weak self] query in
                guard let self = self else { return [] }
                self.searchQuery = query
                return self.performSearch(query)
            },
            onSelect: { [weak self] hit in self?.selectSearchHit(hit) },
            onClose: { [weak self] in self?.closeOverlay() }
        )
    }

    private func makeTypographyPanel() -> OverlayPanel {
        TypographyPanel(
            palette: root.palette,
            settings: settings,
            windowFrame: window.frame,
            onChange: { [weak self] next in self?.applySettings(next) },
            onWindowPreset: { [weak self] size in self?.applyWindowPreset(size) },
            onRecenter: { [weak self] in self?.recenterWindow() },
            onReset: { [weak self] in self?.resetTypography() },
            onClose: { [weak self] in self?.closeOverlay() }
        )
    }

    private func makeHelpPanel() -> OverlayPanel {
        HelpPanel(palette: root.palette, onClose: { [weak self] in self?.closeOverlay() })
    }

    private func makeNoticePanel() -> OverlayPanel {
        NoticePanel(
            palette: root.palette,
            fileName: noticeFileName,
            message: noticeMessage.isEmpty ? "吱吱没能读完这个文件。" : noticeMessage,
            onClose: { [weak self] in self?.closeOverlay() },
            onOpenAnother: { [weak self] in
                guard let self = self else { return }
                self.closeOverlay()
                self.openFilePanel()
            }
        )
    }

    func showLibrary() { openOverlay(.library) }
    func showTOC() { openOverlay(.toc) }

    func showSearch() {
        searchQuery = ""
        openOverlay(.search)
    }

    func showTypography() { openOverlay(.typography) }
    func showHelp() { openOverlay(.help) }

    private func performSearch(_ query: String) -> [SearchHit] {
        guard let paginator = paginator else { return [] }
        return BookSearcher.search(paginator: paginator, query: query, limit: 80)
    }

    private func selectSearchHit(_ hit: SearchHit) {
        let range = NSRange(location: hit.offset, length: hit.length)
        closeOverlay()
        goTo(
            section: hit.sectionIndex,
            offset: hit.offset,
            highlight: HighlightRange(sectionIndex: hit.sectionIndex, range: range),
            animated: true
        )
        root.showStatus("找到 · \(hit.sectionTitle)", duration: 1.6)
    }

    private func showNotice(fileName: String, message: String) {
        noticeFileName = fileName
        noticeMessage = message
        overlayMode = .notice
        searchQuery = ""
        root.hideStatus()
        root.setHUDEnabled(false)
        let panel = makeNoticePanel()
        root.showOverlay(panel, animated: true)
        window.makeFirstResponder(nil)
    }

    // MARK: - Opening files and importing

    func openFilePanel() {
        guard !isBusy, let window = window else { return }
        let panel = NSOpenPanel()
        panel.title = "打开一本书"
        panel.message = "选一本电子书，吱吱会把它收进书架。"
        panel.prompt = "打开"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsOtherFileTypes = true
        let types = BookLoader.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        if !types.isEmpty { panel.allowedContentTypes = types }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self = self, response == .OK else { return }
            let urls = panel.urls
            guard !urls.isEmpty else { return }
            self.closeOverlay()
            self.importAndOpen(urls)
        }
    }

    func handleOpenURLsFromSystem(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if isBusy {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.handleOpenURLsFromSystem(urls) }
            return
        }
        importAndOpen(urls)
    }

    func importAndOpen(_ urls: [URL]) {
        let files = urls.filter { url in
            guard url.isFileURL else { return false }
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }
        guard !isBusy, let firstURL = files.first else { return }
        isBusy = true
        overlayMode = nil
        searchQuery = ""
        noticeMessage = ""
        root.hideStatus()
        root.hideOverlay(animated: false)
        root.setHUDEnabled(false)
        root.showCurtain(title: "正在打开…", subtitle: firstURL.lastPathComponent)
        window.makeFirstResponder(nil)

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            var openedEntry: LibraryEntry?
            var succeeded = 0
            var duplicates = 0
            var firstError: Error?

            for (index, url) in files.enumerated() {
                if index == 0 {
                    // The curtain already carries the first filename. For batches
                    // show quiet progress in the same words-only surface.
                } else {
                    self.root.showCurtain(title: "正在打开…", subtitle: "\(url.lastPathComponent)（\(index + 1) / \(files.count)）")
                }
                do {
                    let outcome = try await self.importOne(url: url)
                    succeeded += 1
                    if outcome.alreadyExisted { duplicates += 1 }
                    if openedEntry == nil { openedEntry = outcome.entry }
                } catch {
                    if firstError == nil { firstError = error }
                }
            }

            self.isBusy = false
            self.root.hideCurtain()
            self.root.setHUDEnabled(true)

            if let entry = openedEntry {
                self.openBook(entry)
                if files.count == 1 {
                    if duplicates > 0 {
                        self.root.showStatus("《\(entry.title)》已经在书架里 · 已打开", duration: 2.0)
                    } else {
                        self.root.showStatus("已收进书架 · 《\(entry.title)》", duration: 2.0)
                    }
                } else if succeeded > 1 {
                    self.root.showStatus("已打开《\(entry.title)》 · 共读了 \(files.count) 本，成功 \(succeeded) 本", duration: 2.5)
                } else if firstError != nil {
                    self.root.showStatus("已打开《\(entry.title)》 · 另有 1 本没能读入", duration: 2.5)
                } else {
                    self.root.showStatus("已收进书架 · 《\(entry.title)》", duration: 2.0)
                }
            } else if let error = firstError {
                self.showNotice(fileName: files.count == 1 ? firstURL.lastPathComponent : "选中的 \(files.count) 个文件", message: self.friendlyMessage(error))
            }
        }
    }

    private struct ImportOutcome {
        let entry: LibraryEntry
        let alreadyExisted: Bool
    }

    private func importOne(url: URL) async throws -> ImportOutcome {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BookError.unreadable("读不到「\(url.lastPathComponent)」。请确认文件还在原来的位置，并且吱吱有权限读取它。")
        }
        let id = BookStore.identifier(for: data)
        let fileName = url.lastPathComponent
        let existed = store.entry(id: id) != nil
        if existed, let existing = store.entry(id: id), (try? store.loadBook(existing)) != nil {
            return ImportOutcome(entry: existing, alreadyExisted: true)
        }
        let ebook: EBook
        do {
            ebook = try await Task.detached(priority: .userInitiated) {
                try BookLoader.load(data: data, fileName: fileName)
            }.value
        } catch let error as BookError {
            throw error
        } catch {
            throw BookError.corrupted("「\(fileName)」无法解析，文件可能已损坏。")
        }
        if let error = validate(ebook: ebook) {
            throw error
        }
        do {
            let added = try store.addBook(ebook, id: id, fileName: fileName, originalPath: url.path)
            guard let entry = store.entry(id: id) else {
                throw BookError.unreadable("书已经读完，但没能在书架里找到它。请再试一次。")
            }
            return ImportOutcome(entry: entry, alreadyExisted: !added)
        } catch let error as BookError {
            throw error
        } catch {
            throw BookError.unreadable("书读完了，但没能保存到「吱吱」的资料文件夹。请检查磁盘空间后再试。")
        }
    }

    private func validate(ebook: EBook) -> BookError? {
        if ebook.sections.isEmpty { return .empty("这本书里没有找到可以阅读的正文。") }
        let readable = ebook.sections.contains { section in
            !section.blocks.isEmpty || (section.showsTitle && !section.title.isEmpty)
        }
        if !readable { return .empty("这本书里没有找到可以阅读的文字。") }
        return nil
    }

    private func friendlyMessage(_ error: Error) -> String {
        if let bookError = error as? BookError {
            return bookError.errorDescription ?? "这个文件无法作为电子书打开。"
        }
        if let zipError = error as? ZipError {
            return "这本电子书无法解开：\(zipError.localizedDescription)"
        }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain { return "没能打开这个文件。请确认它还在原处、没有损坏，然后再试一次。" }
        return "没能打开这个文件：\(error.localizedDescription)"
    }

    private func dragActiveChanged(_ active: Bool) {
        // If a drag is cancelled or leaves the window, the curtain is hidden by
        // the root view. Nothing else is needed while idle; importing resets
        // the busy flag after each batch.
    }

    // MARK: - Keyboard

    func handleKeyDown(_ event: NSEvent) -> Bool {
        if isBusy { return true }
        let commandModifiers = event.modifierFlags.intersection([.command, .control, .option])
        if !commandModifiers.isEmpty { return false }
        if overlayMode != nil {
            if event.keyCode == 53 {
                closeOverlay()
            }
            return true
        }
        let shift = event.modifierFlags.contains(.shift)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch event.keyCode {
        case 49: // Space
            if shift { previousPage() } else { nextPage() }
            return true
        case 123, 126: // Left, Up
            previousPage()
            return true
        case 124, 125: // Right, Down
            nextPage()
            return true
        case 116: // Page Up
            previousPage()
            return true
        case 121: // Page Down
            nextPage()
            return true
        case 115: // Home
            goToBookStart()
            return true
        case 119: // End
            goToBookEnd()
            return true
        case 48: // Tab
            root.toggleHUD()
            return true
        case 53: // Esc
            if root.isHUDShown { root.hideHUD(animated: true) }
            return true
        default:
            switch chars {
            case "j":
                nextPage()
                return true
            case "k":
                previousPage()
                return true
            case "=", "+":
                adjustFontSize(by: 1)
                return true
            case "-":
                adjustFontSize(by: -1)
                return true
            default:
                return false
            }
        }
    }

    // MARK: - Context menu

    func makeContextMenu() -> NSMenu? {
        guard !isBusy, overlayMode == nil else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false

        func add(_ title: String, action: Selector, target: AnyObject, state: NSControl.StateValue = .off) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            item.state = state
            menu.addItem(item)
            return item
        }

        if settings.allowSelection, root.pageView.selectedRange().length > 0 {
            let copy = NSMenuItem(title: "拷贝所选文字", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            copy.target = nil
            menu.addItem(copy)
            menu.addItem(.separator())
        }

        let previous = NSMenuItem(title: "上一页　　← / Shift + 空格", action: #selector(contextPrevious), keyEquivalent: "")
        previous.target = self
        previous.isEnabled = !(sectionIndex == 0 && pageIndex == 0)
        menu.addItem(previous)

        let next = NSMenuItem(title: "下一页　　→ / 空格", action: #selector(contextNext), keyEquivalent: "")
        next.target = self
        let atEnd: Bool = {
            guard let book = book else { return true }
            return sectionIndex == book.sections.count - 1 && pageIndex == currentPages.count - 1
        }()
        next.isEnabled = !atEnd
        menu.addItem(next)

        menu.addItem(.separator())
        _ = add("书架", action: #selector(contextLibrary), target: self)
        _ = add("目录", action: #selector(contextTOC), target: self)
        _ = add("搜索…", action: #selector(contextSearch), target: self)
        _ = add("排版…", action: #selector(contextTypography), target: self)
        _ = add("使用与格式…", action: #selector(contextHelp), target: self)

        menu.addItem(.separator())
        let appearanceItem = NSMenuItem(title: "底色", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu()
        for theme in ThemeName.allCases {
            let item = NSMenuItem(title: theme.displayName, action: #selector(contextSetTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            item.state = settings.theme == theme ? .on : .off
            appearanceMenu.addItem(item)
        }
        appearanceItem.submenu = appearanceMenu
        menu.addItem(appearanceItem)

        _ = add("保持在最前", action: #selector(contextToggleAlwaysOnTop), target: self, state: settings.alwaysOnTop ? .on : .off)
        _ = add("允许选择文字", action: #selector(contextToggleSelection), target: self, state: settings.allowSelection ? .on : .off)
        _ = add("窗口居中", action: #selector(contextRecenter), target: self)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出吱吱", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    @objc private func contextPrevious() { previousPage() }
    @objc private func contextNext() { nextPage() }
    @objc private func contextLibrary() { root.hideHUD(animated: false); showLibrary() }
    @objc private func contextTOC() { root.hideHUD(animated: false); showTOC() }
    @objc private func contextSearch() { root.hideHUD(animated: false); showSearch() }
    @objc private func contextTypography() { root.hideHUD(animated: false); showTypography() }
    @objc private func contextHelp() { root.hideHUD(animated: false); showHelp() }
    @objc private func contextSetTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let theme = ThemeName(rawValue: raw) else { return }
        setTheme(theme)
    }
    @objc private func contextToggleAlwaysOnTop() { toggleAlwaysOnTop() }
    @objc private func contextToggleSelection() { toggleAllowSelection() }
    @objc private func contextRecenter() { recenterWindow() }
}
