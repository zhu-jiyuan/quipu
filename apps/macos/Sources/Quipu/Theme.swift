import AppKit
import SwiftUI
import TodoCore

/// Turns off the system's selection drawing for the table behind a SwiftUI List, for lists that draw
/// selected rows themselves. SwiftUI has no modifier for this on macOS.
struct HidesListSelectionHighlight: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let root = view.window?.contentView?.superview else { return }
            // SwiftUI flattens panes into one hosting view, so walking up from here also reaches the
            // sidebar's table. Pick the table that actually sits under this view.
            let center = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            let tables = Self.tables(in: root)
            let table = tables.first { $0.enclosingScrollView.map { scroll in
                scroll.convert(scroll.bounds, to: nil).contains(center)
            } ?? false }
            table?.selectionHighlightStyle = .none
        }
    }

    private static func tables(in view: NSView) -> [NSTableView] {
        if let table = view as? NSTableView { return [table] }
        return view.subviews.flatMap(tables)
    }
}

/// Fixed palette for the built-in categories; anything typed as a #tag gets a neutral chip.
enum TaskCategory: String, CaseIterable {
    case blue = "Blue category"
    case green = "Green category"
    case orange = "Orange category"
    case purple = "Purple category"
    case red = "Red category"
    case yellow = "Yellow category"

    var color: Color {
        switch self {
        case .blue: return .blue
        case .green: return .green
        case .orange: return .orange
        case .purple: return .purple
        case .red: return .red
        case .yellow: return .yellow
        }
    }

    static func color(for name: String) -> Color {
        TaskCategory(rawValue: name)?.color ?? .secondary
    }

    static func displayName(_ name: String) -> String {
        TaskCategory(rawValue: name) != nil ? L(name) : name
    }
}

enum DateText {
    static func day(_ day: Day, today: Day) -> String {
        if day == today { return L("Today") }
        if day == today.adding(days: 1) { return L("Tomorrow") }
        if day == today.adding(days: -1) { return L("Yesterday") }
        let date = day.date(hour: 12)
        if day > today, day < today.adding(days: 7) {
            return date.formatted(Date.FormatStyle().weekday(.wide))
        }
        if day.year == today.year {
            return date.formatted(Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day())
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func reminder(_ date: Date, today: Day) -> String {
        "\(time(date)), \(day(Day(date), today: today))"
    }

    static func recurrence(_ rule: Recurrence) -> String {
        switch (rule.unit, rule.interval, rule.weekdays) {
        case (.week, 1, [2, 3, 4, 5, 6]): return L("Weekdays")
        case (.day, 1, _): return L("Daily")
        case (.week, 1, []): return L("Weekly")
        case (.month, 1, _): return L("Monthly")
        case (.year, 1, _): return L("Yearly")
        case (.day, let n, _): return L("Every %d days", n)
        case (.week, let n, let days):
            let base = n == 1 ? L("Weekly") : L("Every %d weeks", n)
            let symbols = Calendar.current.shortWeekdaySymbols
            let names = days.sorted().map { symbols[$0 - 1] }.joined(separator: ", ")
            return names.isEmpty ? base : "\(base): \(names)"
        case (.month, let n, _): return L("Every %d months", n)
        case (.year, let n, _): return L("Every %d years", n)
        }
    }

    /// Next week's start, as the "Next week" shortcut means it.
    static func nextWeek(from today: Day) -> Day {
        let calendar = Calendar.current
        let offset = (today.weekday() - calendar.firstWeekday + 7) % 7
        return today.adding(days: 7 - offset)
    }

    /// Where "Later today" lands: three hours on, rounded up to the hour.
    static func laterToday(from now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let later = calendar.date(byAdding: .hour, value: 3, to: now)!
        return calendar.nextDate(after: later, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? later
    }
}
