import Foundation
import TodoCore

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

    static func nextWeek(from today: Day) -> Day {
        today.startOfWeek().adding(days: 7)
    }

    static func laterToday(from now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let later = calendar.date(byAdding: .hour, value: 3, to: now)!
        return calendar.nextDate(after: later, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? later
    }
}
