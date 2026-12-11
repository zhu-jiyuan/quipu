import AppKit
import SwiftUI

/// For lists that draw selected rows themselves. SwiftUI has no modifier for this on macOS.
struct HidesListSelectionHighlight: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let root = view.window?.contentView?.superview else { return }
            // SwiftUI flattens panes into one hosting view, so walking up from here also reaches other
            // panes' tables. Pick the table that actually sits under this view.
            let center = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            let table = root.tables.first { $0.enclosingScrollView.map { scroll in
                scroll.convert(scroll.bounds, to: nil).contains(center)
            } ?? false }
            table?.selectionHighlightStyle = .none
        }
    }
}

extension NSView {
    var tables: [NSTableView] {
        (self as? NSTableView).map { [$0] } ?? subviews.flatMap(\.tables)
    }
}
