import Foundation
import TodoCore

struct Session {
    let store: TodoStore
    let arguments: Arguments
    let input: () -> String

    private static let views: [String: Container] = [
        "my-day": .myDay, "important": .important, "planned": .planned, "all": .all, "completed": .completed,
    ]

    private var printer: Printer { Printer(store: store, json: arguments.has("json")) }

    private var queries: Queries {
        var settings = store.settings
        settings.plannedFilter = .all
        return Queries(state: store.state, settings: settings, today: store.today, calendar: store.calendar)
    }

    func run(_ command: String, _ words: [String]) throws -> String {
        switch command {
        case "lists": return try lists(words)
        case "tasks": return try tasks(words)
        case "show": return try show(words)
        case "add": return try add(words)
        case "done": return try done(words)
        case "reopen": return try reopen(words)
        case "edit": return try edit(words)
        case "move": return try move(words)
        default: return try delete(words)
        }
    }

    private func lists(_ words: [String]) throws -> String {
        try arguments.allow([], in: "lists")
        guard words.first == "add" else {
            guard words.isEmpty else { throw Usage(message: "quipu lists takes nothing, or add NAME") }
            return printer.lists(queries.sidebarOrderedLists())
        }
        let title = words.dropFirst().joined(separator: " ")
        guard !title.isBlank else { throw Usage(message: "quipu lists add needs the new list's name") }
        let id = store.createList(title: title)
        try saved()
        return printer.lists(store.state.lists[id].map { [$0] } ?? [])
    }

    private func tasks(_ words: [String]) throws -> String {
        try arguments.allow(["list", "search"], in: "tasks")
        guard words.count <= 1 else { throw Usage(message: "quipu tasks takes one view: my-day, important, planned, all or completed") }
        if let text = arguments.value("search") {
            guard words.isEmpty, arguments.value("list") == nil else { throw Usage(message: "--search looks through every list, so it takes no view or list") }
            return printer.tasks(queries.search(text).flatMap(\.tasks))
        }
        if let name = arguments.value("list") {
            guard words.isEmpty else { throw Usage(message: "--list shows one list, so it takes no view") }
            return printer.tasks(queries.sections(for: .list(try list(name).id)).flatMap(\.tasks).filter { !$0.isCompleted })
        }
        let view = words.first ?? "all"
        guard let container = Self.views[view] else {
            throw Usage(message: "there is no view \(view): it is my-day, important, planned, all or completed")
        }
        return printer.tasks(queries.sections(for: container).flatMap(\.tasks).filter { container == .completed || !$0.isCompleted })
    }

    private func show(_ words: [String]) throws -> String {
        try arguments.allow([], in: "show")
        return printer.details(try tasks(named: words))
    }

    private func add(_ words: [String]) throws -> String {
        try arguments.allow(["list", "my-day", "important", "note", "step", "due", "remind"], in: "add")
        let piped = words == ["-"]
        let texts = piped ? lines(input()) : [words.joined(separator: " ")]
        guard piped || !texts[0].isBlank else { throw Usage(message: "quipu add needs the task's text, or - to read a task from each line") }
        let list = try arguments.value("list").map(list)
        let due = try arguments.value("due").map(day)
        let reminder = try arguments.value("remind").map(moment)
        let drafts = texts.map { text -> TaskDraft in
            var draft = store.draft(from: text)
            draft.isImportant = draft.isImportant || arguments.has("important")
            if let note = arguments.value("note") { draft.note = note }
            draft.steps += arguments.all("step")
            if let due { draft.dueDay = due }
            if let reminder {
                draft.reminderAt = reminder
                draft.dueDay = draft.dueDay ?? Day(reminder, calendar: store.calendar)
            }
            return draft
        }
        guard let inbox = store.state.inbox else { throw Failure(message: "the data has no inbox") }
        let container: Container = list.map { .list($0.id) } ?? (arguments.has("my-day") ? .myDay : .list(inbox.id))
        let ids = store.addTasks(drafts, to: container)
        if list != nil, arguments.has("my-day") { store.put(ids, into: .myDay) }
        try saved()
        return printer.tasks(ids.compactMap { store.state.tasks[$0] })
    }

    private func done(_ words: [String]) throws -> String {
        try arguments.allow([], in: "done")
        let ids = try tasks(named: words).map(\.id)
        store.put(ids, into: .completed)
        try saved()
        return printer.tasks(ids.compactMap { store.state.tasks[$0] })
    }

    private func reopen(_ words: [String]) throws -> String {
        try arguments.allow([], in: "reopen")
        let found = try tasks(named: words)
        store.toggleCompleted(found.filter(\.isCompleted).map(\.id))
        try saved()
        return printer.tasks(found.compactMap { store.state.tasks[$0.id] })
    }

    private func edit(_ words: [String]) throws -> String {
        let changes: Set<String> = ["title", "note", "due", "remind", "important", "not-important", "my-day", "not-my-day"]
        try arguments.allow(changes, in: "edit")
        guard changes.contains(where: { arguments.value($0) != nil || arguments.has($0) }) else {
            throw Usage(message: "say what to change: --title, --note, --due, --remind, --important, --not-important, --my-day or --not-my-day")
        }
        guard !(arguments.has("important") && arguments.has("not-important")), !(arguments.has("my-day") && arguments.has("not-my-day")) else {
            throw Usage(message: "a task cannot be both, and neither, at once")
        }
        let found = try tasks(named: words)
        let title = arguments.value("title")
        if let title {
            guard found.count == 1 else { throw Usage(message: "--title changes one task at a time") }
            guard !title.isBlank else { throw Usage(message: "a title cannot be empty") }
        }
        let due = try arguments.value("due").map { phrase -> Day? in phrase == "none" ? nil : try day(phrase) }
        let reminder = try arguments.value("remind").map { phrase -> Date? in phrase == "none" ? nil : try moment(phrase) }
        let ids = found.map(\.id)
        if let title { store.setTitle(title, task: ids[0]) }
        if let note = arguments.value("note") { for id in ids { store.setNote(note, task: id) } }
        if let due { store.setDueDay(due, tasks: ids) }
        if let reminder { for id in ids { store.setReminder(reminder, task: id) } }
        let state = store.state
        if arguments.has("important") { store.toggleImportant(ids.filter { state.tasks[$0]?.isImportant == false }) }
        if arguments.has("not-important") { store.toggleImportant(ids.filter { state.tasks[$0]?.isImportant == true }) }
        if arguments.has("my-day") { store.put(ids, into: .myDay) }
        if arguments.has("not-my-day") {
            let inMyDay = store.queries
            store.toggleMyDay(ids.filter { state.tasks[$0].map(inMyDay.isInMyDay) ?? false })
        }
        try saved()
        return printer.tasks(ids.compactMap { store.state.tasks[$0] })
    }

    private func move(_ words: [String]) throws -> String {
        try arguments.allow(["to"], in: "move")
        guard let name = arguments.value("to") else { throw Usage(message: "quipu move needs --to LIST") }
        let target = try list(name)
        let ids = try tasks(named: words).map(\.id)
        store.moveTasks(ids, toList: target.id)
        try saved()
        return printer.tasks(ids.compactMap { store.state.tasks[$0] })
    }

    private func delete(_ words: [String]) throws -> String {
        try arguments.allow([], in: "delete")
        let found = try tasks(named: words)
        let shown = printer.tasks(found)
        store.deleteTasks(found.map(\.id))
        try saved()
        return shown
    }

    private func saved() throws {
        if let error = store.lastError { throw Failure(message: error) }
    }

    private func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
    }

    private func tasks(named words: [String]) throws -> [TodoTask] {
        let piped = words == ["-"]
        let ids = piped ? lines(input()).compactMap { $0.split(whereSeparator: \.isWhitespace).first.map(String.init) } : words
        guard piped || !ids.isEmpty else { throw Usage(message: "name the tasks by their ids, or give - to read the ids from standard input") }
        var found: [TodoTask] = []
        for id in ids {
            let task = try task(id)
            if !found.contains(where: { $0.id == task.id }) { found.append(task) }
        }
        return found
    }

    private func task(_ id: String) throws -> TodoTask {
        let key = id.lowercased()
        if let task = store.state.tasks[key] { return task }
        guard key.count >= 4 else { throw Failure(message: "\(id) is too short to name a task: give at least 4 characters of its id") }
        let matches = store.state.tasks.values.filter { $0.id.hasPrefix(key) }.sorted { $0.id < $1.id }
        if matches.count == 1 { return matches[0] }
        if matches.isEmpty { throw Failure(message: "no task has an id starting with \(id)") }
        let named = matches.prefix(5).map { "\($0.id.prefix(12)) \($0.title)" }.joined(separator: ", ")
        throw Failure(message: "\(matches.count) tasks have ids starting with \(id): \(named); give more of the id")
    }

    private func list(_ name: String) throws -> TaskList {
        if name.lowercased() == "inbox", let inbox = store.state.inbox { return inbox }
        let lists = store.state.lists.values.filter { !$0.isArchived }.sorted { $0.id < $1.id }
        let key = name.lowercased()
        if let list = lists.first(where: { $0.id == key }) { return list }
        let named = lists.filter { $0.title.compare(name.trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        if named.count > 1 {
            throw Failure(message: "\(named.count) lists are called \(name): name one by its id, \(named.map { String($0.id.prefix(8)) }.joined(separator: " or "))")
        }
        if let list = named.first { return list }
        let started = key.count >= 4 ? lists.filter { $0.id.hasPrefix(key) } : []
        if started.count == 1 { return started[0] }
        throw Failure(message: "no list is called \(name); quipu lists shows them")
    }

    private var parser: DateParser { DateParser(now: store.now(), calendar: store.calendar) }

    private func day(_ phrase: String) throws -> Day {
        guard let read = parser.when(phrase), read.recurrence == nil, let day = read.dueDay else {
            throw Usage(message: "\"\(phrase)\" is not a day: try tomorrow, next friday, 12/25 or 2026-12-25")
        }
        return day
    }

    private func moment(_ phrase: String) throws -> Date {
        guard let read = parser.when(phrase), read.recurrence == nil, let moment = read.reminderAt else {
            throw Usage(message: "\"\(phrase)\" is not a day and time: try tomorrow 9am, friday 3pm or 2026-12-25 09:30")
        }
        return moment
    }
}
