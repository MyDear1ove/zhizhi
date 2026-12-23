import AppKit

/// A transparent, borderless window. It still becomes key/main so keyboard
/// reading works normally, and accepts files dropped anywhere on its surface.
final class ReaderWindow: NSWindow {
    var onKeyDown: ((NSEvent) -> Bool)?
    var onDropURLs: (([URL]) -> Void)?
    var onDragActiveChanged: ((Bool) -> Void)?
    private var dragActive = false

    init(frame: NSRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
        animationBehavior = .utilityWindow
        // Keep enough height for a comfortable page and for the first rows of
        // the typography panel to remain reachable without hunting for them.
        minSize = NSSize(width: 560, height: 600)
        collectionBehavior = [.fullScreenPrimary]
        registerForDraggedTypes([.fileURL])
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if onKeyDown?(event) == true { return }
        super.keyDown(with: event)
    }

    // MARK: - Drag and drop

    private func droppedFileURLs(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [NSURL]
        let urls = (objects ?? []).map { $0 as URL }
        return urls.filter { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }
    }

    private func updateDragActive(_ active: Bool) {
        guard dragActive != active else { return }
        dragActive = active
        onDragActiveChanged?(active)
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !droppedFileURLs(from: sender).isEmpty else { return [] }
        updateDragActive(true)
        return .copy
    }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFileURLs(from: sender).isEmpty ? [] : .copy
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        updateDragActive(false)
    }

    func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !droppedFileURLs(from: sender).isEmpty
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedFileURLs(from: sender)
        updateDragActive(false)
        guard !urls.isEmpty else { return false }
        onDropURLs?(urls)
        return true
    }

    func concludeDragOperation(_ sender: NSDraggingInfo?) {
        updateDragActive(false)
    }
}
