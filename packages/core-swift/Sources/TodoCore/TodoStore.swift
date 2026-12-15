import Foundation
import Observation

@Observable
public final class TodoStore {
    public private(set) var state: TodoState
    public private(set) var ledger: SyncLedger?
    public var settings: AppSettings {
        didSet {
            guard settings != oldValue, let settingsFile else { return }
            do {
                try settings.json.write(to: settingsFile, options: .atomic)
            } catch {
                lastError = String(describing: error)
            }
        }
    }
    public var lastError: String?

    public var now: () -> Date
    public var calendar: Calendar

    @ObservationIgnored private let database: Database?
    @ObservationIgnored private let settingsFile: URL?
    @ObservationIgnored private var undoStack: [TodoState] = []
    @ObservationIgnored private var redoStack: [TodoState] = []
    @ObservationIgnored private var lastCoalesceKey: String?
    private static let undoLimit = 100

    public init(
        database: Database? = nil,
        settingsFile: URL? = nil,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) throws {
        self.database = database
        self.settingsFile = settingsFile
        self.settings = settingsFile.flatMap { try? AppSettings(json: Data(contentsOf: $0)) } ?? AppSettings()
        self.now = now
        self.calendar = calendar
        self.state = try database?.load().state ?? TodoState()
        if state.inbox == nil {
            let inbox = TaskList(title: "Tasks", position: 0, isInbox: true, sticker: Sticker(.square, .blue), createdAt: now())
            mutate(recordUndo: false) { if $0.inbox == nil { $0.lists[inbox.id] = inbox } }
        }
        if settings.memoriesSeenAt == nil { markMemoriesSeen() }
    }

    public func markMemoriesSeen() {
        settings.memoriesSeenAt = now()
    }

    public static func standardDirectory(for app: Bundle?) -> URL {
        let name = app?.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Quipu Dev"
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }

    public convenience init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try self.init(
            database: Database(path: directory.appendingPathComponent("todo.sqlite").path),
            settingsFile: directory.appendingPathComponent("settings.json")
        )
    }

    public var today: Day { Day(now(), calendar: calendar) }

    public var queries: Queries {
        Queries(state: state, settings: settings, today: today, calendar: calendar)
    }

    public func mutate(recordUndo: Bool = true, coalesce: String? = nil, _ body: (inout TodoState) -> Void) {
        let previous = write {
            var next = state
            body(&next)
            return next == state ? nil : (next, recorded(to: next))
        }
        guard let previous, recordUndo else { return }
        if coalesce == nil || coalesce != lastCoalesceKey {
            undoStack.append(previous)
            if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        lastCoalesceKey = coalesce
    }

    public func undo() {
        guard let previous = write({ undoStack.last.map { ($0, recorded(to: $0)) } }) else { return }
        undoStack.removeLast()
        redoStack.append(previous)
        lastCoalesceKey = nil
    }

    public func redo() {
        guard let previous = write({ redoStack.last.map { ($0, recorded(to: $0)) } }) else { return }
        redoStack.removeLast()
        undoStack.append(previous)
        lastCoalesceKey = nil
    }

    private func recorded(to next: TodoState) -> SyncLedger? {
        var book = ledger
        book?.record(from: state, to: next)
        return book
    }

    // Another program on this Mac (the quipu command) may have written since this store last read: the
    // change is then made on what is there now, so neither program's change is lost.
    private func write(_ make: () -> (state: TodoState, ledger: SyncLedger?)?) -> TodoState? {
        var planned: (state: TodoState, ledger: SyncLedger?)?
        var base = state
        do {
            if let database {
                try database.write { latest in
                    if let latest { adopt(latest) }
                    base = state
                    planned = make()
                    return planned.map { (base, $0.state, (ledger, $0.ledger)) }
                }
            } else {
                planned = make()
            }
        } catch {
            lastError = String(describing: error)
            return nil
        }
        guard let planned else { return nil }
        if planned.state != state { state = planned.state }
        ledger = planned.ledger
        return base
    }

    public func refreshIfChangedElsewhere() {
        guard let database, database.isChangedElsewhere else { return }
        do {
            adopt(try database.load())
        } catch {
            lastError = String(describing: error)
        }
    }

    private func adopt(_ saved: Database.Snapshot, linking: Bool = false) {
        if saved.state != state { state = saved.state }
        if ledger != nil || linking { ledger = saved.ledger }
        forgetUndo()
    }

    public func link(inbox id: ID) {
        if ledger == nil {
            do {
                if let database { adopt(try database.load(), linking: true) } else { ledger = SyncLedger() }
            } catch {
                lastError = String(describing: error)
                return
            }
        }
        let moved = write {
            guard let inbox = state.inbox, inbox.id != id else { return nil }
            var next = state
            var relabelled = inbox
            relabelled.id = id
            next.lists[inbox.id] = nil
            next.lists[id] = relabelled
            for task in state.tasks(inList: inbox.id) { next.tasks[task.id]?.listID = id }
            return (next, SyncLedger())
        }
        if state.inbox?.id != id {
            ledger = nil
        } else if moved != nil {
            forgetUndo()
        }
    }

    public func unlink() {
        _ = write { (state, nil) }
    }

    public func syncRequest() -> SyncRequest? {
        ledger?.request(for: state)
    }

    public func merge(_ answer: SyncAnswer, to request: SyncRequest) {
        var changed = false
        let merged = write {
            guard var book = ledger else { return nil }
            var next = state
            book.merge(answer, to: request, into: &next)
            changed = next != state
            return (next, book)
        }
        if merged != nil, changed { forgetUndo() }
    }

    private func forgetUndo() {
        undoStack.removeAll()
        redoStack.removeAll()
        lastCoalesceKey = nil
    }

    @discardableResult
    public func addTask(title rawTitle: String, to container: Container, dueDay: Day? = nil, ignoring: [String] = []) -> ID? {
        guard !rawTitle.isBlank else { return nil }
        var draft = draft(from: rawTitle.trimmed, ignoring: ignoring)
        if let dueDay { draft.dueDay = dueDay }
        return addTasks([draft], to: container).first
    }

    public func draft(from text: String, ignoring: [String] = []) -> TaskDraft {
        guard settings.recognizeDates else { return TaskDraft(title: text) }
        return DateParser(now: now(), calendar: calendar)
            .parse(text, removeRecognizedText: settings.removeDateText, ignoring: ignoring)
    }

    @discardableResult
    public func addTasks(_ drafts: [TaskDraft], to container: Container) -> [ID] {
        guard container != .completed else { return [] }
        let fallback: ID
        if case .list(let id) = container, state.lists[id] != nil {
            fallback = id
        } else if let inbox = state.inbox {
            fallback = inbox.id
        } else {
            return []
        }
        var ids: [ID] = []
        mutate { state in
            for draft in arriving(drafts) {
                let title = draft.title.trimmed
                guard !title.isEmpty else { continue }
                let listID = draft.listID.flatMap { state.lists[$0] == nil ? nil : $0 } ?? fallback
                var task = TodoTask(
                    listID: listID,
                    title: title,
                    note: draft.note,
                    isImportant: draft.isImportant,
                    dueDay: draft.dueDay,
                    reminderAt: draft.reminderAt,
                    recurrence: draft.recurrence,
                    categories: draft.categories,
                    position: edgePosition(inList: listID, in: state),
                    createdAt: now()
                )
                switch container {
                case .myDay:
                    task.committedDay = today
                    task.committedOrder = nextCommittedOrder(in: state)
                case .important:
                    task.isImportant = true
                case .planned:
                    if task.dueDay == nil { task.dueDay = today }
                case .all, .completed, .list:
                    break
                }
                state.tasks[task.id] = task
                for (index, title) in draft.steps.enumerated() {
                    let step = TaskStep(taskID: task.id, title: title, position: Double(index))
                    state.steps[step.id] = step
                }
                ids.append(task.id)
            }
        }
        return arriving(ids)
    }

    private func arriving<Item>(_ items: [Item]) -> [Item] {
        settings.addNewTasksOnTop ? items.reversed() : items
    }

    private func edgePosition(inList listID: ID, in state: TodoState? = nil) -> Double {
        let positions = (state ?? self.state).tasks(inList: listID).map(\.position)
        if settings.addNewTasksOnTop { return (positions.min() ?? 1) - 1 }
        return (positions.max() ?? -1) + 1
    }

    private func nextCommittedOrder(in state: TodoState? = nil) -> Double {
        let orders = (state ?? self.state).tasks.values.filter { $0.committedDay == today }.map(\.committedOrder)
        if settings.addNewTasksOnTop { return (orders.min() ?? 1) - 1 }
        return (orders.max() ?? -1) + 1
    }

    public func setTitle(_ title: String, task id: ID) {
        guard !title.isBlank else { return }
        mutate { $0.tasks[id]?.title = title.trimmed }
    }

    public func setNote(_ note: String, task id: ID) {
        mutate(coalesce: "note:\(id)") { $0.tasks[id]?.note = note }
    }

    @discardableResult
    public func toggleCompleted(_ ids: [ID]) -> Bool {
        let tasks = ids.compactMap { state.tasks[$0] }
        let complete = tasks.contains { !$0.isCompleted }
        let timestamp = now()
        mutate { state in
            for task in tasks where task.isCompleted != complete {
                state.tasks[task.id]?.completedAt = complete ? timestamp : nil
                if complete, task.recurrence != nil {
                    self.spawnNextOccurrence(of: task, in: &state)
                }
            }
        }
        return complete
    }

    private func spawnNextOccurrence(of task: TodoTask, in state: inout TodoState) {
        guard let recurrence = task.recurrence else { return }
        let from = task.dueDay ?? today
        let nextDay = recurrence.next(after: from, calendar: calendar)

        var next = task
        next.id = derivedID(task.id, "next")
        guard state.tasks[next.id] == nil else { return }
        next.completedAt = nil
        next.dueDay = nextDay
        next.committedDay = nil
        next.postponedDay = nil
        next.createdAt = now()
        next.reminderAt = task.reminderAt.map { nextDay.date(atTimeOf: $0, calendar: calendar) }
        state.tasks[next.id] = next
        for step in state.steps(of: task.id) {
            var copy = step
            copy.id = derivedID(step.id, next.id)
            copy.taskID = next.id
            copy.isCompleted = false
            state.steps[copy.id] = copy
        }
    }

    public func toggleImportant(_ ids: [ID]) {
        let tasks = ids.compactMap { state.tasks[$0] }
        guard !tasks.isEmpty else { return }
        let important = tasks.contains { !$0.isImportant }
        mutate { state in
            for task in tasks { state.tasks[task.id]?.isImportant = important }
        }
    }

    public func toggleMyDay(_ ids: [ID]) {
        let tasks = ids.compactMap { state.tasks[$0] }
        guard !tasks.isEmpty else { return }
        let q = queries
        let add = tasks.contains { !q.isInMyDay($0) }
        let day = today
        var order = nextCommittedOrder()
        let step: Double = settings.addNewTasksOnTop ? -1 : 1
        mutate { state in
            for task in arriving(tasks) {
                if add {
                    guard !q.isInMyDay(task) else { continue }
                    state.tasks[task.id]?.committedDay = day
                    state.tasks[task.id]?.committedOrder = order
                    state.tasks[task.id]?.postponedDay = nil
                    order += step
                } else {
                    state.tasks[task.id]?.committedDay = nil
                    state.tasks[task.id]?.postponedDay = day
                }
            }
        }
    }

    public func setDueDay(_ day: Day?, tasks ids: [ID]) {
        mutate { state in
            for id in ids {
                state.tasks[id]?.dueDay = day
                if day == nil { state.tasks[id]?.recurrence = nil }
            }
        }
    }

    public func setReminder(_ date: Date?, task id: ID) {
        mutate { $0.tasks[id]?.reminderAt = date }
    }

    public func setRecurrence(_ recurrence: Recurrence?, task id: ID) {
        let day = today
        let calendar = self.calendar
        mutate { state in
            guard var task = state.tasks[id] else { return }
            task.recurrence = recurrence
            if let recurrence, task.dueDay == nil {
                let fitsToday = recurrence.weekdays.isEmpty || recurrence.weekdays.contains(day.weekday(calendar: calendar))
                task.dueDay = fitsToday ? day : recurrence.next(after: day, calendar: calendar)
            }
            state.tasks[id] = task
        }
    }

    public func setCategories(_ categories: [String], task id: ID) {
        mutate { $0.tasks[id]?.categories = categories }
    }

    public func moveTasks(_ ids: [ID], toList listID: ID) {
        guard state.lists[listID] != nil else { return }
        var position = edgePosition(inList: listID)
        let step: Double = settings.addNewTasksOnTop ? -1 : 1
        mutate { state in
            for id in arriving(ids) where state.tasks[id] != nil && state.tasks[id]?.listID != listID {
                state.tasks[id]?.listID = listID
                state.tasks[id]?.position = position
                position += step
            }
        }
    }

    public func put(_ ids: [ID], into container: Container) {
        let q = queries
        func those(_ isOutside: (TodoTask) -> Bool) -> [ID] { ids.filter { state.tasks[$0].map(isOutside) ?? false } }
        switch container {
        case .myDay: toggleMyDay(those { !q.isInMyDay($0) })
        case .important: toggleImportant(those { !$0.isImportant })
        case .planned: setDueDay(today, tasks: those { $0.dueDay == nil })
        case .completed: toggleCompleted(those { !$0.isCompleted })
        case .all: break
        case .list(let id): moveTasks(ids, toList: id)
        }
    }

    public func deleteTasks(_ ids: [ID]) {
        mutate { state in
            for id in ids { Self.removeTask(id, from: &state) }
        }
    }

    private static func removeTask(_ id: ID, from state: inout TodoState) {
        state.tasks[id] = nil
        for step in state.steps.values where step.taskID == id { state.steps[step.id] = nil }
        for file in state.attachments.values where file.taskID == id { state.attachments[file.id] = nil }
    }

    public func reorderTasks(visible: [ID], moving: IndexSet, to destination: Int, in container: Container) {
        var ids = visible
        let moved = moving.sorted().map { ids[$0] }
        let insertAt = destination - moving.filter { $0 < destination }.count
        for index in moving.sorted(by: >) { ids.remove(at: index) }
        ids.insert(contentsOf: moved, at: insertAt)

        let placed = container.placement
        func key(_ id: ID) -> Double? { state.tasks[id]?[keyPath: placed] }
        let before = insertAt > 0 ? key(ids[insertAt - 1]) : nil
        let afterIndex = insertAt + moved.count
        let after = afterIndex < ids.count ? key(ids[afterIndex]) : nil

        let lower: Double
        let gap: Double
        switch (before, after) {
        case let (b?, a?) where a > b:
            lower = b
            gap = (a - b) / Double(moved.count + 1)
        case let (b?, _):
            lower = b
            gap = 1
        case let (nil, a?):
            lower = a - Double(moved.count + 1)
            gap = 1
        case (nil, nil):
            lower = 0
            gap = 1
        }
        mutate { state in
            for (offset, id) in moved.enumerated() {
                state.tasks[id]?[keyPath: placed] = lower + gap * Double(offset + 1)
            }
        }
    }

    @discardableResult
    public func addStep(title: String, task id: ID) -> ID? {
        guard !title.isBlank, state.tasks[id] != nil else { return nil }
        let position = (state.steps(of: id).map(\.position).max() ?? -1) + 1
        let step = TaskStep(taskID: id, title: title.trimmed, position: position)
        mutate { $0.steps[step.id] = step }
        return step.id
    }

    public func toggleStep(_ id: ID) {
        mutate { state in
            if let done = state.steps[id]?.isCompleted { state.steps[id]?.isCompleted = !done }
        }
    }

    public func setStepTitle(_ title: String, step id: ID) {
        guard !title.isBlank else { return }
        mutate { $0.steps[id]?.title = title.trimmed }
    }

    public func deleteStep(_ id: ID) {
        mutate { $0.steps[id] = nil }
    }

    @discardableResult
    public func promoteStep(_ id: ID) -> ID? {
        guard let step = state.steps[id], let parent = state.tasks[step.taskID] else { return nil }
        let task = TodoTask(
            listID: parent.listID,
            title: step.title,
            completedAt: step.isCompleted ? now() : nil,
            position: edgePosition(inList: parent.listID),
            createdAt: now()
        )
        mutate { state in
            state.steps[id] = nil
            state.tasks[task.id] = task
        }
        return task.id
    }

    public func addAttachment(_ attachment: Attachment) {
        mutate { $0.attachments[attachment.id] = attachment }
    }

    public func removeAttachment(_ id: ID) {
        mutate { $0.attachments[id] = nil }
    }

    public func uniqueListTitle(_ base: String) -> String {
        let taken = Set(state.lists.values.map(\.title))
        guard taken.contains(base) else { return base }
        var suffix = 1
        while taken.contains("\(base) (\(suffix))") { suffix += 1 }
        return "\(base) (\(suffix))"
    }

    private func nextSidebarPosition(group: ID?) -> Double {
        var positions = state.lists(inGroup: group).map(\.position)
        if group == nil { positions += state.groups.values.map(\.position) }
        return (positions.max() ?? -1) + 1
    }

    public var nextSticker: Sticker {
        let (shapes, colors) = (Sticker.Shape.allCases, Sticker.Color.allCases)
        let n = state.lists.count
        return Sticker(shapes[(n + n / colors.count) % shapes.count], colors[n % colors.count])
    }

    @discardableResult
    public func createList(title: String, group: ID? = nil, sticker: Sticker? = nil) -> ID {
        let list = TaskList(
            title: uniqueListTitle(title),
            groupID: group,
            position: nextSidebarPosition(group: group),
            sticker: sticker ?? nextSticker,
            createdAt: now()
        )
        mutate { $0.lists[list.id] = list }
        return list.id
    }

    public func renameList(_ id: ID, to title: String) {
        guard !title.isBlank, state.lists[id]?.isInbox == false else { return }
        mutate(coalesce: "list-name-\(id)") { $0.lists[id]?.title = title.trimmed }
    }

    public func deleteLists(_ ids: [ID]) {
        let ids = ids.filter { state.lists[$0]?.isInbox == false }
        guard !ids.isEmpty else { return }
        mutate { state in
            for task in state.tasks.values where ids.contains(task.listID) { Self.removeTask(task.id, from: &state) }
            for id in ids { state.lists[id] = nil }
        }
    }

    @discardableResult
    public func duplicateList(_ id: ID, copySuffix: String) -> ID? {
        guard let source = state.lists[id] else { return nil }
        var copy = source
        copy.id = newID()
        copy.isInbox = false
        copy.title = uniqueListTitle("\(source.title) \(copySuffix)")
        copy.position = source.position + 0.5
        copy.createdAt = now()
        mutate { state in
            state.lists[copy.id] = copy
            for task in state.tasks(inList: id) {
                var clone = task
                clone.id = newID()
                clone.listID = copy.id
                state.tasks[clone.id] = clone
                for step in state.steps(of: task.id) {
                    var stepCopy = step
                    stepCopy.id = newID()
                    stepCopy.taskID = clone.id
                    state.steps[stepCopy.id] = stepCopy
                }
            }
        }
        return copy.id
    }

    @discardableResult
    public func createList(fromTasks ids: [ID], title: String) -> ID? {
        guard !ids.isEmpty else { return nil }
        let id = createList(title: title)
        moveTasks(ids, toList: id)
        return id
    }

    public func setStickers(_ stickers: [ID: Sticker]) {
        let stickers = stickers.filter { state.lists[$0.key]?.isInbox == false }
        guard !stickers.isEmpty else { return }
        mutate(coalesce: "list-look-" + stickers.keys.sorted().joined(separator: ",")) { state in
            for (id, sticker) in stickers { state.lists[id]?.sticker = sticker }
        }
    }

    public func setSort(_ sort: SortOrder, for container: Container) {
        if case .list(let id) = container {
            mutate { $0.lists[id]?.sort = sort }
        } else if let key = container.smartKey {
            settings.smartSort[key] = sort
        }
    }

    public func setShowCompleted(_ show: Bool, for container: Container) {
        if case .list(let id) = container {
            mutate { $0.lists[id]?.showCompleted = show }
        } else if let key = container.smartKey {
            settings.smartShowCompleted[key] = show
        }
    }

    public func moveLists(_ ids: [ID], toGroup group: ID?, at index: Int? = nil) {
        let ids = ids.filter { state.lists[$0]?.isInbox == false }
        guard !ids.isEmpty, group.map({ state.groups[$0] != nil }) ?? true else { return }
        let order = placing(ids.map(SidebarItem.list), in: group, at: index)
        mutate { state in
            for id in ids { state.lists[id]?.groupID = group }
            Self.number(order, in: &state)
        }
    }

    public func moveGroups(_ ids: [ID], at index: Int? = nil) {
        let ids = ids.filter { state.groups[$0] != nil }
        guard !ids.isEmpty else { return }
        let order = placing(ids.map(SidebarItem.group), in: nil, at: index)
        mutate { Self.number(order, in: &$0) }
    }

    private func placing(_ items: [SidebarItem], in group: ID?, at index: Int?) -> [SidebarItem] {
        let shown = group.map { state.lists(inGroup: $0).map { SidebarItem.list($0.id) } } ?? state.sidebarItems
        var order = shown.filter { !items.contains($0) }
        order.insert(contentsOf: items, at: shown.prefix(max(index ?? shown.count, 0)).filter { !items.contains($0) }.count)
        return order
    }

    private static func number(_ order: [SidebarItem], in state: inout TodoState) {
        for (position, item) in order.enumerated() {
            switch item {
            case .list(let id): state.lists[id]?.position = Double(position)
            case .group(let id): state.groups[id]?.position = Double(position)
            }
        }
    }

    @discardableResult
    public func stackLists(_ ids: [ID], onto target: ID, groupName: String) -> ID? {
        let ids = ids.filter { $0 != target }
        guard !ids.isEmpty, let onto = state.lists[target] else { return nil }
        guard let group = onto.groupID else { return groupLists([target] + ids, name: groupName) }
        let shown = state.lists(inGroup: group).map(\.id)
        moveLists(ids, toGroup: group, at: shown.firstIndex(of: target).map { $0 + 1 })
        return nil
    }

    public var nextGroupColor: Sticker.Color {
        let colors = Sticker.Color.allCases
        return colors[state.groups.count % colors.count]
    }

    @discardableResult
    public func createGroup(name: String, color: Sticker.Color? = nil, icon: ListGroup.Icon = .folder) -> ID {
        let group = newGroup(name: name, color: color, icon: icon)
        mutate { $0.groups[group.id] = group }
        return group.id
    }

    @discardableResult
    public func groupLists(_ ids: [ID], name: String) -> ID? {
        let lists = ids.compactMap { state.lists[$0] }.filter { !$0.isInbox && !$0.isArchived }
        guard let first = lists.first else { return nil }
        let group = newGroup(name: name, color: nil, icon: .folder)
        let holder = first.groupID.map(SidebarItem.group) ?? .list(first.id)
        var order = state.sidebarItems
        order.insert(.group(group.id), at: order.firstIndex(of: holder).map { $0 + 1 } ?? order.count)
        order.removeAll { item in lists.contains { .list($0.id) == item } }
        mutate { state in
            state.groups[group.id] = group
            for (position, list) in lists.enumerated() {
                state.lists[list.id]?.groupID = group.id
                state.lists[list.id]?.position = Double(position)
            }
            Self.number(order, in: &state)
        }
        return group.id
    }

    private func newGroup(name: String, color: Sticker.Color?, icon: ListGroup.Icon) -> ListGroup {
        ListGroup(name: name, position: nextSidebarPosition(group: nil), color: color ?? nextGroupColor, icon: icon)
    }

    public func setGroupLook(_ id: ID, color: Sticker.Color, icon: ListGroup.Icon) {
        mutate(coalesce: "group-look-\(id)") { state in
            state.groups[id]?.color = color
            state.groups[id]?.icon = icon
        }
    }

    public func renameGroup(_ id: ID, to name: String) {
        guard !name.isBlank else { return }
        mutate(coalesce: "group-name-\(id)") { $0.groups[id]?.name = name.trimmed }
    }

    public func ungroup(_ ids: [ID]) {
        let ids = ids.filter { state.groups[$0] != nil }
        guard !ids.isEmpty else { return }
        let freed = Dictionary(uniqueKeysWithValues: ids.map { id in
            (id, state.lists(inGroup: id) + state.archivedLists.filter { $0.groupID == id })
        })
        let order = state.sidebarItems.flatMap { item -> [SidebarItem] in
            guard case .group(let id) = item, let lists = freed[id] else { return [item] }
            return lists.map { .list($0.id) }
        }
        mutate { state in
            for (id, lists) in freed {
                for list in lists { state.lists[list.id]?.groupID = nil }
                state.groups[id] = nil
            }
            Self.number(order, in: &state)
        }
    }

    public func setGroupExpanded(_ id: ID, _ expanded: Bool) {
        mutate(recordUndo: false) { $0.groups[id]?.isExpanded = expanded }
    }

    public func archiveLists(_ ids: [ID]) {
        let ids = ids.filter { state.lists[$0].map { !$0.isInbox && !$0.isArchived } ?? false }
        guard !ids.isEmpty else { return }
        let timestamp = now()
        mutate { state in
            for id in ids { state.lists[id]?.archivedAt = timestamp }
        }
    }

    public func restoreList(_ id: ID) {
        guard let list = state.lists[id], list.isArchived else { return }
        let groupGone = list.groupID.map { state.groups[$0] == nil } ?? false
        let position = groupGone ? nextSidebarPosition(group: nil) : list.position
        mutate { state in
            state.lists[id]?.archivedAt = nil
            if groupGone { state.lists[id]?.groupID = nil }
            state.lists[id]?.position = position
        }
    }

    @discardableResult
    public func keepRecap(_ content: String) -> ID {
        let kept = KeptRecap(keptAt: now(), content: content)
        mutate { $0.keptRecaps[kept.id] = kept }
        return kept.id
    }

    public func deleteKeptRecap(_ id: ID) {
        mutate { $0.keptRecaps[id] = nil }
    }
}
