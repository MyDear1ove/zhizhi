import Foundation
import CryptoKit
import ZhiZhiCore

// MARK: - Persisted models

struct LibraryEntry: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var author: String
    var format: String
    var fileName: String
    var originalPath: String?
    var totalCharacters: Int
    var sectionCount: Int
    var addedAt: Date
    var lastOpenedAt: Date
    var isBuiltIn: Bool
}

struct ReadingPosition: Codable, Equatable {
    var sectionIndex: Int
    var characterOffset: Int
    var progress: Double
    var updatedAt: Date
}

struct CodableRect: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(_ rect: CGRect) {
        x = Double(rect.origin.x)
        y = Double(rect.origin.y)
        width = Double(rect.size.width)
        height = Double(rect.size.height)
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

struct AppState: Codable {
    var books: [LibraryEntry] = []
    var positions: [String: ReadingPosition] = [:]
    var lastBookID: String?
    var settings: ReaderSettings = ReaderSettings()
    var windowFrame: CodableRect?
}

// MARK: - Store

@MainActor
final class BookStore {
    let dataDir: URL
    let booksDir: URL
    let stateURL: URL
    private(set) var state: AppState
    private var pendingSaveTask: Task<Void, Never>?

    init(dataDir: URL) throws {
        self.dataDir = dataDir
        self.booksDir = dataDir.appendingPathComponent("Books", isDirectory: true)
        self.stateURL = dataDir.appendingPathComponent("state.json")
        try FileManager.default.createDirectory(at: booksDir, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: stateURL) {
            do {
                let decoded = try Self.makeStateDecoder().decode(AppState.self, from: data)
                self.state = decoded
            } catch {
                // Preserve an unreadable state file instead of overwriting it.
                let stamp = Int(Date().timeIntervalSince1970)
                let backup = dataDir.appendingPathComponent("state.unreadable-\(stamp).json")
                try? FileManager.default.copyItem(at: stateURL, to: backup)
                self.state = AppState()
            }
        } else {
            self.state = AppState()
        }
        ensureBuiltInGuide()
    }

    /// `saveNow()` writes dates as ISO-8601 strings, so reading state must use
    /// the same convention. The custom strategy also accepts reference-date
    /// numbers so a state written by an older development build still opens.
    static func makeStateDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                let formatter = ISO8601DateFormatter()
                if let date = formatter.date(from: text) { return date }
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: text) { return date }
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO-8601 date: \(text)")
            }
            if let seconds = try? container.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: seconds)
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported date representation")
        }
        return decoder
    }

    var settings: ReaderSettings {
        get { state.settings }
        set { state.settings = newValue; scheduleSave() }
    }

    var windowFrame: CGRect? {
        get { state.windowFrame?.cgRect }
        set { state.windowFrame = newValue.map(CodableRect.init); scheduleSave() }
    }

    var library: [LibraryEntry] {
        state.books.sorted {
            if $0.lastOpenedAt != $1.lastOpenedAt { return $0.lastOpenedAt > $1.lastOpenedAt }
            return $0.addedAt > $1.addedAt
        }
    }

    func entry(id: String) -> LibraryEntry? {
        state.books.first(where: { $0.id == id })
    }

    func position(for id: String) -> ReadingPosition? {
        state.positions[id]
    }

    func setPosition(_ position: ReadingPosition, for id: String) {
        state.positions[id] = position
        scheduleSave()
    }

    func loadBook(_ entry: LibraryEntry) throws -> EBook {
        if entry.isBuiltIn { return BuiltInGuide.book }
        let url = contentURL(for: entry.id)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BookError.unreadable("找不到《\(entry.title)》的正文文件。请重新把原书拖进窗口导入一次。")
        }
        do {
            return try JSONDecoder().decode(EBook.self, from: data)
        } catch {
            throw BookError.corrupted("《\(entry.title)》的本地缓存已损坏。请重新导入原书。")
        }
    }

    func saveBook(_ book: EBook, id: String) throws {
        try FileManager.default.createDirectory(at: booksDir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(book)
        try data.write(to: contentURL(for: id), options: .atomic)
    }

    /// Returns true when the book was newly added, false when it already existed.
    @discardableResult
    func addBook(_ book: EBook, id: String, fileName: String, originalPath: String?) throws -> Bool {
        if state.books.contains(where: { $0.id == id }) { return false }
        try saveBook(book, id: id)
        let now = Date()
        let entry = LibraryEntry(
            id: id,
            title: book.title,
            author: book.author,
            format: book.format,
            fileName: fileName,
            originalPath: originalPath,
            totalCharacters: book.totalWeight,
            sectionCount: book.sections.count,
            addedAt: now,
            lastOpenedAt: now,
            isBuiltIn: false
        )
        state.books.append(entry)
        state.lastBookID = id
        scheduleSave()
        return true
    }

    func markOpened(id: String) {
        if let idx = state.books.firstIndex(where: { $0.id == id }) {
            let now = Date()
            if now.timeIntervalSince(state.books[idx].lastOpenedAt) > 0.8 {
                state.books[idx].lastOpenedAt = now
            }
        }
        state.lastBookID = id
        scheduleSave()
    }

    func scheduleSave() {
        pendingSaveTask?.cancel()
        pendingSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func flush() {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        saveNow()
    }

    func saveNow() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(state)
            try data.write(to: stateURL, options: .atomic)
        } catch {
            NSLog("ZhiZhi could not save state: %@", String(describing: error))
        }
    }

    private func ensureBuiltInGuide() {
        guard !state.books.contains(where: { $0.id == BuiltInGuide.id }) else { return }
        let guide = BuiltInGuide.book
        let entry = LibraryEntry(
            id: BuiltInGuide.id,
            title: BuiltInGuide.title,
            author: BuiltInGuide.author,
            format: BuiltInGuide.format,
            fileName: "",
            originalPath: nil,
            totalCharacters: guide.totalWeight,
            sectionCount: guide.sections.count,
            addedAt: Date(timeIntervalSinceReferenceDate: 0),
            lastOpenedAt: Date(timeIntervalSinceReferenceDate: 0),
            isBuiltIn: true
        )
        state.books.append(entry)
    }

    private func contentURL(for id: String) -> URL {
        booksDir.appendingPathComponent("\(id).book.json")
    }

    static func identifier(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    static let dataDirectoryName = "吱吱"
    /// Folder used by the app before its rename. Kept only so existing readers
    /// can be moved, intact, to the new Application Support location.
    static let legacyDataDirectoryName = "只字"

    static func applicationSupportBase() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    }

    static func defaultDataDirectory() -> URL {
        applicationSupportBase().appendingPathComponent(dataDirectoryName, isDirectory: true)
    }

    /// One-time, same-volume rename of the old default data folder. Explicit
    /// `--data-dir` and environment-selected folders never pass through here.
    /// Returns the active data directory; throws only if a migration is needed
    /// and cannot be completed, leaving the old folder untouched in that case.
    @discardableResult
    static func migrateLegacyDefaultDataIfNeeded(base: URL? = nil, fileManager: FileManager = .default) throws -> URL {
        let baseURL = base ?? applicationSupportBase()
        let destination = baseURL.appendingPathComponent(dataDirectoryName, isDirectory: true)
        let legacy = baseURL.appendingPathComponent(legacyDataDirectoryName, isDirectory: true)
        var destinationIsDirectory: ObjCBool = false
        var legacyIsDirectory: ObjCBool = false
        let destinationExists = fileManager.fileExists(atPath: destination.path, isDirectory: &destinationIsDirectory)
        guard fileManager.fileExists(atPath: legacy.path, isDirectory: &legacyIsDirectory), legacyIsDirectory.boolValue else {
            return destination
        }
        // An empty destination carries no user data and may be replaced by the
        // real legacy folder. A non-empty destination always wins.
        if destinationExists {
            let entries = (try? fileManager.contentsOfDirectory(atPath: destination.path)) ?? []
            guard entries.isEmpty else { return destination }
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: legacy, to: destination)
        return destination
    }
}
