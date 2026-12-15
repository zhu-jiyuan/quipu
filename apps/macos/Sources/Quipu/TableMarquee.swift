import AppKit
import SwiftUI

struct TableMarquee: NSViewRepresentable {
    let color: NSColor

    func makeCoordinator() -> Watcher { Watcher() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.watch(beneath: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.color = color
    }

    static func dismantleNSView(_ view: NSView, coordinator: Watcher) {
        coordinator.stop()
    }

    // NSTableView has no rubber band, and SwiftUI's List no way to add one, so the window's left mouse
    // events are watched for a press on the blank space of the table beneath.
    final class Watcher {
        var color = NSColor.controlAccentColor
        private weak var anchor: NSView?
        private weak var table: NSTableView?
        private var monitor: Any?
        private var start: NSPoint?
        private var kept = IndexSet()
        private let frame = NSView()

        init() {
            frame.wantsLayer = true
        }

        func watch(beneath view: NSView) {
            anchor = view
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            switch event.type {
            case .leftMouseDown: begin(event)
            case .leftMouseDragged: start == nil ? event : drag(event)
            case .leftMouseUp: start == nil ? event : end()
            default: event
            }
        }

        private func begin(_ event: NSEvent) -> NSEvent? {
            guard let table = anchor?.tableBeneath, event.window === table.window else { return event }
            let point = table.convert(event.locationInWindow, from: nil)
            guard table.visibleRect.contains(point), table.row(at: point) == -1 else { return event }
            self.table = table
            start = point
            kept = event.modifierFlags.contains(.command) ? table.selectedRowIndexes : []
            select(kept, in: table)
            return nil
        }

        private func drag(_ event: NSEvent) -> NSEvent? {
            guard let table, let start else { return event }
            table.autoscroll(with: event)
            let point = table.convert(event.locationInWindow, from: nil)
            let rect = NSRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
            show(rect, in: table)
            let rows = table.rows(in: rect)
            select(kept.union(IndexSet(integersIn: rows.location..<rows.location + rows.length)), in: table)
            return nil
        }

        private func end() -> NSEvent? {
            frame.removeFromSuperview()
            start = nil
            table = nil
            return nil
        }

        private func show(_ rect: NSRect, in table: NSTableView) {
            if frame.superview !== table { table.addSubview(frame) }
            frame.frame = rect
            frame.layer?.backgroundColor = color.withAlphaComponent(0.08).cgColor
            frame.layer?.borderColor = color.withAlphaComponent(0.6).cgColor
            frame.layer?.borderWidth = 1
            frame.layer?.cornerRadius = 3
        }

        private func select(_ rows: IndexSet, in table: NSTableView) {
            let allowed = rows.filteredIndexSet { table.delegate?.tableView?(table, shouldSelectRow: $0) ?? true }
            let chosen = table.delegate?.tableView?(table, selectionIndexesForProposedSelection: allowed) ?? allowed
            if chosen != table.selectedRowIndexes { table.selectRowIndexes(chosen, byExtendingSelection: false) }
        }
    }
}
