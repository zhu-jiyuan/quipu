import AppKit
import SwiftUI

/// For lists that draw selected rows themselves. SwiftUI has no modifier for this on macOS.
struct HidesListSelectionHighlight: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { view.tableBeneath?.selectionHighlightStyle = .none }
    }
}

extension NSView {
    var tables: [NSTableView] {
        (self as? NSTableView).map { [$0] } ?? subviews.flatMap(\.tables)
    }

    var tableBeneath: NSTableView? {
        guard let root = window?.contentView?.superview else { return nil }
        // SwiftUI flattens panes into one hosting view, so walking up from here also reaches other
        // panes' tables. Pick the table that actually sits under this view.
        let center = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
        return root.tables.first { $0.enclosingScrollView.map { scroll in
            scroll.convert(scroll.bounds, to: nil).contains(center)
        } ?? false }
    }
}
