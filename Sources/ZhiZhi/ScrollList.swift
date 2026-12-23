import AppKit
import ZhiZhiCore

/// A transparent, borderless scrolling column with overlay scrollbars and
/// manually positioned rows. Rows keep stable heights and can be rebuilt as
/// typography or theme changes.
final class ScrollList: NSView {
    private let scrollView = NSScrollView()
    private let documentView = FlippedView()
    private var rows: [NSView] = []
    private var rowHeights: [CGFloat] = []
    private var rowFrames: [NSRect] = []
    private var rowSpacing: CGFloat = 6
    private var topInset: CGFloat = 0
    private var bottomInset: CGFloat = 8
    private(set) var currentScroll: CGFloat = 0

    override var isFlipped: Bool { true }

    init(theme: ThemeName) {
        super.init(frame: .zero)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .automatic
        scrollView.contentView.drawsBackground = false
        scrollView.documentView = documentView
        addSubview(scrollView)
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyTheme(_ theme: ThemeName) {
        let appearanceName: NSAppearance.Name = (theme == .paper) ? .aqua : .darkAqua
        scrollView.appearance = NSAppearance(named: appearanceName)
    }

    func setRows(_ newRows: [NSView], heights: [CGFloat], spacing: CGFloat = 6, topInset: CGFloat = 0, bottomInset: CGFloat = 8) {
        precondition(newRows.count == heights.count)
        for row in rows { row.removeFromSuperview() }
        rows = newRows
        rowHeights = heights
        rowSpacing = spacing
        self.topInset = topInset
        self.bottomInset = bottomInset
        for row in rows { documentView.addSubview(row) }
        layoutRows(resetScroll: true)
    }

    func scrollToTop() {
        layoutRows(resetScroll: true)
    }

    func scrollToRow(_ index: Int, inset: CGFloat = 8) {
        guard index >= 0, index < rowFrames.count else { return }
        layoutRows(resetScroll: false)
        let clip = scrollView.contentView
        let visible = clip.bounds
        guard visible.height > 0 else { return }
        let target = rowFrames[index]
        var y = visible.origin.y
        if target.minY < visible.minY + inset {
            y = target.minY - inset
        } else if target.maxY > visible.maxY - inset {
            y = target.maxY - visible.height + inset
        }
        let maxY = max(0, documentView.frame.height - visible.height)
        y = max(0, min(y, maxY))
        clip.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        layoutRows(resetScroll: false)
    }

    private func layoutRows(resetScroll: Bool) {
        let width = max(0, scrollView.contentSize.width)
        var y = topInset
        var frames: [NSRect] = []
        frames.reserveCapacity(rows.count)
        for (index, row) in rows.enumerated() {
            let height = rowHeights[index]
            let frame = NSRect(x: 0, y: y, width: width, height: height)
            row.frame = frame
            frames.append(frame)
            y += height + rowSpacing
        }
        if !rows.isEmpty { y -= rowSpacing }
        let contentHeight = max(bounds.height, y + bottomInset)
        // A non-zero document height avoids NSScrollView recentering a tiny
        // document inside its clip view.
        documentView.frame = NSRect(x: 0, y: 0, width: max(width, 1), height: max(contentHeight, 1))
        rowFrames = frames
        if resetScroll {
            let clip = scrollView.contentView
            clip.scroll(to: .zero)
            scrollView.reflectScrolledClipView(clip)
            currentScroll = 0
        } else {
            currentScroll = scrollView.contentView.bounds.origin.y
        }
    }
}
