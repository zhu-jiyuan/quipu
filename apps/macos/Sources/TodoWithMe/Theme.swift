import AppKit
import SwiftUI
import TodoCore

/// List backgrounds are drawn in code; the app ships no image assets.
struct AppTheme: Identifiable, Hashable {
    let id: String
    let colors: [Color]

    static let all: [AppTheme] = [
        AppTheme(id: "blue", colors: [rgb(0x2F6FDE), rgb(0x4C8FE8)]),
        AppTheme(id: "purple", colors: [rgb(0x6B55C9), rgb(0x8B74DD)]),
        AppTheme(id: "rose", colors: [rgb(0xC2477F), rgb(0xDB6A9B)]),
        AppTheme(id: "red", colors: [rgb(0xC6443F), rgb(0xDF6A5F)]),
        AppTheme(id: "green", colors: [rgb(0x2F8F5B), rgb(0x4DAA78)]),
        AppTheme(id: "teal", colors: [rgb(0x18808F), rgb(0x34A0AE)]),
        AppTheme(id: "grey", colors: [rgb(0x5D6673), rgb(0x7E8794)]),
        AppTheme(id: "dawn", colors: [rgb(0xE88D67), rgb(0xD45D79), rgb(0x6A5ACD)]),
        AppTheme(id: "ocean", colors: [rgb(0x0F4C81), rgb(0x1C8FB0), rgb(0x57C4B6)]),
        AppTheme(id: "forest", colors: [rgb(0x1E4D3A), rgb(0x2F7A54), rgb(0x9DBF6B)]),
        AppTheme(id: "dusk", colors: [rgb(0x25255E), rgb(0x5B3C88), rgb(0xC0587E)]),
        AppTheme(id: "ember", colors: [rgb(0x7A1F2B), rgb(0xC6503A), rgb(0xE9A23B)]),
    ]

    static func named(_ id: String) -> AppTheme {
        all.first { $0.id == id } ?? all[0]
    }

    static func defaultName(forSmartList key: String) -> String {
        switch key {
        case "myDay": return "ocean"
        case "important": return "rose"
        case "planned": return "teal"
        case "all": return "purple"
        case "completed": return "green"
        default: return "blue"
        }
    }

    /// The theme's own colour on light surfaces; a lightened one on dark surfaces, where the base
    /// colour would not have enough contrast.
    var accent: Color {
        let base = NSColor(colors[0])
        return Color(nsColor: NSColor(name: nil) { appearance in
            guard appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua else { return base }
            return base.usingColorSpace(.sRGB)?.blended(withFraction: 0.5, of: .white) ?? base
        })
    }

    var background: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private func rgb(_ hex: Int) -> Color {
    Color(
        red: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255
    )
}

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

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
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
