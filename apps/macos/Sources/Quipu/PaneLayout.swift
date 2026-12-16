import SwiftUI

enum RightPane: Equatable {
    case detail, suggestions
}

struct PaneLayout {
    static let listWidth: CGFloat = 360
    static let animation = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.38)

    var sidebarWidth: CGFloat = 270
    var detailWidth: CGFloat = 330
    var suggestionsWidth: CGFloat = 300
    var sidebarFolded = false
    var drawerOpen = false
    private var restore: Restore?
    private var closingForWidth = false

    private struct Restore {
        let width: CGFloat
        let sidebarFolded: Bool
    }

    var sidebarSpan: CGFloat { sidebarWidth + 1.5 }

    func span(_ right: RightPane?) -> CGFloat {
        switch right {
        case .detail: detailWidth + 1
        case .suggestions: suggestionsWidth + 1
        case nil: 0
        }
    }

    func sidebarFits(_ width: CGFloat, beside right: RightPane?) -> Bool {
        width >= sidebarSpan + Self.listWidth + span(right)
    }

    private func room(for right: RightPane, sidebar: Bool) -> CGFloat {
        (sidebar ? sidebarSpan : 0) + Self.listWidth + span(right)
    }

    mutating func closesRight(resizingFrom old: CGFloat, to new: CGFloat, right: RightPane?, sidebar: Bool) -> Bool {
        restore = nil
        if new > old {
            if sidebar, sidebarFolded, sidebarFits(new, beside: right) {
                sidebarFolded = false
                drawerOpen = false
            }
            return false
        }
        if sidebar, !sidebarFolded, !sidebarFits(new, beside: right) { sidebarFolded = true }
        guard let right, new < room(for: right, sidebar: sidebar && !sidebarFolded) else { return false }
        closingForWidth = true
        return true
    }

    mutating func widthShowing(_ right: RightPane, replacing old: RightPane?, at width: CGFloat, sidebar: Bool) -> CGFloat? {
        if old == nil { restore = Restore(width: width, sidebarFolded: sidebarFolded) }
        drawerOpen = false
        if sidebar, !sidebarFolded, !sidebarFits(width, beside: right) { sidebarFolded = true }
        let needed = room(for: right, sidebar: sidebar && !sidebarFolded)
        return width < needed ? needed : nil
    }

    mutating func widthClosingRight(at width: CGFloat, sidebar: Bool) -> CGFloat? {
        defer {
            restore = nil
            closingForWidth = false
        }
        if closingForWidth { return nil }
        if let restore {
            sidebarFolded = restore.sidebarFolded
            return restore.width < width ? restore.width : nil
        }
        if sidebar, sidebarFolded, sidebarFits(width, beside: nil) { sidebarFolded = false }
        return nil
    }

    mutating func showSidebar(_ shown: Bool, at width: CGFloat, beside right: RightPane?) {
        sidebarFolded = shown && !sidebarFits(width, beside: right)
        drawerOpen = sidebarFolded
    }
}
