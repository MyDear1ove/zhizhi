import Foundation
import AppKit

public struct PageRange: Equatable, Sendable {
    public let start: Int
    public let end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

/// Paginates rendered sections with TextKit and caches the results. Chapter
/// text is split by `BookAssembler` before it reaches this class, so each
/// section is small and repagination after a font or window change is quick.
public final class Paginator {
    public let book: EBook
    public private(set) var typography: Typography
    public private(set) var width: CGFloat
    public private(set) var height: CGFloat
    private var renderer: TextRenderer
    private var attributedCache: [Int: NSAttributedString] = [:]
    private var pagesCache: [Int: [PageRange]] = [:]

    public init(book: EBook, typography: Typography, width: CGFloat, height: CGFloat) {
        self.book = book
        self.typography = typography
        self.width = max(120, width)
        self.height = max(80, height)
        self.renderer = TextRenderer(typography: typography)
    }

    public var sectionCount: Int { book.sections.count }

    /// The height actually given to each page. With a positive `linesPerPage`
    /// the page is capped to that many body lines and never grows past the
    /// window's available reading height.
    public var paginationHeight: CGFloat {
        guard typography.linesPerPage > 0 else { return height }
        let target = CGFloat(typography.linesPerPage) * max(1, typography.fontSize) * max(1, typography.lineHeight)
        return max(1, min(height, target))
    }

    /// Upper bound of whole lines that fit in a height at the given type size
    /// and line-height multiple. Used by the typography panel to offer only
    /// line counts that the current window can actually show.
    public static func maximumLines(availableHeight: CGFloat, fontSize: CGFloat, lineHeight: CGFloat) -> Int {
        let lineBox = max(1, fontSize * lineHeight)
        return max(1, Int(floor((max(1, availableHeight) + 0.75) / lineBox)))
    }

    public func update(typography newTypography: Typography? = nil, width newWidth: CGFloat, height newHeight: CGFloat) {
        let safeWidth = max(120, newWidth)
        let safeHeight = max(80, newHeight)
        let typographyChanged = newTypography != nil && newTypography != typography
        let sizeChanged = abs(safeWidth - width) > 0.25 || abs(safeHeight - height) > 0.25
        guard typographyChanged || sizeChanged else { return }
        if let newTypography = newTypography { typography = newTypography }
        width = safeWidth
        height = safeHeight
        renderer = TextRenderer(typography: typography)
        attributedCache.removeAll(keepingCapacity: true)
        pagesCache.removeAll(keepingCapacity: true)
    }

    public func invalidateAll() {
        attributedCache.removeAll()
        pagesCache.removeAll()
    }

    public func attributedString(forSection index: Int) -> NSAttributedString {
        precondition(index >= 0 && index < book.sections.count, "Section index out of range")
        if let cached = attributedCache[index] { return cached }
        let rendered = renderer.attributedString(for: book.sections[index])
        attributedCache[index] = rendered
        return rendered
    }

    public func renderedString(forSection index: Int) -> String {
        attributedString(forSection: index).string
    }

    public func pageRanges(forSection index: Int) -> [PageRange] {
        precondition(index >= 0 && index < book.sections.count, "Section index out of range")
        if let cached = pagesCache[index] { return cached }
        let pages = paginate(index)
        pagesCache[index] = pages
        return pages
    }

    /// Maps a UTF-16 offset in the rendered section to the page that contains
    /// it. Offsets falling in skipped whitespace between pages go to the next.
    public func pageIndex(forSection index: Int, offset: Int) -> Int {
        let pages = pageRanges(forSection: index)
        guard !pages.isEmpty else { return 0 }
        let clamped = max(0, offset)
        if clamped <= pages[0].start { return 0 }
        var lo = 0
        var hi = pages.count - 1
        var answer = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if pages[mid].start <= clamped {
                answer = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        if clamped >= pages[answer].end, answer + 1 < pages.count {
            return answer + 1
        }
        return answer
    }

    public func pageAttributedString(section index: Int, page: Int) -> NSAttributedString? {
        let pages = pageRanges(forSection: index)
        guard page >= 0, page < pages.count else { return nil }
        let range = pages[page]
        let full = attributedString(forSection: index)
        guard range.start >= 0, range.end <= full.length, range.start < range.end else { return nil }
        return full.attributedSubstring(from: NSRange(location: range.start, length: range.end - range.start))
    }

    public func pagePlainString(section index: Int, page: Int) -> String? {
        pageAttributedString(section: index, page: page)?.string
    }

    // MARK: - Pagination

    private func paginate(_ sectionIndex: Int) -> [PageRange] {
        let full = attributedString(forSection: sectionIndex)
        let total = full.length
        guard total > 0 else { return [] }
        let ns = full.string as NSString
        var pages: [PageRange] = []
        var offset = 0
        let pageHeight = paginationHeight
        let pageWidth = width

        while offset < total, pages.count < 6000 {
            var start = offset
            while start < total, isLeadingWhitespace(ns.character(at: start)) {
                start += 1
            }
            if start >= total { break }

            let remaining = total - start
            let slice = full.attributedSubstring(from: NSRange(location: start, length: remaining))
            var consumed = fitLength(of: slice, width: pageWidth, height: pageHeight)
            if consumed <= 0 {
                // Always make progress even if the window is unusually tiny.
                consumed = max(1, ns.rangeOfComposedCharacterSequence(at: start).length)
            }
            let end = min(total, start + consumed)
            if end <= start { break }
            pages.append(PageRange(start: start, end: end))
            offset = end
        }
        return pages
    }

    private func isLeadingWhitespace(_ codeUnit: unichar) -> Bool {
        codeUnit == 0x000A || codeUnit == 0x000D || codeUnit == 0x2028 || codeUnit == 0x0020
            || codeUnit == 0x0009 || codeUnit == 0x3000
    }

    /// Returns the UTF-16 length of the prefix of `slice` that fits in the page.
    private func fitLength(of slice: NSAttributedString, width: CGFloat, height: CGFloat) -> Int {
        let storage = NSTextStorage(attributedString: slice)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: 10_000_000))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = 0
        container.lineBreakMode = .byWordWrapping
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)

        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else { return 0 }
        var glyphIndex = 0
        var charEnd = 0
        var firstLineEnd = 0
        while glyphIndex < glyphCount {
            var lineGlyphRange = NSRange(location: 0, length: 0)
            let rect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &lineGlyphRange)
            guard lineGlyphRange.length > 0 else { break }
            var actualGlyphRange = NSRange(location: 0, length: 0)
            let charRange = layoutManager.characterRange(forGlyphRange: lineGlyphRange, actualGlyphRange: &actualGlyphRange)
            guard charRange.length > 0 else { break }
            if firstLineEnd == 0 { firstLineEnd = NSMaxRange(charRange) }
            if rect.maxY > height + 0.75 { break }
            charEnd = max(charEnd, NSMaxRange(charRange))
            glyphIndex = NSMaxRange(lineGlyphRange)
        }
        // With a very small line limit (especially 1), a chapter title or an
        // ornament line can be a little taller than the nominal body line box.
        // Refusing it entirely used to fall back to a single composed
        // character per page. Always admit the first whole line instead: the
        // page view has the full window height, and cutting at a glyph boundary
        // would make "one line per page" mean "one character per page".
        let accepted = charEnd > 0 ? charEnd : firstLineEnd
        return min(accepted, slice.length)
    }
}
