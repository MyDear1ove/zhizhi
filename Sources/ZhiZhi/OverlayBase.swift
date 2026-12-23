import AppKit
import ZhiZhiCore

/// Full-window host for the reading menus. It is completely hidden while
/// reading, and fades in as a rounded, borderless sheet when summoned.
final class OverlayHostView: NSView {
    private(set) var palette: UIPalette = .forTheme(.frameless)
    private(set) var panel: OverlayPanel?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        alphaValue = 0
        setAccessibilityIdentifier("overlay.host")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }

    func setPanel(_ newPanel: OverlayPanel?, palette: UIPalette) {
        self.palette = palette
        panel?.removeFromSuperview()
        panel = newPanel
        if let newPanel = newPanel {
            addSubview(newPanel)
            newPanel.frame = bounds.insetBy(dx: 12, dy: 12)
            newPanel.needsLayout = true
            newPanel.layoutSubtreeIfNeeded()
        }
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        guard let panel = panel else { return }
        panel.frame = bounds.insetBy(dx: 12, dy: 12)
        panel.needsLayout = true
        panel.layoutSubtreeIfNeeded()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 12, dy: 12)
        guard rect.width > 10, rect.height > 10 else { return }
        let path = NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26)
        palette.overlayBG.setFill()
        path.fill()

        // A faint wash of accent in the top-left keeps the sheet from feeling
        // like a flat utility panel while staying completely borderless.
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let glow = NSRect(
            x: rect.minX - rect.width * 0.15,
            y: rect.maxY - rect.height * 0.38,
            width: rect.width * 0.75,
            height: rect.height * 0.52
        )
        let gradient = NSGradient(
            starting: palette.accent.withAlphaComponent(palette.isTransparent ? 0.055 : 0.04),
            ending: palette.accent.withAlphaComponent(0)
        )
        gradient?.draw(in: NSBezierPath(ovalIn: glow), relativeCenterPosition: .zero)
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Shared layout for every menu panel: a small tracked eyebrow, a large serif
/// title, one quiet subtitle, a word-based close action and a content area.
class OverlayPanel: NSView {
    let palette: UIPalette
    let contentView = FlippedView()
    var onClose: (() -> Void)?
    private let eyebrowLabel: TextBlockView
    private let titleLabel: TextBlockView
    private let subtitleLabel: TextBlockView
    private var closeButton: TextButton!
    let contentTop: CGFloat = 153
    let contentBottom: CGFloat = 28
    let contentSide: CGFloat = 48
    var contentHeight: CGFloat { max(0, bounds.height - contentTop - contentBottom) }
    var contentWidth: CGFloat { max(0, bounds.width - contentSide * 2) }

    init(
        palette: UIPalette,
        eyebrow: String,
        title: String,
        subtitle: String,
        onClose: @escaping () -> Void
    ) {
        self.palette = palette
        self.onClose = onClose
        self.eyebrowLabel = TextBlockView(attributed: palette.attributed(
            eyebrow,
            font: .ui(11.5, weight: .semibold),
            color: palette.accent,
            kern: 2.8,
            lineBreak: .byTruncatingTail
        ))
        self.titleLabel = TextBlockView(attributed: palette.attributed(
            title,
            font: .serif(38, weight: .semibold),
            color: palette.primary,
            kern: 0.5,
            lineBreak: .byTruncatingTail
        ))
        self.subtitleLabel = TextBlockView(attributed: palette.attributed(
            subtitle,
            font: .ui(13.5, weight: .regular),
            color: palette.secondary,
            kern: 0.15,
            lineBreak: .byTruncatingTail
        ))
        super.init(frame: .zero)
        setAccessibilityIdentifier("overlay.panel")

        closeButton = TextButton(
            title: "回到阅读",
            font: .ui(13, weight: .medium),
            color: palette.secondary,
            hoverColor: palette.primary,
            kern: 0.4,
            identifier: "overlay.close",
            toolTip: "收起这个面板，回到刚才读到的位置（Esc）",
            onClick: { [weak self] in self?.onClose?() }
        )

        addSubview(eyebrowLabel)
        eyebrowLabel.setAccessibilityIdentifier("overlay.eyebrow")
        addSubview(titleLabel)
        titleLabel.setAccessibilityIdentifier("overlay.title")
        addSubview(subtitleLabel)
        subtitleLabel.setAccessibilityIdentifier("overlay.subtitle")

        addSubview(closeButton)
        addSubview(contentView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        eyebrowLabel.frame = NSRect(x: contentSide + 2, y: 22, width: max(0, w - 220), height: 18)
        titleLabel.frame = NSRect(x: contentSide, y: 47, width: max(0, w - contentSide * 2), height: 56)
        subtitleLabel.frame = NSRect(x: contentSide + 2, y: 112, width: max(0, w - 200), height: 20)
        let closeSize = closeButton.intrinsicContentSize
        closeButton.frame = NSRect(x: w - contentSide - closeSize.width, y: 25, width: closeSize.width, height: closeSize.height)
        contentView.frame = NSRect(x: contentSide, y: contentTop, width: max(0, w - contentSide * 2), height: max(0, h - contentTop - contentBottom))
        layoutContent()
        contentView.needsLayout = true
        contentView.layoutSubtreeIfNeeded()
        panelDidLayout()
    }

    /// Override to position subviews inside `contentView`.
    func layoutContent() {}

    /// Called after the first layout pass, e.g. to scroll a list to the current chapter.
    func panelDidLayout() {}
}

// MARK: - Notice / error panel

final class NoticePanel: OverlayPanel {
    private let messageView: TextBlockView
    private let primaryButton: PillButton
    private let retryButton: TextButton

    init(
        palette: UIPalette,
        fileName: String,
        message: String,
        onClose: @escaping () -> Void,
        onOpenAnother: @escaping () -> Void
    ) {
        let messageAttr = palette.attributed(
            message,
            font: .serif(21, weight: .regular),
            color: palette.primary,
            lineHeight: 37,
            paragraphSpacing: 8
        )
        messageView = TextBlockView(attributed: messageAttr)
        messageView.setAccessibilityIdentifier("notice.message")
        primaryButton = PillButton(
            title: "回到阅读",
            fill: palette.pillFill,
            foreground: palette.pillText,
            identifier: "notice.primary",
            onClick: onClose
        )
        retryButton = TextButton(
            title: "换一本书试试…",
            font: .ui(14, weight: .medium),
            color: palette.secondary,
            hoverColor: palette.primary,
            identifier: "notice.retry",
            onClick: onOpenAnother
        )
        super.init(
            palette: palette,
            eyebrow: "没有打开",
            title: "这本书暂时打不开",
            subtitle: fileName.isEmpty ? "吱吱没能读完这个文件" : fileName,
            onClose: onClose
        )
        contentView.addSubview(messageView)
        contentView.addSubview(primaryButton)
        contentView.addSubview(retryButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutContent() {
        let w = contentView.bounds.width
        let h = contentView.bounds.height
        let messageY: CGFloat = 10
        let buttonsHeight: CGFloat = 46
        let messageHeight = max(40, min(TextBlockView.height(for: messageView.attributed, width: max(100, w - 4)), h - messageY - buttonsHeight - 22))
        messageView.frame = NSRect(x: 2, y: messageY, width: max(0, w - 4), height: messageHeight)
        let buttonY = max(messageY + messageHeight + 22, h - buttonsHeight)
        let primarySize = primaryButton.intrinsicContentSize
        primaryButton.frame = NSRect(x: 0, y: buttonY, width: primarySize.width, height: primarySize.height)
        let retrySize = retryButton.intrinsicContentSize
        retryButton.frame = NSRect(
            x: primaryButton.frame.maxX + 20,
            y: buttonY + (primarySize.height - retrySize.height) / 2,
            width: retrySize.width,
            height: retrySize.height
        )
    }
}
