import Foundation
import Observation

/// The single source of truth. Every change goes through `mutate`, which is what gives the app
/// undo for free and keeps memory and SQLite from drifting apart.
@Observable
public final class TodoStore {
    public private(set) var state: TodoState
    public var settings: AppSettings
    /// Set when a write failed and the change was rolled back, so the UI can say so.
    public var lastError: String?

    public var now: () -> Date
    public var calendar: Calendar

    @ObservationIgnored private let database: Database?
    @ObservationIgnored private var undoStack: [TodoState] = []
    @ObservationIgnored private var redoStack: [TodoState] = []
    @ObservationIgnored private var lastCoalesceKey: String?
    private var undoDepth = 0
    private var redoDepth = 0
    private static let undoLimit = 100

    public var canUndo: Bool { undoDepth > 0 }
    public var canRedo: Bool { redoDepth > 0 }

    public init(
        database: Database? = nil,
        settings: AppSettings = AppSettings(),
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) throws {
        self.database = database
        self.settings = settings
        self.now = now
        self.calendar = calendar
        self.state = try database?.load() ?? TodoState()
        if state.inbox == nil {
            let inbox = TaskList(title: "Tasks", position: 0, isInbox: true, sticker: Sticker(.square, .blue), createdAt: now())
            mutate(recordUndo: false) { $0.lists[inbox.id] = inbox }
        }
    }

    public var today: Day { Day(now(), calendar: calendar) }

    public var queries: Queries {
        Queries(state: state, settings: settings, today: today, calendar: calendar)
    }

    // MARK: Mutation core

    /// - Parameter coalesce: consecutive changes sharing a key form one undo step (typing in a note).
    public func mutate(recordUndo: Bool = true, coalesce: String? = nil, _ body: (inout TodoState) -> Void) {
        var next = state
        body(&next)
        guard next != state else { return }
        do {
            try database?.apply(from: state, to: next)
        } catch {
            lastError = String(describing: error)
            return
        }
        if recordUndo {
            if coalesce == nil || coalesce != lastCoalesceKey {
                undoStack.append(state)
                if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
            }
            redoStack.removeAll()
            lastCoalesceKey = coalesce
            syncDepths()
        }
        state = next
    }

    public func undo() {
        guard let target = undoStack.last, restore(target) else { return }
        undoStack.removeLast()
        redoStack.append(previousState)
        finishHistoryStep()
    }

    public func redo() {
        guard let target = redoStack.last, restore(target) else { return }
        redoStack.removeLast()
        undoStack.append(previousState)
        finishHistoryStep()
    }

    @ObservationIgnored private var previousState = TodoState()

    /// Writes `target` through and makes it current. The entry stays on its stack if the write fails.
    private func restore(_ target: TodoState) -> Bool {
        do {
            try database?.apply(from: state, to: target)
        } catch {
            lastError = String(describing: error)
            return false
        }
        previousState = state
        state = target
        return true
    }

    private func finishHistoryStep() {
        lastCoalesceKey = nil
        syncDepths()
    }

    private func syncDepths() {
        undoDepth = undoStack.count
        redoDepth = redoStack.count
    }

    // MARK: Tasks

    /// Adds a task the way the container implies: My Day commits it, Important stars it, Planned dues it
    /// today, and every smart list files it in the inbox. `ignoring` holds phrases not to read as dates.
    @discardableResult
    public func addTask(title rawTitle: String, to container: Container, dueDay: Day? = nil, ignoring: [String] = []) -> ID? {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var draft = settings.recognizeDates
            ? DateParser(now: now(), calendar: calendar)
                .parse(trimmed, removeRecognizedText: settings.removeDateText, ignoring: ignoring)
            : TaskDraft(title: trimmed)
        if let dueDay { draft.dueDay = dueDay }
        return addTasks([draft], to: container).first
    }

    /// Adds drafts as one step, so one undo takes them all back. Each lands as `addTask` describes, in
    /// the draft's own list if it names one.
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
        // Added one by one to the top, they would read bottom-up.
        let ordered = settings.addNewTasksOnTop ? Array(drafts.reversed()) : drafts
        var ids: [ID] = []
        mutate { state in
            for draft in ordered {
                let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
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
        return settings.addNewTasksOnTop ? ids.reversed() : ids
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
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { $0.tasks[id]?.title = trimmed }
    }

    public func setNote(_ note: String, task id: ID) {
        mutate(coalesce: "note:\(id)") { $0.tasks[id]?.note = note }
    }

    /// Flips all of `ids` to one value: if any is still open, they all complete.
    public func toggleCompleted(_ ids: [ID]) {
        let tasks = ids.compactMap { state.tasks[$0] }
        guard !tasks.isEmpty else { return }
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
    }

    /// Completing a repeating task leaves it completed and creates the next one, with unfinished
    /// steps so the checklist starts over.
    private func spawnNextOccurrence(of task: TodoTask, in state: inout TodoState) {
        guard let recurrence = task.recurrence else { return }
        let from = task.dueDay ?? today
        let nextDay = recurrence.next(after: from, calendar: calendar)

        var next = task
        next.id = newID()
        next.completedAt = nil
        next.dueDay = nextDay
        next.committedDay = nil
        next.postponedDay = nil
        next.createdAt = now()
        if let reminder = task.reminderAt {
            let time = calendar.dateComponents([.hour, .minute], from: reminder)
            next.reminderAt = nextDay.date(calendar: calendar, hour: time.hour ?? 9, minute: time.minute ?? 0)
        }
        state.tasks[next.id] = next
        for step in state.steps(of: task.id) {
            var copy = step
            copy.id = newID()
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
            for task in tasks {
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
                // A repeating task needs a date to repeat from.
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
            for id in ids where state.tasks[id] != nil && state.tasks[id]?.listID != listID {
                state.tasks[id]?.listID = listID
                state.tasks[id]?.position = position
                position += step
            }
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

    /// Reorders a visible run of rows. Moved rows land between their new neighbours by fractional
    /// position, so only they are written, not the whole list.
    public func reorderTasks(visible: [ID], moving: IndexSet, to destination: Int, in container: Container) {
        var ids = visible
        let moved = moving.sorted().map { ids[$0] }
        let insertAt = destination - moving.filter { $0 < destination }.count
        for index in moving.sorted(by: >) { ids.remove(at: index) }
        ids.insert(contentsOf: moved, at: insertAt)

        func key(_ id: ID) -> Double? {
            guard let task = state.tasks[id] else { return nil }
            return container == .myDay ? task.committedOrder : task.position
        }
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
                let value = lower + gap * Double(offset + 1)
                if container == .myDay {
                    state.tasks[id]?.committedOrder = value
                } else {
                    state.tasks[id]?.position = value
                }
            }
        }
    }

    // MARK: Steps

    @discardableResult
    public func addStep(title: String, task id: ID) -> ID? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, state.tasks[id] != nil else { return nil }
        let position = (state.steps(of: id).map(\.position).max() ?? -1) + 1
        let step = TaskStep(taskID: id, title: trimmed, position: position)
        mutate { $0.steps[step.id] = step }
        return step.id
    }

    public func toggleStep(_ id: ID) {
        mutate { state in
            if let done = state.steps[id]?.isCompleted { state.steps[id]?.isCompleted = !done }
        }
    }

    public func setStepTitle(_ title: String, step id: ID) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { $0.steps[id]?.title = trimmed }
    }

    public func deleteStep(_ id: ID) {
        mutate { $0.steps[id] = nil }
    }

    /// Turns a step into a task in the same list, placed where a new task would go.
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

    // MARK: Attachments

    public func addAttachment(_ attachment: Attachment) {
        mutate { $0.attachments[attachment.id] = attachment }
    }

    public func removeAttachment(_ id: ID) {
        mutate { $0.attachments[id] = nil }
    }

    // MARK: Lists

    /// "Untitled list", then "Untitled list (1)", (2)…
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

    @discardableResult
    /// Without a sticker, lists take the palette colours in turn so neighbours differ.
    public func createList(title: String, group: ID? = nil, sticker: Sticker? = nil) -> ID {
        let colors = Sticker.Color.allCases
        let list = TaskList(
            title: uniqueListTitle(title),
            groupID: group,
            position: nextSidebarPosition(group: group),
            sticker: sticker ?? Sticker(.circle, colors[state.lists.count % colors.count]),
            createdAt: now()
        )
        mutate { $0.lists[list.id] = list }
        return list.id
    }

    public func renameList(_ id: ID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, state.lists[id]?.isInbox == false else { return }
        mutate { $0.lists[id]?.title = trimmed }
    }

    public func deleteList(_ id: ID) {
        guard let list = state.lists[id], !list.isInbox else { return }
        mutate { state in
            for task in state.tasks.values where task.listID == id { Self.removeTask(task.id, from: &state) }
            state.lists[id] = nil
        }
    }

    /// Copies the list and its open and completed tasks with steps. Attachments stay with the original,
    /// because their files live under the original task's folder.
    @discardableResult
    public func duplicateList(_ id: ID, copySuffix: String = "copy") -> ID? {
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

    public func setSticker(_ sticker: Sticker, list id: ID) {
        mutate { $0.lists[id]?.sticker = sticker }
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

    public func moveList(_ id: ID, toGroup group: ID?) {
        guard state.lists[id]?.isInbox == false, state.lists[id]?.groupID != group else { return }
        let position = nextSidebarPosition(group: group)
        mutate { state in
            state.lists[id]?.groupID = group
            state.lists[id]?.position = position
        }
    }

    /// Reorders lists within one level of the sidebar (ungrouped, or inside a group).
    public func reorderLists(group: ID?, moving: IndexSet, to destination: Int) {
        var ids = state.lists(inGroup: group).map(\.id)
        let moved = moving.sorted().map { ids[$0] }
        let insertAt = destination - moving.filter { $0 < destination }.count
        for index in moving.sorted(by: >) { ids.remove(at: index) }
        ids.insert(contentsOf: moved, at: insertAt)
        mutate { state in
            for (position, id) in ids.enumerated() { state.lists[id]?.position = Double(position) }
        }
    }

    // MARK: Groups

    @discardableResult
    public func createGroup(name: String, color: Sticker.Color? = nil, icon: ListGroup.Icon = .folder) -> ID {
        let colors = Sticker.Color.allCases
        let group = ListGroup(
            name: name, position: nextSidebarPosition(group: nil),
            color: color ?? colors[state.groups.count % colors.count], icon: icon
        )
        mutate { $0.groups[group.id] = group }
        return group.id
    }

    /// Picking colours and icons one after another is one undo step.
    public func setGroupLook(_ id: ID, color: Sticker.Color, icon: ListGroup.Icon) {
        mutate(coalesce: "group-look-\(id)") { state in
            state.groups[id]?.color = color
            state.groups[id]?.icon = icon
        }
    }

    public func renameGroup(_ id: ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { $0.groups[id]?.name = trimmed }
    }

    /// Removes the group and keeps its lists, which move to the top level.
    public func ungroup(_ id: ID) {
        guard state.groups[id] != nil else { return }
        let base = nextSidebarPosition(group: nil)
        mutate { state in
            for (offset, list) in state.lists(inGroup: id).enumerated() {
                state.lists[list.id]?.groupID = nil
                state.lists[list.id]?.position = base + Double(offset)
            }
            state.groups[id] = nil
        }
    }

    /// Expanding a group is view state, not an edit, so it stays out of undo.
    public func setGroupExpanded(_ id: ID, _ expanded: Bool) {
        mutate(recordUndo: false) { $0.groups[id]?.isExpanded = expanded }
    }
}
