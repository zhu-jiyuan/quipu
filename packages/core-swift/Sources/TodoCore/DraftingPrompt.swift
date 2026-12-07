import Foundation

/// Turning a longer text into tasks with a language model: what to tell it, the JSON shape to answer
/// in, and how to read the answer back. Sending the request is the app's job.
public struct DraftingPrompt {
    public var now: Date
    public var calendar: Calendar
    /// Lists by the names the person sees them under.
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

    private func formatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        formatter.isLenient = false
        return formatter
    }

    public var instructions: String {
        let now = { self.formatter($0).string(from: self.now) }
        let today = Day(self.now, calendar: calendar)
        // Models miscount days, so the weeks ahead are spelled out for them to look up.
        let weekStart = today.adding(days: -((today.weekday(calendar: calendar) - calendar.firstWeekday + 7) % 7), calendar: calendar)
        let weeks = ["This week", "Next week", "The week after"].enumerated().map { index, name in
            let days = (0..<7).map { offset -> String in
                let day = weekStart.adding(days: index * 7 + offset, calendar: calendar)
                let weekday = formatter("EEE").string(from: day.date(calendar: calendar, hour: 12))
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

    /// A strict JSON Schema: every key required, nothing extra, so the answer always decodes.
    public var schema: [String: Any] {
        let repeatRule: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["unit", "interval", "weekdays"],
            "properties": [
                "unit": ["type": "string", "enum": ["day", "week", "month", "year"]],
                "interval": ["type": "integer"],
                // Names, not numbers: models miscount weekday numbers.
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

    /// Drafts written as an answer of the model's own, so it can be asked to change them.
    public func answer(_ drafts: [TaskDraft]) -> String {
        let tasks = drafts.map { draft -> [String: Any] in
            [
                "title": draft.title,
                "due": draft.dueDay.map { $0.description as Any } ?? NSNull(),
                "remind": draft.reminderAt.map { formatter("yyyy-MM-dd'T'HH:mm").string(from: $0) as Any } ?? NSNull(),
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
        /// What a change did, in the person's language. Empty for a first reading.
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

    /// Reads the model's answer. Values that do not parse are dropped rather than guessed at.
    public func reply(fromJSON data: Data) throws -> Reply {
        let today = Day(now, calendar: calendar)
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let drafts = answer.tasks.compactMap { item -> TaskDraft? in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let reminder = item.remind.flatMap { formatter("yyyy-MM-dd'T'HH:mm").date(from: $0) }
            var draft = TaskDraft(
                title: title,
                dueDay: item.due.flatMap { formatter("yyyy-MM-dd").date(from: $0) }.map { Day($0, calendar: calendar) },
                reminderAt: reminder,
                recurrence: item.repeats.flatMap(recurrence),
                categories: item.tags.map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }.filter { !$0.isEmpty },
                steps: item.steps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                listID: lists.first { $0.name == item.list }?.id,
                isImportant: item.important,
                note: item.note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            if draft.dueDay == nil, let reminder { draft.dueDay = Day(reminder, calendar: calendar) }
            if draft.dueDay == nil, draft.recurrence != nil { draft.dueDay = today }
            return draft
        }
        return Reply(drafts: drafts, summary: answer.summary.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func recurrence(_ rule: Rule) -> Recurrence? {
        guard let unit = RecurrenceUnit(rawValue: rule.unit) else { return nil }
        let weekdays = rule.weekdays.compactMap { Self.weekdayNames.firstIndex(of: $0).map { $0 + 1 } }
        return Recurrence(unit: unit, interval: rule.interval, weekdays: unit == .week ? Set(weekdays) : [])
    }
}
