import AppKit
import ZhiZhiCore

enum ReaderMetrics {
    static let pageTopInset: CGFloat = 88
    static let pageBottomInset: CGFloat = 62
    static let topZoneHeight: CGFloat = 126
    static let hudHeight: CGFloat = 126
    static let minSideGap: CGFloat = 24
}

enum HUDCommand {
    case library
    case toc
    case search
    case typography
}

/// Root content view of the borderless window. It owns the canvas, page view,
/// hover HUD, transient status line, menu host and busy/drop curtain. In the
/// default frameless theme none of the chrome is painted unless summoned.
final class ReaderRootView: NSView {
    let themeBackground = ThemeBackgroundView()
    let pageView: ReaderPageView
    let dragHandle = DragHandleView()
    let topHUD = TopHUDView()
    let statusToast = StatusToastView()
    let overlayHost = OverlayHostView()
    let curtainView = CurtainView()

    var settings = ReaderSettings()
    private(set) var palette: UIPalette = .forTheme(.frameless)
    private(set) var effectivePageSize: CGSize = .zero
    private(set) var isHUDShown = false
    var hudEnabled = true

    var onHUDNeedsUpdate: (() -> Void)?
    var onHUDAction: ((HUDCommand) -> Void)?
    var onPageTurn: ((PageTurnIntent) -> Void)?
    var onKeyDown: ((NSEvent) -> Bool)?
    var onMenuProvider: (() -> NSMenu?)?
    var onPageGeometryChanged: ((CGSize) -> Void)?
    var onDragActivityChanged: ((Bool) -> Void)?

    private var hudTitle = ""
    private var hudProgress = 0.0
    private var hudHideWork: DispatchWorkItem?
    private var hudGeneration = 0
    private var overlayGeneration = 0
    private var statusWork: DispatchWorkItem?
    private var statusGeneration = 0
    private var mouseTrackingArea: NSTrackingArea?
    private var statusText = ""
    private var dragActive = false

    override init(frame frameRect: NSRect) {
        pageView = ReaderPageView(frame: .zero)
        super.init(frame: frameRect)
        autoresizingMask = [.width, .height]
        setAccessibilityIdentifier("reader.root")

        addSubview(themeBackground)
        addSubview(pageView)
        addSubview(dragHandle)
        addSubview(topHUD)
        addSubview(statusToast)
        addSubview(overlayHost)
        addSubview(curtainView)

        topHUD.isHidden = true
        topHUD.alphaValue = 0
        statusToast.isHidden = true

        pageView.onTurn = { [weak self] intent in
            guard let self = self else { return }
            if intent == .center {
                self.toggleHUD()
            } else {
                self.onPageTurn?(intent)
            }
        }
        pageView.onScrollTurn = { [weak self] intent in self?.onPageTurn?(intent) }
        pageView.onKey = { [weak self] event in self?.onKeyDown?(event) ?? false }
        pageView.onMenu = { [weak self] in self?.onMenuProvider?() }

        dragHandle.menuProvider = { [weak self] in self?.onMenuProvider?() }
        dragHandle.onDoubleClick = { [weak self] in self?.toggleHUD() }
        topHUD.menuProvider = { [weak self] in self?.onMenuProvider?() }
        topHUD.onLibrary = { [weak self] in self?.hudButtonTapped(.library) }
        topHUD.onTOC = { [weak self] in self?.hudButtonTapped(.toc) }
        topHUD.onSearch = { [weak self] in self?.hudButtonTapped(.search) }
        topHUD.onTypography = { [weak self] in self?.hudButtonTapped(.typography) }
        topHUD.update(title: "", progress: 0, palette: palette)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { false }

    // MARK: - Appearance and geometry

    func applyVisualSettings(_ newSettings: ReaderSettings) {
        settings = newSettings
        palette = UIPalette.forTheme(settings.theme)
        themeBackground.apply(theme: settings.theme)
        pageView.allowSelection = settings.allowSelection
        topHUD.update(title: hudTitle, progress: hudProgress, palette: palette)
        overlayHost.needsDisplay = true
        if !statusToast.isHidden, !statusText.isEmpty {
            statusToast.attributed = makeStatusAttr(statusText)
        }
        needsLayout = true
    }

    func updateHUD(bookTitle: String, progress: Double) {
        hudTitle = bookTitle
        hudProgress = min(max(progress, 0), 1)
        topHUD.update(title: hudTitle, progress: hudProgress, palette: palette)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let b = bounds
        themeBackground.frame = b
        dragHandle.frame = NSRect(x: 0, y: max(0, b.height - ReaderMetrics.topZoneHeight), width: b.width, height: ReaderMetrics.topZoneHeight)
        topHUD.frame = NSRect(x: 0, y: max(0, b.height - ReaderMetrics.hudHeight), width: b.width, height: ReaderMetrics.hudHeight)

        let desiredWidth = CGFloat(settings.contentWidth)
        let maxWidth = max(240, b.width - ReaderMetrics.minSideGap * 2)
        let pageWidth = floor(min(desiredWidth, maxWidth))
        let pageHeight = max(120, b.height - ReaderMetrics.pageTopInset - ReaderMetrics.pageBottomInset)
        let pageFrame = NSRect(
            x: floor((b.width - pageWidth) / 2),
            y: ReaderMetrics.pageBottomInset,
            width: pageWidth,
            height: pageHeight
        )
        if pageView.frame != pageFrame {
            pageView.frame = pageFrame
        }

        let toastWidth = min(max(240, b.width - 80), 760)
        statusToast.frame = NSRect(x: floor((b.width - toastWidth) / 2), y: 18, width: toastWidth, height: 24)
        overlayHost.frame = b
        curtainView.frame = b

        let newSize = CGSize(width: pageWidth, height: pageHeight)
        if abs(newSize.width - effectivePageSize.width) > 0.25 || abs(newSize.height - effectivePageSize.height) > 0.25 {
            effectivePageSize = newSize
            onPageGeometryChanged?(newSize)
        }
    }

    // MARK: - Pointer and keyboard input

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = mouseTrackingArea { removeTrackingArea(old) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        mouseTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard hudEnabled, overlayHost.isHidden, !dragActive else { return }
        let point = convert(event.locationInWindow, from: nil)
        let inTop = point.y >= bounds.height - ReaderMetrics.topZoneHeight
        if inTop {
            if !isHUDShown {
                onHUDNeedsUpdate?()
                showHUD(autoHideAfter: nil, animated: true)
            } else {
                cancelHUDHide()
            }
        } else if isHUDShown {
            scheduleHUDHide(after: 0.75)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if isHUDShown { scheduleHUDHide(after: 0.45) }
    }

    override func mouseDown(with event: NSEvent) {
        // Empty side/bottom margins behave like the window's own edge.
        window?.performDrag(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenuProvider?()
    }

    // MARK: - HUD lifecycle

    func setHUDEnabled(_ enabled: Bool) {
        hudEnabled = enabled
        if !enabled {
            hideHUD(animated: false)
        }
    }

    func showHUD(autoHideAfter delay: TimeInterval?, animated: Bool) {
        guard hudEnabled, overlayHost.isHidden, curtainView.isHidden else { return }
        cancelHUDHide()
        isHUDShown = true
        hudGeneration += 1
        topHUD.isHidden = false
        if animated, topHUD.alphaValue < 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            topHUD.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                topHUD.animator().alphaValue = 1
            }
        } else {
            topHUD.alphaValue = 1
        }
        if let delay = delay { scheduleHUDHide(after: delay) }
    }

    func hideHUD(animated: Bool) {
        cancelHUDHide()
        isHUDShown = false
        hudGeneration += 1
        let token = hudGeneration
        if animated, !topHUD.isHidden, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.22
                topHUD.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self = self, self.hudGeneration == token else { return }
                self.topHUD.isHidden = true
                self.topHUD.alphaValue = 1
            })
        } else {
            topHUD.isHidden = true
            topHUD.alphaValue = 1
        }
    }

    func toggleHUD() {
        guard hudEnabled else { return }
        if isHUDShown {
            hideHUD(animated: true)
        } else {
            onHUDNeedsUpdate?()
            showHUD(autoHideAfter: 7.0, animated: true)
        }
    }

    private func hudButtonTapped(_ command: HUDCommand) {
        hideHUD(animated: false)
        onHUDAction?(command)
    }

    private func cancelHUDHide() {
        hudHideWork?.cancel()
        hudHideWork = nil
    }

    private func scheduleHUDHide(after delay: TimeInterval) {
        cancelHUDHide()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isHUDShown else { return }
            if self.isMouseInTopZone() { return }
            self.hideHUD(animated: true)
        }
        hudHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func isMouseInTopZone() -> Bool {
        guard let window = window, window.isKeyWindow else { return false }
        let location = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return bounds.contains(location) && location.y >= bounds.height - ReaderMetrics.topZoneHeight
    }

    // MARK: - Overlay lifecycle

    func showOverlay(_ panel: OverlayPanel, animated: Bool) {
        overlayGeneration += 1
        overlayHost.setPanel(panel, palette: palette)
        overlayHost.isHidden = false
        overlayHost.frame = bounds
        overlayHost.needsLayout = true
        overlayHost.layoutSubtreeIfNeeded()
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            overlayHost.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.19
                overlayHost.animator().alphaValue = 1
            }
        } else {
            overlayHost.alphaValue = 1
        }
    }

    func replaceOverlay(_ panel: OverlayPanel) {
        overlayGeneration += 1
        overlayHost.setPanel(panel, palette: palette)
        overlayHost.isHidden = false
        overlayHost.alphaValue = 1
        overlayHost.layoutSubtreeIfNeeded()
    }

    func hideOverlay(animated: Bool) {
        guard !overlayHost.isHidden else { return }
        overlayGeneration += 1
        let token = overlayGeneration
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.16
                overlayHost.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self = self, self.overlayGeneration == token else { return }
                self.overlayHost.isHidden = true
                self.overlayHost.alphaValue = 1
                self.overlayHost.setPanel(nil, palette: self.palette)
            })
        } else {
            overlayHost.isHidden = true
            overlayHost.alphaValue = 1
            overlayHost.setPanel(nil, palette: palette)
        }
    }

    // MARK: - Status toast

    private func makeStatusAttr(_ text: String) -> NSAttributedString {
        palette.attributed(
            text,
            font: .ui(12.5, weight: .medium),
            color: palette.statusColor,
            kern: 0.35,
            lineBreak: .byTruncatingTail,
            alignment: .center,
            shadow: palette.statusShadow
        )
    }

    func showStatus(_ text: String, duration: TimeInterval = 1.8) {
        statusWork?.cancel()
        statusGeneration += 1
        let token = statusGeneration
        statusText = text
        statusToast.attributed = makeStatusAttr(text)
        statusToast.isHidden = false
        statusToast.alphaValue = 1
        needsLayout = true
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.statusGeneration == token else { return }
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                self.statusToast.isHidden = true
                return
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.36
                self.statusToast.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self = self, self.statusGeneration == token else { return }
                self.statusToast.isHidden = true
                self.statusToast.alphaValue = 1
            })
        }
        statusWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func hideStatus() {
        statusWork?.cancel()
        statusGeneration += 1
        statusToast.isHidden = true
        statusText = ""
    }

    // MARK: - Curtain

    func showCurtain(title: String, subtitle: String = "") {
        curtainView.show(title: title, subtitle: subtitle, palette: palette)
    }

    func hideCurtain() {
        curtainView.hide()
    }

    func setDragActive(_ active: Bool) {
        dragActive = active
        if active {
            hudEnabled = false
            hideHUD(animated: false)
            showCurtain(title: "松手，把书打开", subtitle: "吱吱会把它收进书架，下次打开还在。")
        } else {
            curtainView.hide()
            hudEnabled = true
        }
        onDragActivityChanged?(active)
    }
}
