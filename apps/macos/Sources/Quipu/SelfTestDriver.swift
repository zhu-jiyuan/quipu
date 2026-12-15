#if DEBUG
import AppKit
import TodoCore
import UniformTypeIdentifiers

@MainActor
final class Driver {
    private let model: AppModel
    private let snapshots: URL
    private let check: (String, Bool) -> Void

    var window: NSWindow { model.mainWindow! }

    init(model: AppModel, snapshots: URL, check: @escaping (String, Bool) -> Void) {
        self.model = model
        self.snapshots = snapshots
        self.check = check
        Self.letWindowsActAsKey()
    }

    /// A window that is not key ignores clicks, row selection and typing, and only the frontmost app has
    /// a key window. So every window here says it is key, and `click` tells the one it clicks so.
    private static func letWindowsActAsKey() {
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        for selector in [#selector(getter: NSWindow.isKeyWindow), #selector(getter: NSWindow.isMainWindow)] {
            method_setImplementation(class_getInstanceMethod(NSWindow.self, selector)!, imp_implementationWithBlock(yes))
        }
    }

    func exists(_ id: String) -> Bool { TestRegistry.visible(id) != nil }

    func text(_ id: String) -> String? { TestRegistry.visible(id)?.value }

    func frame(of id: String) -> CGRect? { TestRegistry.visible(id)?.frame }

    var popover: NSWindow? { shownWindow("Popover") }

    var quickAddPanel: NSWindow? { shownWindow("QuickAddPanel") }

    private func shownWindow(_ className: String) -> NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.className.contains(className) }
    }

    func pause(_ seconds: Double = 0.25) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    func scroll(_ window: NSWindow, toEnd: Bool) {
        func scrolls(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls) }
        for scroll in scrolls(window.contentView!) {
            scroll.documentView?.scroll(NSPoint(x: 0, y: toEnd ? scroll.documentView!.bounds.maxY : 0))
        }
    }

    func snapshot(_ name: String, of target: NSWindow? = nil) async {
        await pause(0.3)
        let window = target ?? self.window
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return check("snapshot \(name)", false) }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: snapshots.appendingPathComponent("\(name).png"))
    }

    func click(_ id: String, in target: NSWindow? = nil, with modifiers: NSEvent.ModifierFlags = []) async {
        let window = target ?? self.window
        guard let point = center(of: id, in: window) else { return check("element exists: \(id)", false) }
        window.becomeKey()
        // A table tracks a click in a loop of its own that takes the mouse-up from the queue, so the up
        // is queued before the down is sent.
        NSApp.postEvent(mouseEvent(.leftMouseUp, at: point, in: window, with: modifiers), atStart: false)
        NSApp.sendEvent(mouseEvent(.leftMouseDown, at: point, in: window, with: modifiers))
        await pause()
    }

    func click(at point: NSPoint) async {
        window.becomeKey()
        NSApp.postEvent(mouseEvent(.leftMouseUp, at: point, in: window), atStart: false)
        NSApp.sendEvent(mouseEvent(.leftMouseDown, at: point, in: window))
        await pause()
    }

    func marquee(from start: NSPoint, to end: NSPoint, with modifiers: NSEvent.ModifierFlags = []) async {
        window.becomeKey()
        let points = (1...6).map { step in
            NSPoint(x: start.x + (end.x - start.x) * CGFloat(step) / 6, y: start.y + (end.y - start.y) * CGFloat(step) / 6)
        }
        let events = [mouseEvent(.leftMouseDown, at: start, in: window, with: modifiers)]
            + points.map { mouseEvent(.leftMouseDragged, at: $0, in: window, with: modifiers) }
            + [mouseEvent(.leftMouseUp, at: end, in: window, with: modifiers)]
        for event in events {
            NSApp.postEvent(event, atStart: false)
            await pause(0.03)
        }
        await pause()
    }

    func contextMenu(_ id: String) -> [String] {
        center(of: id, in: window).map(contextMenu(at:)) ?? []
    }

    func contextMenu(at point: NSPoint) -> [String] {
        menu(at: point)?.items.map(\.title) ?? []
    }

    func choose(_ title: String, inMenuOf id: String) async {
        let found = center(of: id, in: window).flatMap(menu(at:)).flatMap { item(titled: title, in: $0) }
        guard let found, let menu = found.menu else { return check("the menu of \(id) has \(title)", false) }
        menu.performActionForItem(at: menu.index(of: found))
        await pause()
    }

    private func menu(at point: NSPoint) -> NSMenu? {
        let event = mouseEvent(.rightMouseDown, at: point, in: window)
        var view = window.contentView?.superview?.hitTest(point)
        while let current = view {
            if let menu = current.menu(for: event) {
                menu.delegate?.menuNeedsUpdate?(menu)
                return menu
            }
            view = current.superview
        }
        return nil
    }

    private func item(titled title: String, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.title == title { return item }
            if let submenu = item.submenu {
                submenu.delegate?.menuNeedsUpdate?(submenu)
                if let found = self.item(titled: title, in: submenu) { return found }
            }
        }
        return nil
    }

    private func center(of id: String, in window: NSWindow, offset: CGFloat = 0) -> NSPoint? {
        frame(of: id).map { NSPoint(x: $0.midX, y: window.frame.height - ($0.midY + offset)) }
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, with modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseDown || type == .leftMouseDragged ? 1 : 0
        )!
    }

    func type(_ text: String, in target: NSWindow? = nil) async {
        guard let editor = (target ?? window).firstResponder as? NSTextView else {
            return check("a text field has focus to type \"\(text)\"", false)
        }
        editor.insertText(text, replacementRange: editor.selectedRange())
        await pause()
    }

    func selectAll(in target: NSWindow? = nil) {
        ((target ?? window).firstResponder as? NSTextView)?.selectAll(nil)
    }

    func pressReturn(_ modifiers: NSEvent.ModifierFlags = [], in target: NSWindow? = nil) async {
        await press("\r", keyCode: 36, modifiers, in: target ?? window)
    }

    func pressEscape() async {
        await press("\u{1b}", keyCode: 53, in: window)
    }

    func clickDockIcon() async {
        let reopen = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
            targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        _ = try? reopen.sendEvent(options: [.noReply], timeout: 1)
        await pause(0.8)
    }

    private func press(_ characters: String, keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) async {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        )!
        // The app offers a ⌘ key to its key window's shortcuts before sending it on; it has no key window
        // here, so the window is given both in that order.
        if !(modifiers.contains(.command) && window.performKeyEquivalent(with: event)) { window.sendEvent(event) }
        await pause()
    }

    private static let shortcutModifiers: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

    private var menuItems: [NSMenuItem] {
        func walk(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { [$0] + ($0.submenu.map(walk) ?? []) }
        }
        return NSApp.mainMenu.map(walk) ?? []
    }

    private var shortcutItems: [NSMenuItem] { menuItems.filter { !$0.keyEquivalent.isEmpty } }

    var sharedShortcuts: [String] {
        let keys = shortcutItems.map {
            "\($0.keyEquivalentModifierMask.intersection(Self.shortcutModifiers).rawValue)-\($0.keyEquivalent.lowercased())"
        }
        return Dictionary(grouping: keys, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
    }

    /// A synthetic key event does not match items the way a hardware one does (a synthetic ⌘⇧Z can land
    /// on Undo), so the item is looked up by its binding.
    func menuKey(_ key: String, _ modifiers: NSEvent.ModifierFlags = [.command]) async {
        let name = "\(modifiers.contains(.shift) ? "⌘⇧" : "⌘")\(key.uppercased())"
        let item = shortcutItems.first {
            $0.keyEquivalent.lowercased() == key && $0.keyEquivalentModifierMask.intersection(Self.shortcutModifiers) == modifiers
        }
        guard let item else { return check("menu has shortcut \(name)", false) }
        await perform(item, "\(name) is \"\(item.title)\" and enabled")
    }

    func menuCommand(_ title: String) async {
        guard let item = menuItems.first(where: { $0.title == title }) else { return check("menu has \(title)", false) }
        await perform(item, "\(title) is in the menu and enabled")
    }

    private func perform(_ item: NSMenuItem, _ claim: String) async {
        let menu = item.menu!
        menu.update()
        await pause(0.1)
        check(claim, item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
        await pause()
    }

    func drag(_ source: String, onto target: String, offset: CGFloat = 0, hover: Double = 0.1) async -> Bool {
        guard let from = center(of: source, in: window), let drag = SyntheticDrag(ofRowAt: from, in: window) else { return false }
        return await drop(drag, onto: target, offset: offset, hover: hover)
    }

    func drag(_ dragged: Dragged, onto target: String, offset: CGFloat = 0, hover: Double = 0.1) async -> Bool {
        await drop(SyntheticDrag(of: model.beginDrag(dragged)), onto: target, offset: offset, hover: hover)
    }

    private func drop(_ drag: SyntheticDrag, onto target: String, offset: CGFloat, hover: Double) async -> Bool {
        guard let to = center(of: target, in: window, offset: offset), let root = window.contentView else { return false }
        drag.draggingLocation = to
        drag.draggingDestinationWindow = window
        guard let destination = drag.destination(in: root) else { return false }
        var operation = destination.draggingEntered(drag)
        let until = Date().addingTimeInterval(hover)
        repeat {
            await pause(0.1)
            operation = destination.draggingUpdated(drag)
        } while Date() < until
        guard !operation.isEmpty else {
            destination.draggingExited(drag)
            return false
        }
        let done = destination.prepareForDragOperation(drag) && destination.performDragOperation(drag)
        destination.concludeDragOperation(drag)
        await pause(0.3)
        return done
    }
}

private final class SyntheticDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("quipu-self-test-drag"))
    var draggingLocation = NSPoint.zero
    weak var draggingDestinationWindow: NSWindow?
    private(set) var draggingSource: Any?
    var draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    let draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    init(of text: String) {
        super.init()
        draggingPasteboard.clearContents()
        draggingPasteboard.setString(text, forType: .string)
    }

    @MainActor
    init?(ofRowAt start: NSPoint, in window: NSWindow) {
        super.init()
        guard let table = window.contentView?.tables.first(where: { $0.visibleRect.contains($0.convert(start, from: nil)) }) else { return nil }
        let row = table.row(at: table.convert(start, from: nil))
        let writer = (table as? NSOutlineView).flatMap { outline in
            outline.dataSource?.outlineView?(outline, pasteboardWriterForItem: outline.item(atRow: row) as Any)
        } ?? table.dataSource?.tableView?(table, pasteboardWriterForRow: row)
        guard row >= 0, let writer else { return nil }
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects([writer])
        draggingSource = table
    }

    /// Hit testing would miss it: SwiftUI puts each `onDrop` on a view of its own beside the content.
    func destination(in view: NSView) -> NSView? {
        guard !view.isHidden, view.convert(view.visibleRect.intersection(view.bounds), to: nil).contains(draggingLocation) else { return nil }
        for subview in view.subviews.reversed() {
            if let found = destination(in: subview) { return found }
        }
        let offered = (draggingPasteboard.types ?? []).compactMap { UTType($0.rawValue) }
        let takes = view.registeredDraggedTypes.contains { type in
            UTType(type.rawValue).map { wanted in offered.contains { $0.conforms(to: wanted) } } ?? false
        }
        return takes ? view : nil
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {
        var stop: ObjCBool = false
        for (index, item) in (draggingPasteboard.pasteboardItems ?? []).enumerated() where !stop.boolValue {
            block(NSDraggingItem(pasteboardWriter: item), index, &stop)
        }
    }
}
#endif
