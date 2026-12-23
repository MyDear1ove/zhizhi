import AppKit
import ZhiZhiCore

// MARK: - Fonts

extension NSFont {
    static func ui(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let name: String
        switch weight {
        case .semibold, .bold, .heavy, .black: name = "PingFangSC-Semibold"
        case .medium: name = "PingFangSC-Medium"
        default: name = "PingFangSC-Regular"
        }
        return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func serif(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont(name: "Songti SC", size: size)
            ?? NSFont(name: "STSongti-SC-Regular", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: weight)
        guard weight >= .semibold else { return base }
        return FontResolver.font(family: .songti, size: size, bold: true)
    }

    static func mono(_ size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }
}

// MARK: - Palette and attributed-string helpers

struct UIPalette {
    let theme: ThemeName
    // Overlay / panel
    let overlayBG: NSColor
    let primary: NSColor
    let secondary: NSColor
    let tertiary: NSColor
    let accent: NSColor
    let hover: NSColor
    let pressed: NSColor
    let divider: NSColor
    let pillFill: NSColor
    let pillText: NSColor
    // Reader window
    let readerTop: NSColor?
    let readerBottom: NSColor?
    let readerShadowOpacity: Float
    let hudPrimary: NSColor
    let hudSecondary: NSColor
    let hudAccent: NSColor
    let hudWashTop: NSColor
    let hudShadow: NSShadow?
    let statusColor: NSColor
    let statusShadow: NSShadow?
    let curtainText: NSColor
    let curtainSubtext: NSColor
    let curtainBG: NSColor

    var isTransparent: Bool { theme == .frameless }

    static func forTheme(_ theme: ThemeName) -> UIPalette {
        switch theme {
        case .frameless:
            return UIPalette(
                theme: theme,
                overlayBG: NSColor(hex: 0x141210, alpha: 1.0),
                primary: NSColor(hex: 0xF4EBDD),
                secondary: NSColor(hex: 0xB8AB9B),
                tertiary: NSColor(hex: 0x81776C),
                accent: NSColor(hex: 0xE8B27D),
                hover: NSColor(hex: 0xFFF8EC, alpha: 0.075),
                pressed: NSColor(hex: 0xFFF8EC, alpha: 0.12),
                divider: NSColor(hex: 0xF4EBDD, alpha: 0.16),
                pillFill: NSColor(hex: 0xE8B27D),
                pillText: NSColor(hex: 0x1C1713),
                readerTop: nil,
                readerBottom: nil,
                readerShadowOpacity: 0,
                hudPrimary: NSColor(hex: 0xFFF8ED),
                hudSecondary: NSColor(hex: 0xD8CABB),
                hudAccent: NSColor(hex: 0xEDBD8A),
                hudWashTop: NSColor(hex: 0x090807, alpha: 0.70),
                hudShadow: UIPalette.readerShadow(blur: 2.6, alpha: 0.84),
                statusColor: NSColor(hex: 0xFFF3E1),
                statusShadow: UIPalette.readerShadow(blur: 2.6, alpha: 0.84),
                curtainText: NSColor(hex: 0xFFF4E4),
                curtainSubtext: NSColor(hex: 0xD0C1AE),
                curtainBG: NSColor(hex: 0x141210, alpha: 0.98)
            )
        case .paper:
            return UIPalette(
                theme: theme,
                overlayBG: NSColor(hex: 0xF5EEE2, alpha: 1.0),
                primary: NSColor(hex: 0x2E2923),
                secondary: NSColor(hex: 0x786D60),
                tertiary: NSColor(hex: 0xA3978A),
                accent: NSColor(hex: 0xA45433),
                hover: NSColor(hex: 0x2E2923, alpha: 0.055),
                pressed: NSColor(hex: 0x2E2923, alpha: 0.09),
                divider: NSColor(hex: 0x2E2923, alpha: 0.13),
                pillFill: NSColor(hex: 0xA45433),
                pillText: NSColor(hex: 0xFFF8EE),
                readerTop: NSColor(hex: 0xF8F2E8),
                readerBottom: NSColor(hex: 0xF0E6D7),
                readerShadowOpacity: 0.22,
                hudPrimary: NSColor(hex: 0x2E2923),
                hudSecondary: NSColor(hex: 0x776C5E),
                hudAccent: NSColor(hex: 0x98492B),
                hudWashTop: NSColor(hex: 0xF5EDE1, alpha: 0.97),
                hudShadow: nil,
                statusColor: NSColor(hex: 0x7B7063),
                statusShadow: nil,
                curtainText: NSColor(hex: 0x2E2923),
                curtainSubtext: NSColor(hex: 0x786D60),
                curtainBG: NSColor(hex: 0xF5EEE2, alpha: 0.99)
            )
        case .night:
            return UIPalette(
                theme: theme,
                overlayBG: NSColor(hex: 0x1B1C1F, alpha: 1.0),
                primary: NSColor(hex: 0xD0C9BD),
                secondary: NSColor(hex: 0x918A80),
                tertiary: NSColor(hex: 0x66615B),
                accent: NSColor(hex: 0xD2AD7A),
                hover: NSColor(hex: 0xFFFFFF, alpha: 0.06),
                pressed: NSColor(hex: 0xFFFFFF, alpha: 0.10),
                divider: NSColor(hex: 0xFFFFFF, alpha: 0.115),
                pillFill: NSColor(hex: 0xD2AD7A),
                pillText: NSColor(hex: 0x1A1713),
                readerTop: NSColor(hex: 0x1B1C1F),
                readerBottom: NSColor(hex: 0x141517),
                readerShadowOpacity: 0.42,
                hudPrimary: NSColor(hex: 0xD3CCC0),
                hudSecondary: NSColor(hex: 0x90897F),
                hudAccent: NSColor(hex: 0xD6B283),
                hudWashTop: NSColor(hex: 0x17181A, alpha: 0.97),
                hudShadow: nil,
                statusColor: NSColor(hex: 0x8E877C),
                statusShadow: nil,
                curtainText: NSColor(hex: 0xD4CDC1),
                curtainSubtext: NSColor(hex: 0x928B80),
                curtainBG: NSColor(hex: 0x1B1C1F, alpha: 0.988)
            )
        }
    }

    private static func readerShadow(blur: CGFloat, alpha: CGFloat) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(alpha)
        shadow.shadowBlurRadius = blur
        shadow.shadowOffset = CGSize(width: 0, height: -1.3)
        return shadow
    }

    func attributed(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        lineBreak: NSLineBreakMode = .byWordWrapping,
        alignment: NSTextAlignment = .left,
        lineHeight: CGFloat? = nil,
        paragraphSpacing: CGFloat = 0,
        paragraphSpacingBefore: CGFloat = 0,
        shadow: NSShadow? = nil
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = lineBreak
        style.paragraphSpacing = paragraphSpacing
        style.paragraphSpacingBefore = paragraphSpacingBefore
        if let lineHeight = lineHeight {
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
        }
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        if kern != 0 { attrs[.kern] = kern }
        if let shadow = shadow { attrs[.shadow] = shadow }
        return NSAttributedString(string: text, attributes: attrs)
    }

    func singleLine(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        alignment: NSTextAlignment = .left,
        shadow: NSShadow? = nil
    ) -> NSAttributedString {
        attributed(text, font: font, color: color, kern: kern, lineBreak: .byTruncatingTail, alignment: alignment, shadow: shadow)
    }
}

// MARK: - Reusable custom controls

/// A plain word used as a button. It looks like text, gets a warm accent on
/// hover, and keeps a generous invisible hit area around the glyphs.
final class TextButton: NSButton {
    private var label: String
    private var buttonFont: NSFont
    private var idleColor: NSColor
    private var hoverColor: NSColor
    private var normalShadow: NSShadow?
    private var currentKern: CGFloat
    private var onClick: () -> Void
    private var isHovered = false
    private var hoverTracking: NSTrackingArea?

    init(
        title: String,
        font: NSFont,
        color: NSColor,
        hoverColor: NSColor? = nil,
        shadow: NSShadow? = nil,
        kern: CGFloat = 0,
        identifier: String? = nil,
        toolTip: String? = nil,
        accessibilityLabel: String? = nil,
        onClick: @escaping () -> Void
    ) {
        self.label = title
        self.buttonFont = font
        self.idleColor = color
        self.hoverColor = hoverColor ?? color
        self.normalShadow = shadow
        self.currentKern = kern
        self.onClick = onClick
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        imagePosition = .noImage
        refusesFirstResponder = true
        target = self
        action = #selector(handleClick)
        setAccessibilityLabel(accessibilityLabel ?? title)
        if let identifier = identifier { setAccessibilityIdentifier(identifier) }
        if let toolTip = toolTip { self.toolTip = toolTip }
        refreshTitle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func updateStyle(
        font: NSFont? = nil,
        color: NSColor? = nil,
        hoverColor: NSColor? = nil,
        shadow: NSShadow?? = nil,
        kern: CGFloat? = nil
    ) {
        if let font = font { buttonFont = font }
        if let color = color { idleColor = color }
        if let hoverColor = hoverColor { self.hoverColor = hoverColor }
        if let shadow = shadow { normalShadow = shadow }
        if let kern = kern { currentKern = kern }
        refreshTitle()
    }

    @objc private func handleClick() {
        onClick()
    }

    override var acceptsFirstResponder: Bool { false }

    override var intrinsicContentSize: NSSize {
        let size = attributedTitle.size()
        return NSSize(width: ceil(size.width) + 8, height: ceil(size.height) + 4)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = hoverTracking { removeTrackingArea(old) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTracking = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if !isHovered {
            isHovered = true
            refreshTitle()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if isHovered {
            isHovered = false
            refreshTitle()
        }
    }

    private func refreshTitle() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byClipping
        var attrs: [NSAttributedString.Key: Any] = [
            .font: buttonFont,
            .foregroundColor: isHovered ? hoverColor : idleColor,
            .paragraphStyle: paragraph,
        ]
        if currentKern != 0 { attrs[.kern] = currentKern }
        if let normalShadow = normalShadow { attrs[.shadow] = normalShadow }
        attributedTitle = NSAttributedString(string: label, attributes: attrs)
        invalidateIntrinsicContentSize()
    }
}

/// A filled, borderless pill used for the single primary action on a panel.
final class PillButton: NSControl {
    private let labelText: String
    private let fillColor: NSColor
    private let foreground: NSColor
    private let labelFont: NSFont
    private let onClick: () -> Void
    private var isHovered = false
    private var isPressed = false
    private var hoverTracking: NSTrackingArea?

    init(
        title: String,
        fill: NSColor,
        foreground: NSColor,
        font: NSFont = .ui(14, weight: .semibold),
        identifier: String? = nil,
        onClick: @escaping () -> Void
    ) {
        self.labelText = title
        self.fillColor = fill
        self.foreground = foreground
        self.labelFont = font
        self.onClick = onClick
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        if let identifier = identifier { setAccessibilityIdentifier(identifier) }
        setAccessibilityEnabled(true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var intrinsicContentSize: NSSize {
        let size = (labelText as NSString).size(withAttributes: [.font: labelFont])
        return NSSize(width: ceil(size.width) + 46, height: 42)
    }

    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        fillColor.withAlphaComponent(isPressed ? 0.80 : (isHovered ? 0.92 : 1.0)).setFill()
        pill.fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: foreground]
        let size = (labelText as NSString).size(withAttributes: attrs)
        let point = NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        (labelText as NSString).draw(at: point, withAttributes: attrs)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = hoverTracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTracking = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard bounds.contains(start) else { return }
        isPressed = true
        needsDisplay = true
        var inside = true
        if let window = window {
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
                let p = convert(next.locationInWindow, from: nil)
                inside = bounds.contains(p)
                if next.type == .leftMouseUp { break }
            }
        }
        isPressed = false
        needsDisplay = true
        if inside { onClick() }
    }

    override func accessibilityPerformPress() -> Bool {
        onClick()
        return true
    }
}

/// A full-width, button-like list row whose content is drawn directly so each
/// row can have a bespoke editorial layout without any visible boxes or rules.
final class RowControl: NSControl {
    let drawRow: (NSRect, Bool, Bool) -> Void
    let onClick: () -> Void
    let accessibleLabel: String
    private var isHovered = false
    private var isPressed = false
    private var hoverTracking: NSTrackingArea?

    init(accessibleLabel: String, identifier: String? = nil, draw: @escaping (NSRect, Bool, Bool) -> Void, onClick: @escaping () -> Void) {
        self.accessibleLabel = accessibleLabel
        self.drawRow = draw
        self.onClick = onClick
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(accessibleLabel)
        if let identifier = identifier { setAccessibilityIdentifier(identifier) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        drawRow(bounds, isHovered, isPressed)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = hoverTracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTracking = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        isPressed = true
        needsDisplay = true
        var inside = true
        if let window = window {
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
                let p = convert(next.locationInWindow, from: nil)
                inside = bounds.contains(p)
                if next.type == .leftMouseUp { break }
            }
        }
        isPressed = false
        needsDisplay = true
        if inside { onClick() }
    }

    override func accessibilityPerformPress() -> Bool {
        onClick()
        return true
    }
}

// MARK: - Simple drawing views

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class TextBlockView: NSView {
    let attributed: NSAttributedString

    init(attributed: NSAttributedString) {
        self.attributed = attributed
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(attributed.string)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        attributed.draw(with: bounds, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    static func height(for attributed: NSAttributedString, width: CGFloat) -> CGFloat {
        guard width > 1 else { return 0 }
        let rect = attributed.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return ceil(rect.height) + 2
    }
}

/// Draws an alphabet of plain text buttons with consistent spacing.
func layoutButtons(_ buttons: [NSButton], startingAt origin: NSPoint, spacing: CGFloat) -> [NSRect] {
    var frames: [NSRect] = []
    var x = origin.x
    for button in buttons {
        let size = button.intrinsicContentSize
        let frame = NSRect(x: x, y: origin.y, width: size.width, height: size.height)
        button.frame = frame
        frames.append(frame)
        x += size.width + spacing
    }
    return frames
}
