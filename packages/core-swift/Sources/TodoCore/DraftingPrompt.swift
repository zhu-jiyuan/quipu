import Foundation

extension DateFormatter {
    convenience init(pattern: String, calendar: Calendar) {
        self.init()
        locale = Locale(identifier: "en_US_POSIX")
        self.calendar = calendar
        timeZone = calendar.timeZone
        dateFormat = pattern
        isLenient = false
    }
}

public struct DraftingPrompt {
    public var now: Date
    public var calendar: Calendar
    public var lists: [(name: String, id: ID)]

    public init(now: Date, calendar: Calendar, lists: [(name: String, id: ID)]) {
        self.now = now
        self.calendar = calendar
        self.lists = lists
    }

    private var listNames: [String] {
        var seen = Set<String>()
        return lists.map(\.name).filter { seen.insert($0).inserted }
    }

    private var moment: DateFormatter { DateFormatter(pattern: "yyyy-MM-dd'T'HH:mm", calendar: calendar) }

    public var instructions: String {
        let now = { DateFormatter(pattern: $0, calendar: calendar).string(from: self.now) }
        let today = Day(self.now, calendar: calendar)
        let weekStart = today.startOfWeek(calendar: calendar)
        let weekdayName = DateFormatter(pattern: "EEE", calendar: calendar)
        let weeks = ["This week", "Next week", "The week after"].enumerated().map { index, name in
            let days = (0..<7).map { offset -> String in
                let day = weekStart.adding(days: index * 7 + offset, calendar: calendar)
                let weekday = weekdayName.string(from: day.date(calendar: calendar, hour: 12))
                return "\(weekday) \(day)" + (day == today ? " (today)" : "")
            }
            return "\(name): \(days.joined(separator: ", "))."
        }
        return """
            You turn what someone typed, pasted or dictated into items for their to-do app.
            It is \(now("HH:mm")) on \(now("EEEE yyyy-MM-dd")).
            \(weeks.joined(separator: "\n"))
            Their lists: \(listNames.joined(separator: ", ")).

            - One item per goal. What one goal takes (things to prepare, buy, book or check) are steps of that item, not items of their own. Leave out text that is not something to do.
            - A title is a short action in the language the person used, without the date, time, repeat, list or tag words.
            - steps: the actions it takes, short and in order, only when it has parts, else empty.
            - due: the day it should be done, looked up in the weeks above ("next Friday"/"下周五" is Friday of next week). A deadline ("by Friday", "before Sunday", "周日之前", "月底前") is due on that day itself. Null when no day is said.
            - remind: only when a time of day is said, as that day and time. If a time has no day, use today if the time is still ahead, otherwise tomorrow, and set due to that day too.
            - repeat: only when the text says it repeats. When it repeats with no day said, due is the first time it happens.
            - list: one of their lists only when the text names it or the item obviously belongs there, else null.
            - important: only when the text says it is urgent or important.
            - tags: words written as #tag, without the #.
            - note: details worth keeping that are not actions (who asked, what to focus on, where), else empty.
            - Never add things the text does not ask for.
            - summary: empty.

            They may answer your items with a change they want. Then apply that change to the items as they are now, which may include their own edits, and keep everything else as it is. Do what the change asks even where the text said nothing about it; a reminder asked for without a time is at 09:00 on the due day. summary: one short sentence in their language saying what you changed, or why nothing changed.
            """
    }

    public var schema: [String: Any] {
        let repeatRule: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["unit", "interval", "weekdays"],
            "properties": [
                "unit": ["type": "string", "enum": ["day", "week", "month", "year"]],
                "interval": ["type": "integer"],
                "weekdays": ["type": "array", "description": "Only for weekly",
                             "items": ["type": "string", "enum": Self.weekdayNames]],
            ],
        ]
        let item: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["title", "due", "remind", "repeat", "list", "steps", "important", "tags", "note"],
            "properties": [
                "title": ["type": "string"],
                "due": ["type": ["string", "null"], "description": "yyyy-MM-dd"],
                "remind": ["type": ["string", "null"], "description": "yyyy-MM-ddTHH:mm, local time"],
                "repeat": ["anyOf": [["type": "null"], repeatRule]],
                "list": ["type": ["string", "null"], "enum": listNames as [Any] + [NSNull()]],
                "steps": ["type": "array", "items": ["type": "string"]],
                "important": ["type": "boolean"],
                "tags": ["type": "array", "items": ["type": "string"]],
                "note": ["type": "string"],
            ],
        ]
        return [
            "type": "object", "additionalProperties": false, "required": ["tasks", "summary"],
            "properties": ["tasks": ["type": "array", "items": item], "summary": ["type": "string"]],
        ]
    }

    public func answer(_ drafts: [TaskDraft]) -> String {
        let moment = moment
        let tasks = drafts.map { draft -> [String: Any] in
            [
                "title": draft.title,
                "due": draft.dueDay.map { $0.description as Any } ?? NSNull(),
                "remind": draft.reminderAt.map { moment.string(from: $0) as Any } ?? NSNull(),
                "repeat": draft.recurrence.map { rule -> Any in
                    ["unit": rule.unit.rawValue, "interval": rule.interval,
                     "weekdays": rule.unit == .week ? rule.weekdays.sorted().map { Self.weekdayNames[$0 - 1] } : []]
                } ?? NSNull(),
                "list": lists.first { $0.id == draft.listID }.map { $0.name as Any } ?? NSNull(),
                "steps": draft.steps,
                "important": draft.isImportant,
                "tags": draft.categories,
                "note": draft.note,
            ]
        }
        let data = try! JSONSerialization.data(withJSONObject: ["tasks": tasks, "summary": ""], options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private static let weekdayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    public struct Reply: Equatable, Sendable {
        public var drafts: [TaskDraft]
        public var summary: String
    }

    private struct Answer: Decodable {
        let tasks: [Item]
        let summary: String
    }

    private struct Item: Decodable {
        let title: String
        let due: String?
        let remind: String?
        let repeats: Rule?
        let list: String?
        let steps: [String]
        let important: Bool
        let tags: [String]
        let note: String

        enum CodingKeys: String, CodingKey {
            case title, due, remind, repeats = "repeat", list, steps, important, tags, note
        }
    }

    private struct Rule: Decodable {
        let unit: String
        let interval: Int
        let weekdays: [String]
    }

    public func reply(fromJSON data: Data) throws -> Reply {
        let today = Day(now, calendar: calendar)
        let (moment, day) = (moment, DateFormatter(pattern: "yyyy-MM-dd", calendar: calendar))
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let drafts = answer.tasks.compactMap { item -> TaskDraft? in
            guard !item.title.isBlank else { return nil }
            let reminder = item.remind.flatMap(moment.date)
            var draft = TaskDraft(
                title: item.title.trimmed,
                dueDay: item.due.flatMap(day.date).map { Day($0, calendar: calendar) },
                reminderAt: reminder,
                recurrence: item.repeats.flatMap(recurrence),
                categories: item.tags.map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }.filter { !$0.isEmpty },
                steps: item.steps.map(\.trimmed).filter { !$0.isEmpty },
                listID: lists.first { $0.name == item.list }?.id,
                isImportant: item.important,
                note: item.note.trimmed
            )
            if draft.dueDay == nil, let reminder { draft.dueDay = Day(reminder, calendar: calendar) }
            if draft.dueDay == nil, draft.recurrence != nil { draft.dueDay = today }
            return draft
        }
        return Reply(drafts: drafts, summary: answer.summary.trimmed)
    }

    private func recurrence(_ rule: Rule) -> Recurrence? {
        guard let unit = RecurrenceUnit(rawValue: rule.unit) else { return nil }
        let weekdays = rule.weekdays.compactMap { Self.weekdayNames.firstIndex(of: $0).map { $0 + 1 } }
        return Recurrence(unit: unit, interval: rule.interval, weekdays: unit == .week ? Set(weekdays) : [])
    }
}
