import AppKit
import ZhiZhiCore

private final class MetricLabel: NSView {
    let attributed: NSAttributedString
    let contentWidth: CGFloat
    let alignment: NSTextAlignment

    init(attributed: NSAttributedString, width: CGFloat, alignment: NSTextAlignment = .center, accessibilityLabel: String? = nil) {
        self.attributed = attributed
        self.contentWidth = width
        self.alignment = alignment
        super.init(frame: .zero)
        if let accessibilityLabel = accessibilityLabel {
            setAccessibilityElement(true)
            setAccessibilityRole(.staticText)
            setAccessibilityLabel(accessibilityLabel)
        } else {
            setAccessibilityElement(false)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: contentWidth, height: 28) }

    override func draw(_ dirtyRect: NSRect) {
        let size = attributed.size()
        let x: CGFloat
        switch alignment {
        case .left: x = 2
        case .right: x = bounds.width - size.width - 2
        default: x = (bounds.width - size.width) / 2
        }
        let y = (bounds.height - size.height) / 2
        attributed.draw(with: NSRect(x: x, y: y, width: ceil(size.width) + 2, height: ceil(size.height) + 2), options: [.usesLineFragmentOrigin, .usesFontLeading])
    }
}

/// One settings line: a quiet label on the left and a horizontal run of words
/// (never boxed controls) after it. Layout recalculates from each item's
/// intrinsic width, so resizing the window reflows every row cleanly.
private final class SettingsRowView: FlippedView {
    private let rowLabel: NSTextField
    private let labelWidth: CGFloat
    private let items: [NSView]
    private let itemGap: CGFloat
    private let leadingInset: CGFloat

    init(
        palette: UIPalette,
        label: String,
        labelWidth: CGFloat = 102,
        items: [NSView],
        itemGap: CGFloat = 7,
        leadingInset: CGFloat = 6
    ) {
        rowLabel = NSTextField(labelWithString: "")
        self.labelWidth = labelWidth
        self.items = items
        self.itemGap = itemGap
        self.leadingInset = leadingInset
        super.init(frame: .zero)
        setAccessibilityElement(false)
        rowLabel.attributedStringValue = palette.attributed(
            label,
            font: .ui(14.5, weight: .medium),
            color: palette.secondary,
            kern: 0.5
        )
        rowLabel.isEditable = false
        rowLabel.isSelectable = false
        rowLabel.isBordered = false
        rowLabel.drawsBackground = false
        rowLabel.lineBreakMode = .byTruncatingTail
        addSubview(rowLabel)
        for item in items { addSubview(item) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let h = bounds.height
        if labelWidth > 0 {
            rowLabel.frame = NSRect(x: leadingInset, y: (h - 21) / 2, width: labelWidth - 10, height: 21)
        } else {
            rowLabel.frame = .zero
        }
        var x = leadingInset + labelWidth
        for item in items {
            let size = item.intrinsicContentSize
            let height = size.height > 0 ? size.height : 28
            item.frame = NSRect(x: x, y: (h - height) / 2, width: size.width, height: height)
            x += size.width + itemGap
        }
    }
}

/// A compact word-styled dropdown. Clicking it opens a real NSMenu with every
/// choice; this replaced the growing grid of numeric buttons for page lines.
final class DropdownChoiceControl: NSView {
    struct Choice {
        let title: String
        let value: Int
    }

    let choices: [Choice]
    let selectedValue: Int
    private let palette: UIPalette
    private let accessibilityName: String
    private let onSelect: (Int) -> Void
    private var isHovered = false
    private var hoverArea: NSTrackingArea?

    var choiceValues: [Int] { choices.map(\.value) }
    var choiceTitles: [String] { choices.map(\.title) }

    init(
        choices: [Choice],
        selectedValue: Int,
        palette: UIPalette,
        accessibilityLabel: String,
        identifier: String,
        onSelect: @escaping (Int) -> Void
    ) {
        self.choices = choices
        self.selectedValue = selectedValue
        self.palette = palette
        self.accessibilityName = accessibilityLabel
        self.onSelect = onSelect
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.popUpButton)
        setAccessibilityLabel(accessibilityLabel)
        setAccessibilityValue(choices.first(where: { $0.value == selectedValue })?.title ?? "")
        setAccessibilityIdentifier(identifier)
        toolTip = "点开下拉，直接选每页行数"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 214, height: 34) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let pill = bounds.insetBy(dx: 1, dy: 1)
        (isHovered ? palette.hover : NSColor.clear).setFill()
        if isHovered {
            NSBezierPath(roundedRect: pill, xRadius: 12, yRadius: 12).fill()
        }
        palette.divider.withAlphaComponent(0.55).setStroke()
        let border = NSBezierPath(roundedRect: pill, xRadius: 12, yRadius: 12)
        border.lineWidth = 1
        border.stroke()

        let currentTitle = choices.first(where: { $0.value == selectedValue })?.title ?? "自动"
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.ui(15, weight: .medium),
            .foregroundColor: palette.primary,
        ]
        (currentTitle as NSString).draw(at: NSPoint(x: 13, y: 7), withAttributes: titleAttrs)

        let arrow = "▾"
        let arrowAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.ui(14, weight: .semibold),
            .foregroundColor: palette.accent,
        ]
        let arrowSize = (arrow as NSString).size(withAttributes: arrowAttrs)
        (arrow as NSString).draw(at: NSPoint(x: bounds.width - arrowSize.width - 13, y: 8), withAttributes: arrowAttrs)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = hoverArea { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        showMenu()
    }

    override func accessibilityPerformPress() -> Bool {
        showMenu()
        return true
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: accessibilityName)
        menu.autoenablesItems = false
        for choice in choices {
            let item = NSMenuItem(title: choice.title, action: #selector(menuItemChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: choice.value)
            item.state = choice.value == selectedValue ? .on : .off
            menu.addItem(item)
            if choice.value == 0, choices.count > 1 { menu.addItem(.separator()) }
        }
        return menu
    }

    func showMenu() {
        let menu = makeMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 3), in: self)
    }

    @objc private func menuItemChosen(_ sender: NSMenuItem) {
        guard let value = (sender.representedObject as? NSNumber)?.intValue else { return }
        // Let the menu finish closing before rebuilding the typography panel.
        DispatchQueue.main.async { [weak self] in self?.onSelect(value) }
    }

    /// Programmatic selection used by the in-process UI harness (the real
    /// control is an NSMenu that would wait for a pointer click).
    func chooseForTesting(_ value: Int) {
        onSelect(value)
    }
}

final class TypographyPanel: OverlayPanel {
    private let list = ScrollList(theme: .frameless)
    private let settings: ReaderSettings
    private let windowFrame: CGRect
    private let onChange: (ReaderSettings) -> Void
    private let onWindowPreset: (CGSize) -> Void
    private let onRecenter: () -> Void
    private let onReset: () -> Void

    static let windowPresets: [(key: String, name: String, size: CGSize)] = [
        ("small", "小", CGSize(width: 760, height: 660)),
        ("medium", "中", CGSize(width: 900, height: 820)),
        ("large", "大", CGSize(width: 1080, height: 900)),
    ]

    init(
        palette: UIPalette,
        settings: ReaderSettings,
        windowFrame: CGRect,
        onChange: @escaping (ReaderSettings) -> Void,
        onWindowPreset: @escaping (CGSize) -> Void,
        onRecenter: @escaping () -> Void,
        onReset: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.settings = settings
        self.windowFrame = windowFrame
        self.onChange = onChange
        self.onWindowPreset = onWindowPreset
        self.onRecenter = onRecenter
        self.onReset = onReset
        super.init(
            palette: palette,
            eyebrow: "排版",
            title: "排版",
            subtitle: "字体、间距、透明度、行数，改完立刻生效并记住。",
            onClose: onClose
        )
        setAccessibilityIdentifier("typography.panel")
        list.applyTheme(palette.theme)
        contentView.addSubview(list)
        buildRows()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutContent() {
        list.frame = contentView.bounds
        list.needsLayout = true
        list.layoutSubtreeIfNeeded()
    }

    private func buildRows() {
        let p = palette
        var rows: [NSView] = []
        let rowHeight: CGFloat = 50

        func option(_ title: String, selected: Bool, id: String, tooltip: String? = nil, accessibilityLabel: String? = nil, action: @escaping () -> Void) -> TextButton {
            TextButton(
                title: title,
                font: .ui(15, weight: selected ? .semibold : .regular),
                color: selected ? p.accent : p.secondary,
                hoverColor: selected ? p.accent : p.primary,
                kern: 0.35,
                identifier: id,
                toolTip: tooltip,
                accessibilityLabel: accessibilityLabel,
                onClick: action
            )
        }

        func updater(_ mutate: @escaping (inout ReaderSettings) -> Void) -> () -> Void {
            { [settings, onChange] in
                var next = settings
                mutate(&next)
                onChange(next)
            }
        }

        // 1. Background theme
        rows.append(SettingsRowView(
            palette: p,
            label: "底色",
            items: ThemeName.allCases.map { theme in
                option(theme.displayName, selected: settings.theme == theme, id: "settings.theme.\(theme.rawValue)") {
                    updater { $0.theme = theme }()
                }
            }
        ))

        // 2. Ink for the transparent theme. Paper and night have their own
        // built-in contrast, so this choice is shown only with 无框.
        if settings.theme == .frameless {
            rows.append(SettingsRowView(
                palette: p,
                label: "透明字色",
                items: FramelessInk.allCases.map { ink in
                    option(
                        ink.displayName,
                        selected: settings.framelessInk == ink,
                        id: "settings.ink.\(ink.rawValue)",
                        tooltip: ink == .ivory
                            ? "象牙白字，配一层很淡的贴字暗影；适合照片、深色壁纸或夜读背景"
                            : "墨黑字，不加任何光晕；适合浅色壁纸或白底网页"
                    ) {
                        updater { $0.framelessInk = ink }()
                    }
                }
            ))
        }

        // 3. Font family (typeface)
        rows.append(SettingsRowView(
            palette: p,
            label: "字体格式",
            items: FontFamily.allCases.map { family in
                option(
                    family.displayName,
                    selected: settings.fontFamily == family,
                    id: "settings.font.\(family.rawValue)",
                    tooltip: "把正文和章名的字体换成\(family.displayName)"
                ) {
                    updater { $0.fontFamily = family }()
                }
            }
        ))

        // 4. Font size
        let sizeMinus = option("A−", selected: false, id: "settings.fontSize.down", tooltip: "把字调小一号") {
            updater { $0.fontSize = $0.steppedFontSize(by: -1) }()
        }
        let sizeValue = MetricLabel(
            attributed: p.attributed("\(Int(settings.fontSize)) 磅", font: .mono(15, weight: .medium), color: p.primary, lineBreak: .byClipping, alignment: .center),
            width: 84,
            accessibilityLabel: "当前字体大小 \(Int(settings.fontSize)) 磅"
        )
        let sizePlus = option("A＋", selected: false, id: "settings.fontSize.up", tooltip: "把字调大一号") {
            updater { $0.fontSize = $0.steppedFontSize(by: 1) }()
        }
        rows.append(SettingsRowView(palette: p, label: "字体大小", items: [sizeMinus, sizeValue, sizePlus]))

        // 5. Line spacing
        let lineMinus = option("紧  −", selected: false, id: "settings.lineHeight.down", tooltip: "行与行靠得更近") {
            updater { $0.lineHeight = $0.steppedLineHeight(by: -1) }()
        }
        let lineValue = MetricLabel(
            attributed: p.attributed(String(format: "%.1f 倍", settings.lineHeight), font: .mono(15, weight: .medium), color: p.primary, lineBreak: .byClipping, alignment: .center),
            width: 92,
            accessibilityLabel: "当前行间距 \(String(format: "%.1f", settings.lineHeight)) 倍"
        )
        let linePlus = option("＋  松", selected: false, id: "settings.lineHeight.up", tooltip: "让行与行之间更疏朗") {
            updater { $0.lineHeight = $0.steppedLineHeight(by: 1) }()
        }
        rows.append(SettingsRowView(palette: p, label: "行间距", items: [lineMinus, lineValue, linePlus]))

        // 6. Text opacity: uniform layer opacity for the glyph fills (and the
        // ivory contact shadow), shown as familiar percentages.
        rows.append(SettingsRowView(
            palette: p,
            label: "文字透明度",
            items: ReaderSettings.textOpacities.map { opacity in
                let percent = Int((opacity * 100).rounded())
                let selected = abs(settings.textOpacity - opacity) < 0.001
                return option(
                    "\(percent)%",
                    selected: selected,
                    id: "settings.opacity.\(percent)",
                    tooltip: percent == 100
                        ? "完全实色的字（默认）"
                        : "整层文字的不透明度为 \(percent)%；数字越小，字和贴字暗影越淡",
                    accessibilityLabel: "文字透明度 \(percent)%"
                ) {
                    updater { $0.textOpacity = opacity }()
                }
            }
        ))

        // 7. Lines per page: a real dropdown with every whole number still
        // available. Values above the current window capacity will ask the
        // controller to grow the window (within the screen) to fit.
        let readingHeight = max(120, windowFrame.height - ReaderMetrics.pageTopInset - ReaderMetrics.pageBottomInset)
        let lineFontSize = CGFloat(settings.fontSize)
        let lineSpacing = CGFloat(settings.lineHeight)
        let maxLines = Paginator.maximumLines(
            availableHeight: readingHeight,
            fontSize: lineFontSize,
            lineHeight: lineSpacing
        )
        let hostScreen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(windowFrame) }) ?? NSScreen.main ?? NSScreen.screens.first
        let pageInsets = ReaderMetrics.pageTopInset + ReaderMetrics.pageBottomInset
        let maxWindowHeight = hostScreen.map { max(600, $0.visibleFrame.height - 24) } ?? windowFrame.height
        let reachableLines = Paginator.maximumLines(
            availableHeight: max(120, maxWindowHeight - pageInsets - 0.8),
            fontSize: lineFontSize,
            lineHeight: lineSpacing
        )
        let selectableMax = min(ReaderSettings.maximumLineSetting, max(maxLines, reachableLines))
        var lineCounts = Array(1...max(1, selectableMax))
        if settings.linesPerPage > selectableMax { lineCounts.append(settings.linesPerPage) }
        let lineChoices = [DropdownChoiceControl.Choice(title: "自动（最多 \(maxLines) 行）", value: 0)]
            + lineCounts.map { DropdownChoiceControl.Choice(title: "\($0) 行", value: $0) }
        let lineDropdown = DropdownChoiceControl(
            choices: lineChoices,
            selectedValue: settings.linesPerPage,
            palette: p,
            accessibilityLabel: "每页行数",
            identifier: "settings.lines.dropdown",
            onSelect: { [settings, onChange] value in
                var next = settings
                next.linesPerPage = value
                onChange(next)
            }
        )
        rows.append(SettingsRowView(palette: p, label: "每页行数", items: [lineDropdown]))

        // 8. Column width: 320 pt is comfortable for very narrow pages and
        // poetry; the former minimum of 560 pt remains as “偏窄”.
        let widthOptions: [(String, String, Double)] = [
            ("极窄", "tiny", 320), ("窄", "narrow", 440), ("偏窄", "slim", 560),
            ("适中", "medium", 680), ("宽", "wide", 800),
        ]
        rows.append(SettingsRowView(
            palette: p,
            label: "版心",
            items: widthOptions.map { title, key, value in
                let selected = abs(settings.contentWidth - value) < 1
                return option(title, selected: selected, id: "settings.width.\(key)", tooltip: "版心宽度 \(Int(value)) 点；数字越小，每一行越短") {
                    updater { $0.contentWidth = value }()
                }
            }
        ))

        // 9. Window size
        var windowItems: [NSView] = Self.windowPresets.map { preset in
            let selected = abs(windowFrame.width - preset.size.width) <= 8 && abs(windowFrame.height - preset.size.height) <= 12
            return option(preset.name, selected: selected, id: "settings.window.\(preset.key)", tooltip: "把窗口调整为\(preset.name)号并居中") {
                self.onWindowPreset(preset.size)
            }
        }
        windowItems.append(option("居中", selected: false, id: "settings.window.center", tooltip: "把窗口移到屏幕中央") {
            self.onRecenter()
        })
        rows.append(SettingsRowView(palette: p, label: "窗口", items: windowItems))

        // 10. Toggles
        let topButton = option(
            "保持在最前  \(settings.alwaysOnTop ? "开" : "关")",
            selected: settings.alwaysOnTop,
            id: "settings.alwaysOnTop",
            tooltip: "打开后，阅读窗口会留在其他窗口上方"
        ) {
            updater { $0.alwaysOnTop.toggle() }()
        }
        let selectButton = option(
            "选择文字  \(settings.allowSelection ? "开" : "关")",
            selected: settings.allowSelection,
            id: "settings.allowSelection",
            tooltip: "打开后，可以在正文中拖选文字并按 ⌘C 拷贝"
        ) {
            updater { $0.allowSelection.toggle() }()
        }
        rows.append(SettingsRowView(palette: p, label: "其他", items: [topButton, selectButton], itemGap: 12))

        // 11. Footer actions
        let reset = option("恢复默认排版", selected: false, id: "settings.reset", tooltip: "回到无框、象牙白、100% 不透明、宋体、23 磅、1.8 倍行距、每页行数自动和适中的版心") {
            self.onReset()
        }
        let hint = MetricLabel(
            attributed: p.attributed("行数点下拉选；选多了会自动加高窗口。", font: .ui(12.5, weight: .regular), color: p.tertiary, kern: 0.1, lineBreak: .byTruncatingTail),
            width: 260,
            alignment: .left
        )
        rows.append(SettingsRowView(palette: p, label: "", labelWidth: 0, items: [reset, hint], itemGap: 14))

        list.setRows(rows, heights: Array(repeating: rowHeight, count: rows.count), spacing: 0, topInset: 3, bottomInset: 8)
        list.scrollToTop()
    }
}
