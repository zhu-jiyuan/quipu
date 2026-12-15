import Foundation
import TodoCore

struct Printer {
    private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    private let store: TodoStore
    private let json: Bool
    private let queries: Queries
    private let clock = DateFormatter()
    private let stamp = ISO8601DateFormatter()

    init(store: TodoStore, json: Bool) {
        self.store = store
        self.json = json
        queries = store.queries
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.calendar = store.calendar
        clock.timeZone = store.calendar.timeZone
        clock.dateFormat = "yyyy-MM-dd HH:mm"
        stamp.timeZone = store.calendar.timeZone
    }

    private var state: TodoState { store.state }

    func tasks(_ tasks: [TodoTask]) -> String {
        json ? encode(tasks.map(object)) : tasks.map { line($0) + "\n" }.joined()
    }

    func details(_ tasks: [TodoTask]) -> String {
        json ? encode(tasks.map(object)) : tasks.map(block).joined(separator: "\n")
    }

    func lists(_ lists: [TaskList]) -> String {
        let group = { (list: TaskList) in list.groupID.flatMap { state.groups[$0]?.name } }
        if json {
            return encode(lists.map { list in
                [
                    "id": list.id, "title": list.title, "inbox": list.isInbox, "group": group(list) ?? NSNull(),
                    "open": queries.count(.list(list.id)), "color": list.displaySticker.color.rawValue, "shape": list.displaySticker.shape.rawValue,
                ] as [String: Any]
            })
        }
        return lists.map { list in
            "\(list.id.prefix(8))  \(list.title)  \(queries.count(.list(list.id))) open" + (group(list).map { "  in \($0)" } ?? "") + "\n"
        }.joined()
    }

    func groups(_ groups: [ListGroup]) -> String {
        if json {
            return encode(groups.map { group in
                [
                    "id": group.id, "name": group.name, "color": group.color.rawValue, "icon": group.icon.rawValue,
                    "lists": state.lists(inGroup: group.id).map { ["id": $0.id, "title": $0.title] },
                ] as [String: Any]
            })
        }
        return groups.map { group in
            let lists = state.lists(inGroup: group.id).map(\.title)
            return "\(group.id.prefix(8))  \(group.name)  " + (lists.isEmpty ? "no lists" : lists.joined(separator: ", ")) + "\n"
        }.joined()
    }

    private func line(_ task: TodoTask) -> String {
        var details = [state.lists[task.listID]?.title ?? "?"]
        if let due = task.dueDay { details.append("due \(due)") }
        if let reminder = task.reminderAt { details.append("reminder \(clock.string(from: reminder))") }
        if let recurrence = task.recurrence { details.append(describe(recurrence)) }
        if queries.isInMyDay(task) { details.append("my day") }
        if task.isImportant { details.append("important") }
        let steps = state.steps(of: task.id)
        if !steps.isEmpty { details.append("\(steps.filter(\.isCompleted).count)/\(steps.count) steps") }
        details += task.categories.map { "#" + $0 }
        return "\(task.id.prefix(8))  [\(task.isCompleted ? "x" : " ")] \(task.title)  (\(details.joined(separator: ", ")))"
    }

    private func block(_ task: TodoTask) -> String {
        var lines = [task.id, task.title]
        func add(_ label: String, _ value: String?) {
            if let value { lines.append("  \(label): \(value)") }
        }
        add("list", state.lists[task.listID]?.title)
        add("done", task.completedAt.map(clock.string) ?? "no")
        add("due", task.dueDay.map { "\($0)" })
        add("reminder", task.reminderAt.map(clock.string))
        add("repeats", task.recurrence.map(describe))
        add("my day", queries.isInMyDay(task) ? "yes" : nil)
        add("important", task.isImportant ? "yes" : nil)
        add("tags", task.categories.isEmpty ? nil : task.categories.map { "#" + $0 }.joined(separator: " "))
        add("added", clock.string(from: task.createdAt))
        let steps = state.steps(of: task.id)
        if !steps.isEmpty {
            lines.append("  steps:")
            lines += steps.map { "    [\($0.isCompleted ? "x" : " ")] \($0.title)" }
        }
        if !task.note.isBlank {
            lines.append("  note:")
            lines += task.note.split(separator: "\n", omittingEmptySubsequences: false).map { "    \($0)" }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func object(_ task: TodoTask) -> [String: Any] {
        [
            "id": task.id,
            "title": task.title,
            "list": ["id": task.listID, "title": state.lists[task.listID]?.title ?? ""],
            "completed": task.isCompleted,
            "completedAt": task.completedAt.map(stamp.string) ?? NSNull(),
            "important": task.isImportant,
            "myDay": queries.isInMyDay(task),
            "due": task.dueDay.map { "\($0)" } ?? NSNull(),
            "reminder": task.reminderAt.map(stamp.string) ?? NSNull(),
            "repeats": task.recurrence.map { recurrence in
                [
                    "every": recurrence.interval, "unit": recurrence.unit.rawValue,
                    "weekdays": recurrence.weekdays.sorted().map { Self.weekdays[$0 - 1] },
                ] as [String: Any]
            } ?? NSNull(),
            "tags": task.categories,
            "note": task.note,
            "steps": state.steps(of: task.id).map { ["id": $0.id, "title": $0.title, "completed": $0.isCompleted] as [String: Any] },
            "addedAt": stamp.string(from: task.createdAt),
        ]
    }

    private func describe(_ recurrence: Recurrence) -> String {
        let unit = recurrence.unit.rawValue
        var text = recurrence.interval == 1 ? "every \(unit)" : "every \(recurrence.interval) \(unit)s"
        if !recurrence.weekdays.isEmpty {
            text += " on " + recurrence.weekdays.sorted().map { Self.weekdays[$0 - 1] }.joined(separator: " ")
        }
        return text
    }

    private func encode(_ value: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}
