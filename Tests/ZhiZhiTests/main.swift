import Foundation

let suite = ReaderTests()
let tests: [(String, () throws -> Void)] = [
    ("TXT: UTF-8, metadata, chapters, wrapped lines", suite.testTXTUTF8MetadataChaptersAndWrappedLines),
    ("TXT: GB18030 and UTF-16 detection", suite.testTXTEncodingDetection),
    ("TXT: chapterless long text chunking and TOC", suite.testTXTWithoutHeadingsIsChunkedWithUsefulTOC),
    ("Errors: empty TXT and unsupported KFX", suite.testEmptyAndUnsupportedFiles),
    ("HTML: entities, nesting, script/style skipping", suite.testHTMLBlockParser),
    ("EPUB: metadata, spine, percent-decoding, nav", suite.testEPUBMetadataSpineDecodingAndNavigation),
    ("ZIP/EPUB: entries and corrupt archive errors", suite.testZipEntriesAndCorruptEPUB),
    ("MOBI: PalmDOC compression and trailing bytes", suite.testMOBIPalmDocAndTrailingEntry),
    ("AZW3: KF8 markup and two trailing entries", suite.testAZW3TwoTrailingEntriesAndKF8Markup),
    ("MOBI: CP1252 and DRM error", suite.testMOBICP1252AndEncryptedErrors),
    ("PalmDOC primitives and trailing-entry stripping", suite.testPalmDocPrimitives),
    ("FB2: metadata, sections, skipped notes", suite.testFB2),
    ("HTML file parser", suite.testHTMLFile),
    ("Markdown: front matter, blocks, inline cleanup", suite.testMarkdown),
    ("RTF: metadata, headings, Unicode", suite.testRTF),
    ("DOCX: styles, metadata, body extraction", suite.testDOCX),
    ("PDF: reflow and chapter recognition", suite.testPDFReflowAndChapters),
    ("PDF: scanned/no-text message", suite.testScannedPDFReportsNoText),
    ("Pagination: every character, clean page breaks", suite.testPaginationPreservesEveryCharacter),
    ("Pagination: offset mapping and relayout", suite.testPaginationOffsetMappingAndRelayout),
    ("Renderer: transparent ink/shadow, typefaces, themes", suite.testRenderThemes),
    ("Settings: migration, new defaults, stepping", suite.testSettingsMigrationAndStepping),
    ("Pagination: per-page line cap and resize cap", suite.testLinesPerPagePagination),
    ("Search: hits, snippets, page mapping, case", suite.testSearchHitsMapBackToPages),
    ("Assembler: long chapter splitting", suite.testAssemblerSplitsLongChapter),
    ("Performance: 100-chapter novel smoke test", suite.testNovelScaleSmoke),
]

print("ZhiZhi reader test suite — \(tests.count) tests")
var failedTests = 0
let suiteStart = Date()
for (index, test) in tests.enumerated() {
    let before = testFailures.count
    let start = Date()
    do {
        try test.1()
    } catch let failure as TestFailure {
        recordFailure("aborted: \(failure.message)")
    } catch {
        recordFailure("unexpected error: \(error)")
    }
    let elapsed = Date().timeIntervalSince(start)
    let newFailures = testFailures[before...]
    if newFailures.isEmpty {
        print(String(format: "  ✓ %02d  %-52@ (%.3fs)", index + 1, test.0 as NSString, elapsed))
    } else {
        failedTests += 1
        print(String(format: "  ✗ %02d  %-52@ (%.3fs)", index + 1, test.0 as NSString, elapsed))
        for failure in newFailures { print("         \(failure)") }
    }
}
let totalTime = Date().timeIntervalSince(suiteStart)
print("\n\(testAssertions) assertions · \(tests.count - failedTests)/\(tests.count) tests passed · \(String(format: "%.2fs", totalTime))")
if !testFailures.isEmpty {
    print("\(testFailures.count) assertion failure(s).")
    exit(1)
}
