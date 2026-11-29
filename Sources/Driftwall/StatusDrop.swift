import AppKit

/// Lets you drag pictures straight onto the Driftwall icon in the menu bar.
/// It sits invisibly on top of the icon: clicks go through to the menu, only drags are caught.
final class StatusDropView: NSView {
    var onDrop: (([URL]) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
             .mouseMoved, .mouseEntered, .mouseExited, .scrollWheel:
            return nil
        default:
            return super.hitTest(point)
        }
    }

    private func pictures(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { ImageDrop.isPicture($0) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !pictures(sender).isEmpty else { return [] }
        (superview as? NSButton)?.highlight(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        (superview as? NSButton)?.highlight(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        (superview as? NSButton)?.highlight(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = pictures(sender)
        (superview as? NSButton)?.highlight(false)
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }
}

@MainActor
enum StatusDrop {
    private static var attempts = 0

    /// The menu bar icon appears a moment after launch, so look for it a few times.
    static func install() {
        if let button = findButton() {
            guard !button.subviews.contains(where: { $0 is StatusDropView }) else { return }
            let view = StatusDropView(frame: button.bounds)
            view.autoresizingMask = [.width, .height]
            view.onDrop = { urls in
                let added = ImageDrop.add(urls)
                flash(button, success: added > 0)
            }
            button.addSubview(view)
            return
        }
        attempts += 1
        guard attempts < 20 else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            install()
        }
    }

    private static func findButton() -> NSButton? {
        for window in NSApp.windows where String(describing: type(of: window)).contains("StatusBar") {
            if let content = window.contentView, let button = firstButton(in: content) { return button }
        }
        return nil
    }

    private static func firstButton(in view: NSView) -> NSButton? {
        if let button = view as? NSButton { return button }
        for sub in view.subviews { if let found = firstButton(in: sub) { return found } }
        return nil
    }

    /// The icon turns into a tick for a moment to say it worked.
    private static func flash(_ button: NSButton, success: Bool) {
        let original = button.image
        let name = success ? "checkmark.circle.fill" : "xmark.circle"
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            button.image = original
        }
    }
}
