import AppKit
import ZhiZhiCore

struct LibraryPanelItem {
    let entry: LibraryEntry
    let progress: Double
    let isCurrent: Bool
}

final class LibraryPanel: OverlayPanel {
    private let countLabel = NSTextField(labelWithString: "")
    private let openButton: PillButton
    private let list = ScrollList(theme: .frameless)
    private let hintLabel = NSTextField(labelWithString: "")
    private let items: [LibraryPanelItem]

    init(
        palette: UIPalette,
        items: [LibraryPanelItem],
        onOpen: @escaping (LibraryEntry) -> Void,
        onOpenFile: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.items = items
        openButton = PillButton(
            title: "打开一本书…  ⌘O",
            fill: palette.pillFill,
            foreground: palette.pillText,
            identifier: "library.openFile",
            onClick: onOpenFile
        )
        super.init(
            palette: palette,
            eyebrow: "藏书",
            title: "书架",
            subtitle: "\(items.count) 本书 · 只保存在这台 Mac 上",
            onClose: onClose
        )
        list.applyTheme(palette.theme)
        setAccessibilityIdentifier("library.panel")

        countLabel.attributedStringValue = palette.attributed(
            "最近阅读在前",
            font: .ui(13, weight: .regular),
            color: palette.secondary,
            kern: 0.3
        )
        countLabel.isEditable = false
        countLabel.isSelectable = false
        countLabel.isBordered = false
        countLabel.drawsBackground = false
        hintLabel.attributedStringValue = palette.attributed(
            "支持 EPUB、MOBI、AZW3、TXT、PDF、DOCX 等 12 种格式 · 也可以直接把书拖进窗口",
            font: .ui(12.5, weight: .regular),
            color: palette.tertiary,
            kern: 0.1,
            lineBreak: .byTruncatingTail
        )
        hintLabel.isEditable = false
        hintLabel.isSelectable = false
        hintLabel.isBordered = false
        hintLabel.drawsBackground = false
        hintLabel.lineBreakMode = .byTruncatingTail

        contentView.addSubview(countLabel)
        contentView.addSubview(openButton)
        contentView.addSubview(list)
        contentView.addSubview(hintLabel)

        buildRows(onOpen: onOpen)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildRows(onOpen: @escaping (LibraryEntry) -> Void) {
        let rows: [NSView] = items.map { item in
            let entry = item.entry
            let label = makeAccessibleLabel(item: item)
            return RowControl(
                accessibleLabel: label,
                identifier: "library.row.\(entry.id)",
                draw: { [palette] rect, hovered, pressed in
                    Self.drawRow(item: item, rect: rect, hovered: hovered, pressed: pressed, palette: palette)
                },
                onClick: { onOpen(entry) }
            )
        }
        list.setRows(rows, heights: Array(repeating: 88, count: rows.count), spacing: 4, topInset: 2, bottomInset: 6)
    }

    private func makeAccessibleLabel(item: LibraryPanelItem) -> String {
        let entry = item.entry
        let percent = Int((min(max(item.progress, 0), 1) * 100).rounded())
        let state = item.isCurrent ? "正在阅读，" : ""
        let progressText = percent > 0 ? "已读百分之\(percent)" : "未读"
        return "\(entry.title)，\(entry.author)，\(entry.format)，\(state)\(progressText)"
    }

    override func layoutContent() {
        let w = contentView.bounds.width
        let h = contentView.bounds.height
        countLabel.frame = NSRect(x: 2, y: 13, width: max(0, w - 260), height: 20)
        let openSize = openButton.intrinsicContentSize
        openButton.frame = NSRect(x: max(0, w - openSize.width), y: 0, width: openSize.width, height: openSize.height)
        list.frame = NSRect(x: 0, y: 58, width: w, height: max(0, h - 58 - 30))
        list.needsLayout = true
        list.layoutSubtreeIfNeeded()
        hintLabel.frame = NSRect(x: 2, y: h - 21, width: max(0, w - 4), height: 18)
    }

    private static func drawRow(item: LibraryPanelItem, rect: NSRect, hovered: Bool, pressed: Bool, palette: UIPalette) {
        let entry = item.entry
        let progress = min(max(item.progress, 0), 1)
        let isCurrent = item.isCurrent

        if hovered || pressed {
            let fill = pressed ? palette.pressed : palette.hover
            fill.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0, dy: 3), xRadius: 15, yRadius: 15).fill()
        }

        // Title
        let titleColor = isCurrent ? palette.accent : palette.primary
        let titleAttr = palette.attributed(
            entry.title,
            font: .serif(24, weight: .semibold),
            color: titleColor,
            kern: 0.2,
            lineBreak: .byTruncatingTail
        )
        let titleRect = NSRect(x: 22, y: 14, width: max(0, rect.width - 208), height: 34)
        titleAttr.draw(with: titleRect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])

        // Meta line
        let meta = NSMutableAttributedString()
        if isCurrent {
            meta.append(palette.attributed(
                "正在读  ·  ",
                font: .ui(12.5, weight: .semibold),
                color: palette.accent,
                kern: 0.25,
                lineBreak: .byTruncatingTail
            ))
        }
        let detail: String
        if entry.isBuiltIn {
            detail = "内置使用手记 · 四小节"
        } else {
            detail = "\(entry.author)  ·  \(entry.format)  ·  \(entry.sectionCount) 节"
        }
        meta.append(palette.attributed(
            detail,
            font: .ui(12.5, weight: .regular),
            color: palette.secondary,
            kern: 0.15,
            lineBreak: .byTruncatingTail
        ))
        let metaRect = NSRect(x: 22, y: 51, width: max(0, rect.width - 208), height: 19)
        meta.draw(with: metaRect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])

        // Right side: quiet progress readout, plus an action hint on hover.
        let percent = Int((progress * 100).rounded())
        let progressString: String
        if progress > 0.001 {
            progressString = "已读 \(min(percent, 100))%"
        } else if isCurrent {
            progressString = ""
        } else if entry.isBuiltIn {
            progressString = ""
        } else {
            progressString = "未读"
        }
        let rightX = rect.width - 166
        let progressColor = isCurrent ? palette.accent : (progress > 0.001 ? palette.secondary : palette.tertiary)
        let progressAttr = palette.attributed(
            progressString,
            font: .mono(12.5, weight: .medium),
            color: progressColor,
            lineBreak: .byTruncatingTail,
            alignment: .right
        )
        progressAttr.draw(
            with: NSRect(x: rightX, y: 22, width: 142, height: 20),
            options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
        )

        let hintString: String
        let hintColor: NSColor
        if hovered || pressed {
            hintString = isCurrent ? "继续  →" : "打开  →"
            hintColor = palette.accent
        } else if isCurrent {
            hintString = "正在读"
            hintColor = palette.accent
        } else {
            hintString = ""
            hintColor = palette.tertiary
        }
        if !hintString.isEmpty {
            let hintAttr = palette.attributed(
                hintString,
                font: .ui(13, weight: .medium),
                color: hintColor,
                kern: 0.3,
                lineBreak: .byTruncatingTail,
                alignment: .right
            )
            hintAttr.draw(
                with: NSRect(x: rightX, y: 51, width: 142, height: 20),
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
            )
        }
    }
}
