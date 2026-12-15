import CryptoKit
import Foundation

public typealias ID = String

public func newID() -> ID { UUID().uuidString.lowercased() }

public func derivedID(_ parts: ID...) -> ID {
    let bytes = Array(SHA256.hash(data: Data(parts.joined(separator: "/").utf8)).prefix(16))
    return UUID(uuid: bytes.withUnsafeBytes { $0.load(as: uuid_t.self) }).uuidString.lowercased()
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isBlank: Bool { trimmed.isEmpty }
}

public struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    public init?(string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public func date(calendar: Calendar = .current, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    public func date(atTimeOf moment: Date, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: moment)
        return date(calendar: calendar, hour: time.hour!, minute: time.minute!)
    }

    public func adding(days: Int, calendar: Calendar = .current) -> Day {
        Day(calendar.date(byAdding: .day, value: days, to: date(calendar: calendar, hour: 12))!, calendar: calendar)
    }

    public static func < (a: Day, b: Day) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    public func weekday(calendar: Calendar = .current) -> Int {
        calendar.component(.weekday, from: date(calendar: calendar, hour: 12))
    }

    public func startOfWeek(calendar: Calendar = .current) -> Day {
        adding(days: -((weekday(calendar: calendar) - calendar.firstWeekday + 7) % 7), calendar: calendar)
    }

    public func days(to other: Day, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: date(calendar: calendar), to: other.date(calendar: calendar)).day!
    }
}

public enum RecurrenceUnit: String, Codable, CaseIterable, Sendable {
    case day, week, month, year
}

public struct Recurrence: Hashable, Codable, Sendable {
    public var unit: RecurrenceUnit
    public var interval: Int
    public var weekdays: Set<Int>

    public init(unit: RecurrenceUnit, interval: Int = 1, weekdays: Set<Int> = []) {
        self.unit = unit
        self.interval = max(1, interval)
        self.weekdays = weekdays
    }

    public static let daily = Recurrence(unit: .day)
    public static let weekly = Recurrence(unit: .week)
    public static let monthly = Recurrence(unit: .month)
    public static let yearly = Recurrence(unit: .year)
    public static let weekdaysOnly = Recurrence(unit: .week, weekdays: [2, 3, 4, 5, 6])

    public func next(after day: Day, calendar: Calendar = .current) -> Day {
        let base = day.date(calendar: calendar, hour: 12)
        switch unit {
        case .day:
            return day.adding(days: interval, calendar: calendar)
        case .week:
            guard !weekdays.isEmpty else { return day.adding(days: 7 * interval, calendar: calendar) }
            let startOfWeek = calendar.firstWeekday
            func offset(_ weekday: Int) -> Int { (weekday - startOfWeek + 7) % 7 }
            let current = offset(day.weekday(calendar: calendar))
            if let later = weekdays.map(offset).filter({ $0 > current }).min() {
                return day.adding(days: later - current, calendar: calendar)
            }
            let first = weekdays.map(offset).min()!
            return day.adding(days: 7 * interval - current + first, calendar: calendar)
        case .month:
            return Day(calendar.date(byAdding: .month, value: interval, to: base)!, calendar: calendar)
        case .year:
            return Day(calendar.date(byAdding: .year, value: interval, to: base)!, calendar: calendar)
        }
    }
}

public enum SortType: String, Codable, CaseIterable, Sendable {
    case manual, importance, dueDate, myDay, alphabetical, creationDate

    public var defaultAscending: Bool {
        switch self {
        case .importance, .creationDate: return false
        default: return true
        }
    }
}

public struct SortOrder: Hashable, Codable, Sendable {
    public var type: SortType
    public var ascending: Bool

    public init(type: SortType = .manual, ascending: Bool = true) {
        self.type = type
        self.ascending = ascending
    }
}

public struct ListGroup: Identifiable, Hashable, Codable, Sendable {
    public enum Icon: String, CaseIterable, Codable, Sendable {
        case folder, briefcase, house, book, graduationCap, heart, star, paperPlane, dumbbell
        case palette, music, cart, code, leaf, camera, gift, flag, sparkles
    }

    public var id: ID
    public var name: String
    public var position: Double
    public var isExpanded: Bool
    public var color: Sticker.Color
    public var icon: Icon

    public init(
        id: ID = newID(), name: String, position: Double, isExpanded: Bool = true,
        color: Sticker.Color = .blue, icon: Icon = .folder
    ) {
        self.id = id
        self.name = name
        self.position = position
        self.isExpanded = isExpanded
        self.color = color
        self.icon = icon
    }
}

public struct Sticker: Hashable, Codable, Sendable {
    public enum Shape: String, CaseIterable, Codable, Sendable {
        case circle, square, heart, star, cloud
    }

    public enum Color: String, CaseIterable, Codable, Sendable {
        case butter, pink, blue, sage, coral
    }

    public var shape: Shape
    public var color: Color

    public init(_ shape: Shape, _ color: Color) {
        self.shape = shape
        self.color = color
    }
}

public struct TaskList: Identifiable, Hashable, Codable, Sendable {
    public var id: ID
    public var title: String
    public var groupID: ID?
    public var position: Double
    public var isInbox: Bool
    public var sticker: Sticker
    public var sort: SortOrder
    public var showCompleted: Bool
    public var createdAt: Date
    public var archivedAt: Date?

    public var isArchived: Bool { archivedAt != nil }

    public static let inboxSticker = Sticker(.circle, .sage)

    public var displaySticker: Sticker { isInbox ? Self.inboxSticker : sticker }

    public init(
        id: ID = newID(),
        title: String,
        groupID: ID? = nil,
        position: Double = 0,
        isInbox: Bool = false,
        sticker: Sticker = Sticker(.circle, .blue),
        sort: SortOrder = SortOrder(),
        showCompleted: Bool = true,
        createdAt: Date = Date(),
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.groupID = groupID
        self.position = position
        self.isInbox = isInbox
        self.sticker = sticker
        self.sort = sort
        self.showCompleted = showCompleted
        self.createdAt = createdAt
        self.archivedAt = archivedAt
    }
}

public struct KeptRecap: Identifiable, Hashable, Codable, Sendable {
    public var id: ID
    public var keptAt: Date
    public var content: String

    public init(id: ID = newID(), keptAt: Date, content: String) {
        self.id = id
        self.keptAt = keptAt
        self.content = content
    }
}

public struct TodoTask: Identifiable, Hashable, Codable, Sendable {
    public var id: ID
    public var listID: ID
    public var title: String
    public var note: String
    public var isImportant: Bool
    public var completedAt: Date?
    public var dueDay: Day?
    public var reminderAt: Date?
    public var recurrence: Recurrence?
    public var committedDay: Day?
    public var committedOrder: Double
    public var postponedDay: Day?
    public var categories: [String]
    public var position: Double
    public var createdAt: Date

    public var isCompleted: Bool { completedAt != nil }

    public init(
        id: ID = newID(),
        listID: ID,
        title: String,
        note: String = "",
        isImportant: Bool = false,
        completedAt: Date? = nil,
        dueDay: Day? = nil,
        reminderAt: Date? = nil,
        recurrence: Recurrence? = nil,
        committedDay: Day? = nil,
        committedOrder: Double = 0,
        postponedDay: Day? = nil,
        categories: [String] = [],
        position: Double = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.listID = listID
        self.title = title
        self.note = note
        self.isImportant = isImportant
        self.completedAt = completedAt
        self.dueDay = dueDay
        self.reminderAt = reminderAt
        self.recurrence = recurrence
        self.committedDay = committedDay
        self.committedOrder = committedOrder
        self.postponedDay = postponedDay
        self.categories = categories
        self.position = position
        self.createdAt = createdAt
    }
}

public struct TaskStep: Identifiable, Hashable, Codable, Sendable {
    public var id: ID
    public var taskID: ID
    public var title: String
    public var isCompleted: Bool
    public var position: Double

    public init(id: ID = newID(), taskID: ID, title: String, isCompleted: Bool = false, position: Double = 0) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.isCompleted = isCompleted
        self.position = position
    }
}

public struct Attachment: Identifiable, Hashable, Codable, Sendable {
    public var id: ID
    public var taskID: ID
    public var name: String
    public var size: Int64
    public var addedAt: Date

    public init(id: ID = newID(), taskID: ID, name: String, size: Int64, addedAt: Date = Date()) {
        self.id = id
        self.taskID = taskID
        self.name = name
        self.size = size
        self.addedAt = addedAt
    }
}

public enum SidebarItem: Hashable, Sendable {
    case list(ID)
    case group(ID)
}

public struct TodoState: Equatable, Sendable {
    public var groups: [ID: ListGroup] = [:]
    public var lists: [ID: TaskList] = [:]
    public var tasks: [ID: TodoTask] = [:]
    public var steps: [ID: TaskStep] = [:]
    public var attachments: [ID: Attachment] = [:]
    public var keptRecaps: [ID: KeptRecap] = [:]

    public init() {}

    public var inbox: TaskList? { lists.values.first(where: \.isInbox) }

    public func steps(of taskID: ID) -> [TaskStep] {
        steps.values.filter { $0.taskID == taskID }.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }

    public func attachments(of taskID: ID) -> [Attachment] {
        attachments.values.filter { $0.taskID == taskID }.sorted { ($0.addedAt, $0.id) < ($1.addedAt, $1.id) }
    }

    public func tasks(inList listID: ID) -> [TodoTask] {
        tasks.values.filter { $0.listID == listID }
    }

    public func lists(inGroup groupID: ID?) -> [TaskList] {
        lists.values
            .filter { !$0.isInbox && !$0.isArchived && $0.groupID == groupID }
            .sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }

    public var archivedLists: [TaskList] {
        lists.values.filter(\.isArchived).sorted { ($0.archivedAt!, $0.id) > ($1.archivedAt!, $1.id) }
    }

    public var sortedGroups: [ListGroup] {
        groups.values.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }

    public var sidebarItems: [SidebarItem] {
        let lists = lists(inGroup: nil).map { ($0.position, $0.id, SidebarItem.list($0.id)) }
        let groups = groups.values.map { ($0.position, $0.id, SidebarItem.group($0.id)) }
        return (lists + groups).sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }
}
