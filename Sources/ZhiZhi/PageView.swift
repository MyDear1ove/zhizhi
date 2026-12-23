import AppKit

enum PageTurnIntent {
    case previous
    case next
    case center
}

/// The actual reading surface: a transparent NSTextView that displays exactly
/// one laid-out page and never scrolls. Navigation is handled with clean,
/// intentional gestures instead of native scrollbars or chrome.
final class ReaderPageView: NSTextView {
    var onTurn: ((PageTurnIntent) -> Void)?
    var onScrollTurn: ((PageTurnIntent) -> Void)?
    var onKey: ((NSEvent) -> Bool)?
    var onMenu: (() -> NSMenu?)?
    var allowSelection = false {
        didSet { isSelectable = allowSelection }
    }

    private var wheelAccumulator: CGFloat = 0
    private var wheelConsumed = false
    private var lastWheelTime = Date.distantPast

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configure()
    }

    private func configure() {
        drawsBackground = false
        isEditable = false
        isSelectable = false
        isRichText = true
        importsGraphics = false
        usesFontPanel = false
        usesFindBar = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        allowsUndo = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        autoresizingMask = []
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        textContainer?.heightTracksTextView = false
        textContainer?.maximumNumberOfLines = 0
        textContainer?.lineBreakMode = .byWordWrapping
        setAccessibilityIdentifier("reader.page")
        setAccessibilityLabel("正文")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool {
        allowSelection && super.acceptsFirstResponder
    }

    override func layout() {
        super.layout()
        let size = CGSize(width: max(1, bounds.width), height: 10_000_000)
        if textContainer?.size.width != size.width {
            textContainer?.size = CGSize(width: size.width, height: 10_000_000)
        }
        layoutManager?.ensureLayout(for: textContainer!)
    }

    func setPage(_ attributed: NSAttributedString) {
        textStorage?.setAttributedString(attributed)
        textContainer?.size = CGSize(width: max(1, bounds.width), height: 10_000_000)
        layoutManager?.ensureLayout(for: textContainer!)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if allowSelection {
            super.mouseDown(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), bounds.width > 0 else { return }
        let fraction = point.x / bounds.width
        if fraction < 0.34 {
            onTurn?(.previous)
        } else if fraction > 0.66 {
            onTurn?(.next)
        } else {
            onTurn?(.center)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        // Momentum events belong to the previous flick; ignoring them keeps a
        // single two-finger swipe to exactly one page, like a paper book.
        if !event.momentumPhase.isEmpty { return }
        let now = Date()
        if now.timeIntervalSince(lastWheelTime) > 0.55 {
            wheelAccumulator = 0
            wheelConsumed = false
        }
        lastWheelTime = now
        if event.phase == .began {
            wheelAccumulator = 0
            wheelConsumed = false
        }
        wheelAccumulator += event.scrollingDeltaY

        if event.hasPreciseScrollingDeltas {
            if !wheelConsumed, abs(wheelAccumulator) > 42 {
                wheelConsumed = true
                onScrollTurn?(wheelAccumulator > 0 ? .previous : .next)
            }
        } else if !wheelConsumed, abs(wheelAccumulator) >= 1 {
            wheelConsumed = true
            onScrollTurn?(wheelAccumulator > 0 ? .previous : .next)
            wheelAccumulator = 0
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                guard let self = self else { return }
                self.wheelConsumed = false
                self.wheelAccumulator = 0
            }
        }
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu?()
    }
}
