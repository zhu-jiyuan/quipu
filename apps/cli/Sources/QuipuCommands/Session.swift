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
        case "groups": return try groups(words)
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
        let rest = Array(words.dropFirst())
        switch words.first {
        case nil:
            try arguments.allow([], in: "lists")
            return printer.lists(queries.sidebarOrderedLists())
        case "add": return try addLists(rest)
        case "edit": return try editLists(rest)
        case "move": return try moveLists(rest)
        case "group": return try groupLists(rest)
        case "put-away": return try putAwayLists(rest)
        case "delete": return try deleteLists(rest)
        default: throw Usage(message: "quipu lists takes nothing, or add, edit, move, group, put-away or delete")
        }
    }

    private func addLists(_ words: [String]) throws -> String {
        try arguments.allow(["group"], in: "lists add")
        let names = words == ["-"] ? lines(input()) : [words.joined(separator: " ")]
        guard let first = names.first, !first.isBlank else {
            throw Usage(message: "quipu lists add needs the new list's name, or - to read a name from each line")
        }
        let group = try arguments.value("group").map(group)
        let ids = names.map { store.createList(title: $0, group: group?.id) }
        try saved()
        return printer.lists(ids.compactMap { store.state.lists[$0] })
    }

    private func editLists(_ words: [String]) throws -> String {
        try arguments.allow(["name", "color", "shape"], in: "lists edit")
        let name = arguments.value("name")
        let color = try arguments.value("color").map { try choice($0, Sticker.Color.self, "colour") }
        let shape = try arguments.value("shape").map { try choice($0, Sticker.Shape.self, "shape") }
        guard name != nil || color != nil || shape != nil else { throw Usage(message: "say what to change: --name, --color or --shape") }
        let found = try lists(named: words)
        if let name { try renaming(found.count, to: name, "list") }
        if color != nil || shape != nil {
            store.setStickers(Dictionary(uniqueKeysWithValues: found.map { ($0.id, Sticker(shape ?? $0.sticker.shape, color ?? $0.sticker.color)) }))
        }
        if let name { store.renameList(found[0].id, to: name) }
        try saved()
        return printer.lists(found.compactMap { store.state.lists[$0.id] })
    }

    private func moveLists(_ words: [String]) throws -> String {
        try arguments.allow(["to"], in: "lists move")
        guard let to = arguments.value("to") else {
            throw Usage(message: "quipu lists move needs --to GROUP, or --to none to take the lists out of their groups")
        }
        let target = to.lowercased() == "none" ? nil : try group(to)
        let found = try lists(named: words)
        store.moveLists(found.map(\.id), toGroup: target?.id)
        try saved()
        return printer.lists(found.compactMap { store.state.lists[$0.id] })
    }

    private func groupLists(_ words: [String]) throws -> String {
        try arguments.allow(["name"], in: "lists group")
        guard let name = arguments.value("name"), !name.isBlank else { throw Usage(message: "quipu lists group needs --name NAME for the new group") }
        let found = try lists(named: words)
        let id = store.groupLists(found.map(\.id), name: name.trimmed)
        try saved()
        return printer.groups(id.flatMap { store.state.groups[$0] }.map { [$0] } ?? [])
    }

    private func putAwayLists(_ words: [String]) throws -> String {
        try arguments.allow([], in: "lists put-away")
        let found = try lists(named: words)
        let shown = printer.lists(found)
        store.archiveLists(found.map(\.id))
        try saved()
        return shown
    }

    private func deleteLists(_ words: [String]) throws -> String {
        try arguments.allow([], in: "lists delete")
        let found = try lists(named: words)
        let shown = printer.lists(found)
        store.deleteLists(found.map(\.id))
        try saved()
        return shown
    }

    private func groups(_ words: [String]) throws -> String {
        let rest = Array(words.dropFirst())
        switch words.first {
        case nil:
            try arguments.allow([], in: "groups")
            return printer.groups(store.state.sortedGroups)
        case "edit": return try editGroups(rest)
        case "ungroup": return try ungroup(rest)
        default: throw Usage(message: "quipu groups takes nothing, or edit or ungroup")
        }
    }

    private func editGroups(_ words: [String]) throws -> String {
        try arguments.allow(["name", "color", "icon"], in: "groups edit")
        let name = arguments.value("name")
        let color = try arguments.value("color").map { try choice($0, Sticker.Color.self, "colour") }
        let icon = try arguments.value("icon").map { try choice($0, ListGroup.Icon.self, "icon") }
        guard name != nil || color != nil || icon != nil else { throw Usage(message: "say what to change: --name, --color or --icon") }
        let found = try groups(named: words)
        if let name { try renaming(found.count, to: name, "group") }
        if color != nil || icon != nil {
            for group in found { store.setGroupLook(group.id, color: color ?? group.color, icon: icon ?? group.icon) }
        }
        if let name { store.renameGroup(found[0].id, to: name) }
        try saved()
        return printer.groups(found.compactMap { store.state.groups[$0.id] })
    }

    private func ungroup(_ words: [String]) throws -> String {
        try arguments.allow([], in: "groups ungroup")
        let found = try groups(named: words)
        let freed = found.flatMap { store.state.lists(inGroup: $0.id) }
        store.ungroup(found.map(\.id))
        try saved()
        return printer.lists(freed.compactMap { store.state.lists[$0.id] })
    }

    private func renaming(_ count: Int, to name: String, _ kind: String) throws {
        guard count == 1 else { throw Usage(message: "--name renames one \(kind) at a time") }
        guard !name.isBlank else { throw Usage(message: "a name cannot be empty") }
    }

    private func choice<Value: RawRepresentable & CaseIterable>(_ word: String, _: Value.Type, _ kind: String) throws -> Value where Value.RawValue == String {
        if let value = Value.allCases.first(where: { $0.rawValue.lowercased() == word.lowercased() }) { return value }
        throw Usage(message: "there is no \(kind) \(word): it is \(Value.allCases.map(\.rawValue).joined(separator: ", "))")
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

    private func named(_ words: [String], _ kinds: String, by: String) throws -> [String] {
        guard words != ["-"] else { return lines(input()).compactMap { $0.split(whereSeparator: \.isWhitespace).first.map(String.init) } }
        guard !words.isEmpty else { throw Usage(message: "name the \(kinds) by \(by), or give - to read their ids from standard input") }
        return words
    }

    private func tasks(named words: [String]) throws -> [TodoTask] {
        try unique(named(words, "tasks", by: "their ids").map(task), by: \.id)
    }

    private func lists(named words: [String]) throws -> [TaskList] {
        let found = try unique(named(words, "lists", by: "their names or ids").map(list), by: \.id)
        if let inbox = found.first(where: \.isInbox) {
            throw Failure(message: "\(inbox.title) is the inbox, which is built in: it cannot be changed, moved, grouped, put away or deleted")
        }
        return found
    }

    private func groups(named words: [String]) throws -> [ListGroup] {
        try unique(named(words, "groups", by: "their names or ids").map(group), by: \.id)
    }

    private func unique<Item>(_ items: [Item], by id: (Item) -> ID) -> [Item] {
        var seen: Set<ID> = []
        return items.filter { seen.insert(id($0)).inserted }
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
        return try find(name, among: store.state.lists.values.filter { !$0.isArchived }, id: \.id, name: \.title, kind: "list")
    }

    private func group(_ name: String) throws -> ListGroup {
        try find(name, among: Array(store.state.groups.values), id: \.id, name: \.name, kind: "group")
    }

    private func find<Item>(_ name: String, among items: [Item], id: (Item) -> ID, name title: (Item) -> String, kind: String) throws -> Item {
        let items = items.sorted { id($0) < id($1) }
        let key = name.lowercased()
        if let item = items.first(where: { id($0) == key }) { return item }
        let named = items.filter { title($0).compare(name.trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        if named.count > 1 {
            throw Failure(message: "\(named.count) \(kind)s are called \(name): name one by its id, \(named.map { String(id($0).prefix(8)) }.joined(separator: " or "))")
        }
        if let item = named.first { return item }
        let started = key.count >= 4 ? items.filter { id($0).hasPrefix(key) } : []
        if started.count == 1 { return started[0] }
        throw Failure(message: "no \(kind) is called \(name); quipu \(kind)s shows them")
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
