import Foundation

public struct SearchHit: Sendable, Equatable {
    public let sectionIndex: Int
    public let offset: Int
    public let length: Int
    public let sectionTitle: String
    public let snippet: String
    /// UTF-16 range of the matched text inside `snippet`.
    public let snippetMatchRange: NSRange
}

public enum BookSearcher {
    /// Searches every rendered section and returns compact reading-context
    /// snippets. Offsets are UTF-16 offsets into the rendered section, ready
    /// to be passed to `Paginator.pageIndex(forSection:offset:)`.
    public static func search(
        paginator: Paginator,
        query rawQuery: String,
        limit: Int = 80
    ) -> [SearchHit] {
        let query = rawQuery
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, limit > 0 else { return [] }

        var hits: [SearchHit] = []
        let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

        for sectionIndex in 0..<paginator.sectionCount {
            if hits.count >= limit { break }
            let full = paginator.attributedString(forSection: sectionIndex).string
            let ns = full as NSString
            guard ns.length > 0 else { continue }
            var cursor = 0
            while cursor < ns.length, hits.count < limit {
                let searchRange = NSRange(location: cursor, length: ns.length - cursor)
                let found = ns.range(of: query, options: options, range: searchRange)
                guard found.location != NSNotFound, found.length > 0 else { break }

                let hit = makeHit(
                    sectionIndex: sectionIndex,
                    full: ns,
                    match: found,
                    sectionTitle: paginator.book.sections[sectionIndex].title
                )
                hits.append(hit)
                cursor = NSMaxRange(found)
            }
        }
        return hits
    }

    private static func makeHit(
        sectionIndex: Int,
        full: NSString,
        match: NSRange,
        sectionTitle: String
    ) -> SearchHit {
        let beforeLimit = 18
        let afterLimit = 40
        var start = max(0, match.location - beforeLimit)
        let startSeq = full.rangeOfComposedCharacterSequence(at: min(start, full.length - 1))
        start = min(start, startSeq.location)
        var end = min(full.length, NSMaxRange(match) + afterLimit)
        if end > 0 {
            let endSeq = full.rangeOfComposedCharacterSequence(at: end - 1)
            end = max(end, NSMaxRange(endSeq))
            end = min(end, full.length)
        }
        if NSMaxRange(match) > end { end = NSMaxRange(match) }

        let beforeRaw = (start < match.location)
            ? full.substring(with: NSRange(location: start, length: match.location - start))
            : ""
        let matchRaw = full.substring(with: match)
        let afterRaw = (NSMaxRange(match) < end)
            ? full.substring(with: NSRange(location: NSMaxRange(match), length: end - NSMaxRange(match)))
            : ""

        let before = normalizeSnippet(beforeRaw)
        let matched = normalizeSnippet(matchRaw)
        let after = normalizeSnippet(afterRaw)
        let leading = start > 0 ? "…" : ""
        let trailing = end < full.length ? "…" : ""
        let snippet = leading + before + matched + after + trailing
        let highlightLocation = (leading + before).utf16.count
        let highlightLength = max(1, matched.utf16.count)

        var title = TextUtil.cleanTitle(sectionTitle)
        if title.isEmpty { title = "正文" }
        return SearchHit(
            sectionIndex: sectionIndex,
            offset: match.location,
            length: match.length,
            sectionTitle: title,
            snippet: snippet,
            snippetMatchRange: NSRange(location: highlightLocation, length: highlightLength)
        )
    }

    private static func normalizeSnippet(_ raw: String) -> String {
        var flattened = raw
            .replacingOccurrences(of: "\u{2028}", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\u{3000}", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        // Chapter headings are followed by a centered dot ornament in the
        // rendered text. In a one-line search snippet it just reads as noise,
        // so turn it into a quiet spacer between title and body.
        flattened = flattened.replacingOccurrences(
            of: #"·(?:\s*·){2,}"#,
            with: "　",
            options: .regularExpression
        )
        return TextUtil.collapseWhitespace(flattened)
    }
}
