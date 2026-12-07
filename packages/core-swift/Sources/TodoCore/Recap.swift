import Foundation

/// The quick choices for a recap. Each runs from its first day up to today.
public enum RecapPeriod: String, CaseIterable, Sendable {
    case today, week, month, year

    public func start(today: Day, calendar: Calendar) -> Day {
        switch self {
        case .today: return today
        case .week: return today.adding(days: -((today.weekday(calendar: calendar) - calendar.firstWeekday + 7) % 7), calendar: calendar)
        case .month: return Day(year: today.year, month: today.month, day: 1)
        case .year: return Day(year: today.year, month: 1, day: 1)
        }
    }

    /// What a period is compared with: the same days a month or a year back, else as many days just before.
    public static func comparison(for period: RecapPeriod?, start: Day, end: Day, calendar: Calendar) -> (start: Day, end: Day) {
        func shift(_ day: Day, _ component: Calendar.Component, _ value: Int) -> Day {
            Day(calendar.date(byAdding: component, value: value, to: day.date(calendar: calendar, hour: 12))!, calendar: calendar)
        }
        switch period {
        case .month: return (shift(start, .month, -1), shift(end, .month, -1))
        case .year: return (shift(start, .year, -1), shift(end, .year, -1))
        default:
            let length = calendar.dateComponents([.day], from: start.date(calendar: calendar), to: end.date(calendar: calendar)).day! + 1
            return (start.adding(days: -length, calendar: calendar), end.adding(days: -length, calendar: calendar))
        }
    }
}

/// What was done from one day through another: the record a recap prints.
public struct Recap: Equatable, Sendable {
    public struct ListCount: Equatable, Sendable {
        public var listID: ID
        public var count: Int
    }

    public var start: Day
    public var end: Day
    /// Completed in the period, in the order they were done.
    public var tasks: [TodoTask]
    /// The lists they were in, most done first.
    public var lists: [ListCount]
    public var important: Int
    /// Ticked steps of those tasks. Steps keep no time of their own, so they count with their task.
    public var steps: Int
    public var byDay: [Day: Int]
    /// Tasks done in each hour of the day, 0 to 23.
    public var byHour: [Int]
    /// The day the most was done, the earlier one on a tie.
    public var busiestDay: Day?
    /// Done in the period being compared with, if one was given.
    public var previousCount: Int?
    /// Days in a row with something done, up to the period's last day (or the day before, if that one is
    /// still empty), counted back past the period's start.
    public var streak: Int
    /// The longest such run inside the period.
    public var longestStreak: Int
    /// The completions earliest and latest in their day.
    public var earliest: Date?
    public var latest: Date?

    public var activeDays: Int { byDay.count }
    public var busiestCount: Int { busiestDay.flatMap { byDay[$0] } ?? 0 }
}

extension Queries {
    public func recap(from start: Day, through end: Day, comparedWith previous: (start: Day, end: Day)? = nil) -> Recap {
        let done = state.tasks.values.filter { $0.completedAt != nil }
        let day = { (task: TodoTask) in Day(task.completedAt!, calendar: self.calendar) }
        let tasks = done.filter { (start...end).contains(day($0)) }
            .sorted { ($0.completedAt!, $0.id) < ($1.completedAt!, $1.id) }
        let byDay = Dictionary(grouping: tasks, by: day).mapValues(\.count)
        var byHour = Array(repeating: 0, count: 24)
        for task in tasks { byHour[calendar.component(.hour, from: task.completedAt!)] += 1 }
        let order = Dictionary(uniqueKeysWithValues: sidebarOrderedLists().enumerated().map { ($1.id, $0) })
        let lists = Dictionary(grouping: tasks, by: \.listID)
            .map { Recap.ListCount(listID: $0.key, count: $0.value.count) }
            .sorted { a, b in
                a.count != b.count ? a.count > b.count : (order[a.listID] ?? .max, a.listID) < (order[b.listID] ?? .max, b.listID)
            }
        let ids = Set(tasks.map(\.id))
        let minutes = { (task: TodoTask) -> Int in
            let time = self.calendar.dateComponents([.hour, .minute], from: task.completedAt!)
            return time.hour! * 60 + time.minute!
        }

        let doneDays = Set(done.map(day))
        var streak = 0
        var cursor = doneDays.contains(end) ? end : end.adding(days: -1, calendar: calendar)
        while doneDays.contains(cursor) {
            streak += 1
            cursor = cursor.adding(days: -1, calendar: calendar)
        }
        var longest = 0
        var run = 0
        var walk = start
        while walk <= end {
            run = byDay[walk] == nil ? 0 : run + 1
            longest = max(longest, run)
            walk = walk.adding(days: 1, calendar: calendar)
        }

        return Recap(
            start: start,
            end: end,
            tasks: tasks,
            lists: lists,
            important: tasks.filter(\.isImportant).count,
            steps: state.steps.values.filter { $0.isCompleted && ids.contains($0.taskID) }.count,
            byDay: byDay,
            byHour: byHour,
            busiestDay: byDay.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key,
            previousCount: previous.map { range in done.filter { (range.start...range.end).contains(day($0)) }.count },
            streak: streak,
            longestStreak: longest,
            earliest: tasks.min { minutes($0) < minutes($1) }?.completedAt,
            latest: tasks.max { minutes($0) < minutes($1) }?.completedAt
        )
    }
}
