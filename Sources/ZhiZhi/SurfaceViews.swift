import AppKit
import ZhiZhiCore

/// Paints the optional rounded paper/night backdrop. The default frameless
/// theme draws nothing here at all, leaving the desktop visible behind text.
final class ThemeBackgroundView: NSView {
    private(set) var theme: ThemeName = .frameless

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }

    func apply(theme: ThemeName) {
        self.theme = theme
        updateShadow()
        needsDisplay = true
    }

    private var backgroundRect: NSRect {
        bounds.insetBy(dx: 10, dy: 10)
    }

    private var backgroundPath: NSBezierPath {
        NSBezierPath(roundedRect: backgroundRect, xRadius: 26, yRadius: 26)
    }

    override func layout() {
        super.layout()
        updateShadow()
    }

    private func updateShadow() {
        guard let layer = layer else { return }
        if theme == .frameless {
            layer.shadowOpacity = 0
            layer.shadowPath = nil
            return
        }
        let palette = UIPalette.forTheme(theme)
        let rect = backgroundRect
        let path = CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil)
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = palette.readerShadowOpacity
        layer.shadowRadius = 20
        layer.shadowOffset = CGSize(width: 0, height: -7)
        layer.shadowPath = path
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = UIPalette.forTheme(theme)
        guard palette.theme != .frameless,
              let top = palette.readerTop,
              let bottom = palette.readerBottom else { return }
        let rect = backgroundRect
        let path = backgroundPath
        NSGraphicsContext.saveGraphicsState()
        path.addClip()

        // Light falls from the top of the virtual page.
        NSGradient(starting: bottom, ending: top)?.draw(in: path, angle: 90)

        // A barely-there warm bloom near the upper-left gives the flat page
        // some depth without introducing any lines, frames or controls.
        let glowSize = NSSize(width: rect.width * 0.95, height: rect.height * 0.7)
        let glowRect = NSRect(
            x: rect.minX + rect.width * 0.18 - glowSize.width / 2,
            y: rect.maxY - rect.height * 0.14 - glowSize.height / 2,
            width: glowSize.width,
            height: glowSize.height
        )
        let glow = NSGradient(
            starting: palette.accent.withAlphaComponent(theme == .night ? 0.055 : 0.048),
            ending: palette.accent.withAlphaComponent(0)
        )
        glow?.draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)

        NSGraphicsContext.restoreGraphicsState()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The invisible strip along the top of the window. Dragging it moves the
/// window; when the HUD is hidden, it catches clicks that miss HUD buttons.
final class DragHandleView: NSView {
    var menuProvider: (() -> NSMenu?)?
    var onDoubleClick: (() -> Void)?

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            onDoubleClick?()
            return
        }
        window?.performDrag(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }
}

/// Tiny, chrome-free status line that appears for a moment after page turns,
/// book imports, and other small confirmations.
final class StatusToastView: NSView {
    var attributed: NSAttributedString? {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let attributed = attributed else { return }
        attributed.draw(with: bounds, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
    }
}

/// Full-window text curtain used while a book is being opened and while files
/// are dragged over the window. It replaces ordinary modal progress boxes.
final class CurtainView: NSView {
    private var palette: UIPalette = .forTheme(.frameless)
    private var titleText = ""
    private var subtitleText = ""
    private var titleAttr: NSAttributedString?
    private var subtitleAttr: NSAttributedString?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        wantsLayer = false
        setAccessibilityIdentifier("curtain")
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        isHidden ? nil : self
    }

    func show(title: String, subtitle: String = "", palette: UIPalette) {
        self.palette = palette
        titleText = title
        subtitleText = subtitle
        rebuildText()
        isHidden = false
        alphaValue = 1
        setAccessibilityLabel(subtitle.isEmpty ? title : "\(title)，\(subtitle)")
        needsDisplay = true
    }

    func hide() {
        isHidden = true
    }

    private func rebuildText() {
        titleAttr = palette.attributed(
            titleText,
            font: .serif(29, weight: .semibold),
            color: palette.curtainText,
            kern: 0.6,
            lineBreak: .byTruncatingTail,
            alignment: .center
        )
        if subtitleText.isEmpty {
            subtitleAttr = nil
        } else {
            subtitleAttr = palette.attributed(
                subtitleText,
                font: .ui(14.5, weight: .regular),
                color: palette.curtainSubtext,
                lineBreak: .byTruncatingTail,
                alignment: .center
            )
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 10, dy: 10)
        let path = NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26)
        palette.curtainBG.setFill()
        path.fill()

        let textWidth = max(80, bounds.width - 140)
        if let titleAttr = titleAttr {
            let size = titleAttr.size()
            let y = bounds.midY - (subtitleAttr == nil ? size.height / 2 : size.height + 8)
            let rect = NSRect(x: (bounds.width - min(textWidth, ceil(size.width))) / 2, y: y, width: min(textWidth, ceil(size.width)), height: ceil(size.height) + 2)
            titleAttr.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
        if let subtitleAttr = subtitleAttr {
            let size = subtitleAttr.size()
            let y = bounds.midY + 12
            let rect = NSRect(x: 60, y: y, width: bounds.width - 120, height: ceil(size.height) + 2)
            subtitleAttr.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        }
    }
}
