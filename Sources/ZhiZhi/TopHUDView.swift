import AppKit
import ZhiZhiCore

private final class HUDWashView: NSView {
    private var palette: UIPalette = .forTheme(.frameless)

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(_ palette: UIPalette) {
        self.palette = palette
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let top = palette.hudWashTop
        let bottom = top.withAlphaComponent(0)
        NSGradient(starting: top, ending: bottom)?.draw(
            from: NSPoint(x: bounds.midX, y: 0),
            to: NSPoint(x: bounds.midX, y: bounds.height),
            options: []
        )
    }
}

/// A narrow, normally-invisible strip of words that appears when the pointer
/// visits the top of the reading window (or Tab is pressed). It contains only
/// text: no boxed toolbar, no borders. When idle it disappears completely.
final class TopHUDView: NSView {
    var onLibrary: (() -> Void)?
    var onTOC: (() -> Void)?
    var onSearch: (() -> Void)?
    var onTypography: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?

    private let washView = HUDWashView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let progressLabel = NSTextField(labelWithString: "")
    private var buttons: [TextButton] = []
    private var palette: UIPalette = .forTheme(.frameless)
    private var lastTheme: ThemeName?
    private var titleText = ""
    private var progressValue = 0.0
    private let buttonSpacing: CGFloat = 15
    private let rightInset: CGFloat = 28
    private let progressGap: CGFloat = 13

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(washView)
        for label in [titleLabel, progressLabel] {
            label.isEditable = false
            label.isSelectable = false
            label.isBordered = false
            label.drawsBackground = false
            label.lineBreakMode = .byTruncatingTail
            label.cell?.lineBreakMode = .byTruncatingTail
            label.cell?.usesSingleLineMode = true
            label.cell?.isScrollable = false
            addSubview(label)
        }
        titleLabel.setAccessibilityIdentifier("hud.title")
        progressLabel.setAccessibilityIdentifier("hud.progress")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(title: String, progress: Double, palette: UIPalette) {
        self.titleText = title
        self.progressValue = min(max(progress, 0), 1)
        self.palette = palette
        washView.apply(palette)
        applyLabelText()
        if lastTheme != palette.theme || buttons.isEmpty {
            lastTheme = palette.theme
            rebuildButtons()
        }
        needsLayout = true
    }

    private func applyLabelText() {
        let result = NSMutableAttributedString()
        result.append(palette.attributed(
            "吱吱",
            font: .ui(13.5, weight: .semibold),
            color: palette.hudAccent,
            kern: 1.6,
            lineBreak: .byClipping,
            shadow: palette.hudShadow
        ))
        result.append(palette.attributed(
            "   \(titleText)",
            font: .ui(13.5, weight: .medium),
            color: palette.hudPrimary,
            kern: 0.1,
            lineBreak: .byTruncatingTail,
            shadow: palette.hudShadow
        ))
        titleLabel.attributedStringValue = result
        titleLabel.lineBreakMode = .byTruncatingTail

        let percent = Int((progressValue * 100).rounded())
        progressLabel.attributedStringValue = palette.attributed(
            "\(percent)%",
            font: .mono(12.5, weight: .medium),
            color: palette.hudSecondary,
            lineBreak: .byClipping,
            alignment: .right,
            shadow: palette.hudShadow
        )
    }

    private func rebuildButtons() {
        for button in buttons { button.removeFromSuperview() }
        buttons.removeAll()

        func make(_ title: String, _ id: String, _ action: @escaping () -> Void) -> TextButton {
            let button = TextButton(
                title: title,
                font: .ui(13.5, weight: .medium),
                color: palette.hudSecondary,
                hoverColor: palette.hudPrimary,
                shadow: palette.hudShadow,
                kern: 0.3,
                identifier: id,
                onClick: action
            )
            addSubview(button)
            return button
        }

        buttons = [
            make("书架", "hud.library") { [weak self] in self?.onLibrary?() },
            make("目录", "hud.toc") { [weak self] in self?.onTOC?() },
            make("搜索", "hud.search") { [weak self] in self?.onSearch?() },
            make("排版", "hud.typography") { [weak self] in self?.onTypography?() },
        ]
        needsLayout = true
    }

    override func layout() {
        super.layout()
        washView.frame = bounds
        guard !buttons.isEmpty else { return }
        let sizes = buttons.map { $0.intrinsicContentSize }
        let totalButtonsWidth = sizes.reduce(0) { $0 + $1.width } + buttonSpacing * CGFloat(max(0, buttons.count - 1))
        var x = bounds.width - rightInset - totalButtonsWidth
        let buttonY: CGFloat = 16
        for (button, size) in zip(buttons, sizes) {
            button.frame = NSRect(x: x, y: buttonY, width: size.width, height: size.height)
            x += size.width + buttonSpacing
        }
        let buttonsStart = bounds.width - rightInset - totalButtonsWidth
        let progressWidth: CGFloat = 42
        progressLabel.frame = NSRect(
            x: buttonsStart - progressGap - progressWidth,
            y: buttonY + 2,
            width: progressWidth,
            height: 20
        )
        let titleX: CGFloat = 34
        let titleMaxX = progressLabel.frame.minX - 14
        titleLabel.frame = NSRect(x: titleX, y: buttonY + 1, width: max(0, titleMaxX - titleX), height: 22)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden else { return nil }
        let local = convert(point, from: superview)
        for button in buttons where button.frame.contains(local) {
            return button
        }
        return nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }
}
