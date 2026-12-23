import AppKit
import ZhiZhiCore

// MARK: - Table of contents

struct TOCPanelItem {
    let sectionIndex: Int
    let title: String
    let isCurrent: Bool
}

final class TOCPanel: OverlayPanel {
    private let list = ScrollList(theme: .frameless)
    private let items: [TOCPanelItem]
    private let onSelect: (Int) -> Void
    private var didInitialScroll = false

    init(
        palette: UIPalette,
        bookTitle: String,
        items: [TOCPanelItem],
        onSelect: @escaping (Int) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.items = items
        self.onSelect = onSelect
        super.init(
            palette: palette,
            eyebrow: "目录",
            title: "目录",
            subtitle: "《\(bookTitle)》 · 共 \(items.count) 节",
            onClose: onClose
        )
        setAccessibilityIdentifier("toc.panel")
        list.applyTheme(palette.theme)
        contentView.addSubview(list)
        buildRows()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildRows() {
        let rows: [NSView] = items.enumerated().map { index, item in
            let ordinal = String(format: "%02d", index + 1)
            return RowControl(
                accessibleLabel: "\(item.title)\(item.isCurrent ? "，正在读" : "")",
                identifier: "toc.row.\(item.sectionIndex)",
                draw: { [palette] rect, hovered, pressed in
                    if hovered || pressed {
                        (pressed ? palette.pressed : palette.hover).setFill()
                        NSBezierPath(roundedRect: rect.insetBy(dx: 0, dy: 2), xRadius: 13, yRadius: 13).fill()
                    }
                    let number = palette.attributed(
                        ordinal,
                        font: .mono(12.5, weight: .medium),
                        color: item.isCurrent ? palette.accent : palette.tertiary,
                        lineBreak: .byClipping
                    )
                    number.draw(
                        with: NSRect(x: 18, y: 18, width: 38, height: 20),
                        options: [.usesLineFragmentOrigin, .usesFontLeading]
                    )
                    let title = palette.attributed(
                        item.title,
                        font: .serif(21, weight: item.isCurrent ? .semibold : .regular),
                        color: item.isCurrent ? palette.accent : palette.primary,
                        kern: 0.15,
                        lineBreak: .byTruncatingTail
                    )
                    title.draw(
                        with: NSRect(x: 68, y: 11, width: max(0, rect.width - 68 - 120), height: 30),
                        options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
                    )
                    let rightText = item.isCurrent ? "正在读" : (hovered || pressed ? "跳到这里  →" : "")
                    if !rightText.isEmpty {
                        let right = palette.attributed(
                            rightText,
                            font: .ui(12.5, weight: .medium),
                            color: palette.accent,
                            kern: 0.25,
                            lineBreak: .byTruncatingTail,
                            alignment: .right
                        )
                        right.draw(
                            with: NSRect(x: rect.width - 122, y: 17, width: 98, height: 22),
                            options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
                        )
                    }
                },
                onClick: { [weak self] in self?.onSelect(item.sectionIndex) }
            )
        }
        list.setRows(rows, heights: Array(repeating: 54, count: rows.count), spacing: 2, topInset: 2, bottomInset: 8)
    }

    override func layoutContent() {
        list.frame = contentView.bounds
        list.needsLayout = true
        list.layoutSubtreeIfNeeded()
    }

    override func panelDidLayout() {
        guard !didInitialScroll else { return }
        didInitialScroll = true
        if let idx = items.firstIndex(where: { $0.isCurrent }) {
            list.scrollToRow(idx, inset: 14)
        }
    }
}

// MARK: - Search

private final class SearchUnderlineView: NSView {
    let palette: UIPalette

    init(palette: UIPalette) {
        self.palette = palette
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        palette.accent.withAlphaComponent(0.58).setFill()
        NSRect(x: 0, y: bounds.height - 1.5, width: bounds.width, height: 1.5).fill()
    }
}

final class SearchPanel: OverlayPanel, NSTextFieldDelegate {
    let searchField = NSTextField()
    private let underlineView: SearchUnderlineView
    private let statusLabel = NSTextField(labelWithString: "")
    private let list: ScrollList
    private var hits: [SearchHit] = []
    private let onSearch: (String) -> [SearchHit]
    private let onSelect: (SearchHit) -> Void
    private let closeAction: () -> Void
    private let maxResults = 80
    private var currentQuery = ""

    init(
        palette: UIPalette,
        bookTitle: String,
        initialQuery: String,
        onSearch: @escaping (String) -> [SearchHit],
        onSelect: @escaping (SearchHit) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.onSearch = onSearch
        self.onSelect = onSelect
        self.closeAction = onClose
        self.underlineView = SearchUnderlineView(palette: palette)
        self.list = ScrollList(theme: palette.theme)
        super.init(
            palette: palette,
            eyebrow: "搜索",
            title: "搜索",
            subtitle: "在《\(bookTitle)》里慢慢找",
            onClose: onClose
        )
        setAccessibilityIdentifier("search.panel")
        list.applyTheme(palette.theme)

        searchField.isEditable = true
        searchField.isSelectable = true
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .serif(26, weight: .regular)
        searchField.textColor = palette.primary
        searchField.placeholderAttributedString = palette.attributed(
            "输入一个词，或一句记得的话…",
            font: .serif(25, weight: .regular),
            color: palette.tertiary.withAlphaComponent(0.9),
            lineBreak: .byTruncatingTail
        )
        searchField.cell?.usesSingleLineMode = true
        searchField.cell?.isScrollable = true
        searchField.cell?.wraps = false
        searchField.cell?.lineBreakMode = .byTruncatingTail
        searchField.delegate = self
        searchField.stringValue = initialQuery
        searchField.setAccessibilityIdentifier("search.field")
        searchField.setAccessibilityLabel("搜索全书")
        searchField.toolTip = "输入文字即可搜索整本书；按回车跳到第一处，按 Esc 回到阅读。"

        statusLabel.isEditable = false
        statusLabel.isSelectable = false
        statusLabel.isBordered = false
        statusLabel.drawsBackground = false
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.cell?.lineBreakMode = .byTruncatingTail
        statusLabel.cell?.usesSingleLineMode = true
        statusLabel.setAccessibilityIdentifier("search.status")

        contentView.addSubview(searchField)
        contentView.addSubview(underlineView)
        contentView.addSubview(statusLabel)
        contentView.addSubview(list)

        currentQuery = initialQuery
        refreshResults()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutContent() {
        let w = contentView.bounds.width
        let h = contentView.bounds.height
        searchField.frame = NSRect(x: 0, y: 0, width: w, height: 44)
        underlineView.frame = NSRect(x: 0, y: 47, width: w, height: 2)
        statusLabel.frame = NSRect(x: 2, y: 58, width: max(0, w - 4), height: 20)
        list.frame = NSRect(x: 0, y: 90, width: w, height: max(0, h - 90))
        list.needsLayout = true
        list.layoutSubtreeIfNeeded()
    }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        currentQuery = searchField.stringValue
        refreshResults()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            closeAction()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if let first = hits.first {
                onSelect(first)
                return true
            }
            return true
        }
        return false
    }

    // MARK: Search state

    private func refreshResults() {
        let query = currentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            hits = []
            setStatus("输入关键词，搜索整本书。", color: palette.secondary)
            list.setRows([], heights: [], spacing: 2, topInset: 2, bottomInset: 8)
            return
        }
        hits = onSearch(query)
        if hits.isEmpty {
            let shown = query.count > 18 ? String(query.prefix(18)) + "…" : query
            setStatus("没有找到「\(shown)」。换一个词试试。", color: palette.secondary)
            list.setRows([], heights: [], spacing: 2, topInset: 2, bottomInset: 8)
            return
        }
        if hits.count >= maxResults {
            setStatus("找到的很多，先列出前 \(maxResults) 处。点一下就能跳过去。", color: palette.secondary)
        } else {
            setStatus("找到 \(hits.count) 处。点一下就能跳过去。", color: palette.secondary)
        }
        buildRows()
    }

    private func setStatus(_ text: String, color: NSColor) {
        statusLabel.attributedStringValue = palette.attributed(
            text,
            font: .ui(13, weight: .regular),
            color: color,
            kern: 0.15,
            lineBreak: .byTruncatingTail
        )
    }

    private func buildRows() {
        let snapshot = hits
        let rows: [NSView] = snapshot.enumerated().map { index, hit in
            let snippet = snippetAttributed(for: hit)
            return RowControl(
                accessibleLabel: "\(hit.sectionTitle)，\(hit.snippet)",
                identifier: "search.row.\(index)",
                draw: { [palette] rect, hovered, pressed in
                    if hovered || pressed {
                        (pressed ? palette.pressed : palette.hover).setFill()
                        NSBezierPath(roundedRect: rect.insetBy(dx: 0, dy: 2), xRadius: 14, yRadius: 14).fill()
                    }
                    let chapter = palette.attributed(
                        hit.sectionTitle,
                        font: .ui(12, weight: .semibold),
                        color: palette.accent,
                        kern: 0.55,
                        lineBreak: .byTruncatingTail
                    )
                    chapter.draw(
                        with: NSRect(x: 20, y: 12, width: max(0, rect.width - 40), height: 18),
                        options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
                    )
                    snippet.draw(
                        with: NSRect(x: 20, y: 36, width: max(0, rect.width - 40), height: 58),
                        options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
                    )
                },
                onClick: { [weak self] in self?.onSelect(hit) }
            )
        }
        list.setRows(rows, heights: Array(repeating: 102, count: rows.count), spacing: 2, topInset: 2, bottomInset: 8)
        list.scrollToTop()
    }

    private func snippetAttributed(for hit: SearchHit) -> NSAttributedString {
        let attr = NSMutableAttributedString(attributedString: palette.attributed(
            hit.snippet,
            font: .serif(18.5, weight: .regular),
            color: palette.primary,
            kern: 0.1,
            lineBreak: .byWordWrapping,
            lineHeight: 28.5
        ))
        let range = hit.snippetMatchRange
        if range.location >= 0, range.length > 0, NSMaxRange(range) <= attr.length {
            attr.addAttributes([
                .foregroundColor: palette.accent,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: palette.accent.withAlphaComponent(0.42),
            ], range: range)
        }
        return attr
    }
}
