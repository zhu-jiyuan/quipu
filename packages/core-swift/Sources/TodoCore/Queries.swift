import Foundation

/// Anything the task pane can show. The four smart lists and user lists go through the same queries.
public enum Container: Hashable, Codable, Sendable {
    case myDay, important, planned, all, completed
    case list(ID)

    public var smartKey: String? {
        switch self {
        case .myDay: return "myDay"
        case .important: return "important"
        case .planned: return "planned"
        case .all: return "all"
        case .completed: return "completed"
        case .list: return nil
        }
    }
}

public enum PlannedFilter: String, Codable, CaseIterable, Sendable {
    case all, overdue, today, tomorrow, thisWeek, later
}

public enum BadgeMode: String, Codable, CaseIterable, Sendable {
    case never, dueAndOverdue, myDay
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var addNewTasksOnTop = true
    public var moveStarredToTop = true
    public var playCompletionSound = true
    public var confirmBeforeDeleting = true
    public var recognizeDates = true
    public var removeDateText = true
    public var openDetailOnCreate = false
    public var autoPopulateMyDay = false
    public var hideEmptySmartLists = false
    public var showMenuBarIcon = false
    public var badge = BadgeMode.myDay
    public var hiddenSmartLists: Set<String> = ["completed"]
    public var smartSort: [String: SortOrder] = [:]
    public var smartShowCompleted: [String: Bool] = [:]
    public var plannedFilter = PlannedFilter.all
    /// Empty leaves AI drafting off. Kept with the settings, out of the database and the undo history.
    public var openAIKey = ""
    /// Empty uses the app's default model.
    public var openAIModel = ""

    public init() {}

    /// Keys missing from an older settings file keep their defaults, so adding a setting never
    /// discards the user's file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let d = AppSettings()
        addNewTasksOnTop = read(.addNewTasksOnTop, d.addNewTasksOnTop)
        moveStarredToTop = read(.moveStarredToTop, d.moveStarredToTop)
        playCompletionSound = read(.playCompletionSound, d.playCompletionSound)
        confirmBeforeDeleting = read(.confirmBeforeDeleting, d.confirmBeforeDeleting)
        recognizeDates = read(.recognizeDates, d.recognizeDates)
        removeDateText = read(.removeDateText, d.removeDateText)
        openDetailOnCreate = read(.openDetailOnCreate, d.openDetailOnCreate)
        autoPopulateMyDay = read(.autoPopulateMyDay, d.autoPopulateMyDay)
        hideEmptySmartLists = read(.hideEmptySmartLists, d.hideEmptySmartLists)
        showMenuBarIcon = read(.showMenuBarIcon, d.showMenuBarIcon)
        badge = read(.badge, d.badge)
        hiddenSmartLists = read(.hiddenSmartLists, d.hiddenSmartLists)
        smartSort = read(.smartSort, d.smartSort)
        smartShowCompleted = read(.smartShowCompleted, d.smartShowCompleted)
        plannedFilter = read(.plannedFilter, d.plannedFilter)
        openAIKey = read(.openAIKey, d.openAIKey)
        openAIModel = read(.openAIModel, d.openAIModel)
    }
}

public enum SectionKind: Hashable, Sendable {
    case plain
    case completed
    case list(ID)
    case earlier, today, tomorrow, thisWeek, later
    case hitTasks, hitSteps, hitNotes, hitCategories
    case yesterday, upcoming, older, recentlyAdded
}

public struct TaskSection: Identifiable, Equatable, Sendable {
    public var kind: SectionKind
    public var tasks: [TodoTask]
    public var id: SectionKind { kind }

    public init(kind: SectionKind, tasks: [TodoTask]) {
        self.kind = kind
        self.tasks = tasks
    }
}

public struct Queries {
    public var state: TodoState
    public var settings: AppSettings
    public var today: Day
    public var calendar: Calendar

    public init(state: TodoState, settings: AppSettings, today: Day, calendar: Calendar = .current) {
        self.state = state
        self.settings = settings
        self.today = today
        self.calendar = calendar
    }

    // MARK: Membership

    /// The day a task is planned for: its due date, or failing that its reminder.
    public func plannedDay(_ task: TodoTask) -> Day? {
        task.dueDay ?? task.reminderAt.map { Day($0, calendar: calendar) }
    }

    public func isInMyDay(_ task: TodoTask) -> Bool {
        if task.committedDay == today { return true }
        guard settings.autoPopulateMyDay, task.postponedDay != today else { return false }
        return plannedDay(task) == today
    }

    private func includes(_ task: TodoTask, _ container: Container) -> Bool {
        switch container {
        case .myDay: return isInMyDay(task)
        case .important: return task.isImportant && !task.isCompleted
        case .planned: return plannedDay(task) != nil && !task.isCompleted
        case .all: return !task.isCompleted
        case .completed: return task.isCompleted
        case .list(let id): return task.listID == id
        }
    }

    public func count(_ container: Container) -> Int {
        state.tasks.values.reduce(into: 0) { total, task in
            guard includes(task, container) else { return }
            if container == .completed || !task.isCompleted { total += 1 }
        }
    }

    // MARK: Sorting

    public func sort(of container: Container) -> SortOrder {
        switch container {
        case .list(let id): return state.lists[id]?.sort ?? SortOrder()
        case .planned: return settings.smartSort["planned"] ?? SortOrder(type: .dueDate, ascending: true)
        default: return settings.smartSort[container.smartKey ?? ""] ?? SortOrder()
        }
    }

    public func allowsSorting(_ container: Container) -> Bool {
        container != .planned && container != .completed
    }

    /// Only a manual sort leaves the user's own order in place. Sections that are built from a
    /// grouping (All, Planned, Completed) have no single order to drag within.
    public func allowsReordering(_ container: Container) -> Bool {
        switch container {
        case .myDay, .important, .list: return sort(of: container).type == .manual
        case .planned, .all, .completed: return false
        }
    }

    public func showCompleted(in container: Container) -> Bool {
        switch container {
        case .list(let id): return state.lists[id]?.showCompleted ?? true
        default: return settings.smartShowCompleted[container.smartKey ?? ""] ?? true
        }
    }

    private func manualKey(_ task: TodoTask, _ container: Container) -> Double {
        container == .myDay ? task.committedOrder : task.position
    }

    /// Stable, total order: every branch ends in the user's order and then the id, so rows never
    /// jump between renders. A missing due date sorts last in both directions.
    func sorted(_ tasks: [TodoTask], in container: Container) -> [TodoTask] {
        let order = sort(of: container)
        return tasks.sorted { a, b in
            if order.type == .manual, settings.moveStarredToTop, a.isImportant != b.isImportant {
                return a.isImportant
            }
            if let decided = compare(a, b, by: order) { return decided }
            let (ka, kb) = (manualKey(a, container), manualKey(b, container))
            return ka != kb ? ka < kb : a.id < b.id
        }
    }

    private func compare(_ a: TodoTask, _ b: TodoTask, by order: SortOrder) -> Bool? {
        func directed(_ ascendingResult: Bool) -> Bool { order.ascending ? ascendingResult : !ascendingResult }
        switch order.type {
        case .manual:
            return nil
        case .importance:
            return a.isImportant == b.isImportant ? nil : directed(b.isImportant)
        case .dueDate:
            switch (a.dueDay, b.dueDay) {
            case (nil, nil): return nil
            case (nil, _): return false
            case (_, nil): return true
            case let (x?, y?): return x == y ? nil : directed(x < y)
            }
        case .myDay:
            let (x, y) = (isInMyDay(a), isInMyDay(b))
            return x == y ? nil : directed(y)
        case .alphabetical:
            let result = a.title.localizedStandardCompare(b.title)
            return result == .orderedSame ? nil : directed(result == .orderedAscending)
        case .creationDate:
            return a.createdAt == b.createdAt ? nil : directed(a.createdAt < b.createdAt)
        }
    }

    // MARK: Sections

    public func sections(for container: Container) -> [TaskSection] {
        let members = state.tasks.values.filter { includes($0, container) }
        switch container {
        case .planned:
            return plannedSections(members)
        case .all:
            return listSections(members.filter { !$0.isCompleted }, in: container)
        case .completed:
            return listSections(members, in: container)
        case .myDay, .important, .list:
            let active = sorted(members.filter { !$0.isCompleted }, in: container)
            var sections = active.isEmpty ? [] : [TaskSection(kind: .plain, tasks: active)]
            if showCompleted(in: container) {
                let done = members.filter(\.isCompleted).sorted(by: Self.recentlyCompletedFirst)
                if !done.isEmpty { sections.append(TaskSection(kind: .completed, tasks: done)) }
            }
            return sections
        }
    }

    private static func recentlyCompletedFirst(_ a: TodoTask, _ b: TodoTask) -> Bool {
        let (x, y) = (a.completedAt ?? .distantPast, b.completedAt ?? .distantPast)
        return x != y ? x > y : a.id < b.id
    }

    private func listSections(_ tasks: [TodoTask], in container: Container) -> [TaskSection] {
        let byList = Dictionary(grouping: tasks, by: \.listID)
        let ordered = sidebarOrderedLists().filter { byList[$0.id] != nil }
        return ordered.map { list in
            let members = byList[list.id]!
            return TaskSection(
                kind: .list(list.id),
                tasks: container == .completed ? members.sorted(by: Self.recentlyCompletedFirst) : sorted(members, in: .list(list.id))
            )
        }
    }

    /// Inbox first, then lists in the order the sidebar shows them.
    public func sidebarOrderedLists() -> [TaskList] {
        var result = state.inbox.map { [$0] } ?? []
        result += state.lists(inGroup: nil)
        for group in state.sortedGroups { result += state.lists(inGroup: group.id) }
        return result
    }

    private func plannedBucket(_ day: Day) -> SectionKind {
        if day < today { return .earlier }
        if day == today { return .today }
        if day == today.adding(days: 1, calendar: calendar) { return .tomorrow }
        return isInCurrentWeek(day) ? .thisWeek : .later
    }

    private func isInCurrentWeek(_ day: Day) -> Bool {
        let offset = (today.weekday(calendar: calendar) - calendar.firstWeekday + 7) % 7
        return day <= today.adding(days: 6 - offset, calendar: calendar)
    }

    private func plannedSections(_ tasks: [TodoTask]) -> [TaskSection] {
        let order: [SectionKind] = [.earlier, .today, .tomorrow, .thisWeek, .later]
        let wanted: Set<SectionKind>
        switch settings.plannedFilter {
        case .all: wanted = Set(order)
        case .overdue: wanted = [.earlier]
        case .today: wanted = [.today]
        case .tomorrow: wanted = [.tomorrow]
        case .thisWeek: wanted = [.today, .tomorrow, .thisWeek]
        case .later: wanted = [.later]
        }
        let grouped = Dictionary(grouping: tasks) { plannedBucket(plannedDay($0)!) }
        return order.compactMap { kind in
            guard wanted.contains(kind), let members = grouped[kind] else { return nil }
            let inDateOrder = members.sorted { a, b in
                let (x, y) = (plannedDay(a)!, plannedDay(b)!)
                return x != y ? x < y : (a.position, a.id) < (b.position, b.id)
            }
            return TaskSection(kind: kind, tasks: inDateOrder)
        }
    }

    // MARK: My Day suggestions

    /// Each task lands in the first bucket that wants it. Tasks already in My Day, completed, or removed
    /// from My Day today are excluded.
    public func suggestions(limitPerBucket: Int = 8) -> [TaskSection] {
        var candidates = state.tasks.values.filter {
            !$0.isCompleted && !isInMyDay($0) && $0.postponedDay != today
        }
        let tomorrow = today.adding(days: 1, calendar: calendar)
        let nextWeek = today.adding(days: 7, calendar: calendar)
        let recentCutoff = today.adding(days: -7, calendar: calendar)

        func take(_ kind: SectionKind, _ test: (TodoTask) -> Bool, by order: (TodoTask, TodoTask) -> Bool) -> TaskSection? {
            let matched = candidates.filter(test).sorted(by: order)
            guard !matched.isEmpty else { return nil }
            candidates.removeAll(where: test)
            return TaskSection(kind: kind, tasks: Array(matched.prefix(limitPerBucket)))
        }
        func byPlannedDay(_ a: TodoTask, _ b: TodoTask) -> Bool {
            let (x, y) = (plannedDay(a), plannedDay(b))
            if x != y, let x, let y { return x < y }
            return (a.position, a.id) < (b.position, b.id)
        }
        func newestFirst(_ a: TodoTask, _ b: TodoTask) -> Bool {
            a.createdAt != b.createdAt ? a.createdAt > b.createdAt : a.id < b.id
        }
        func oldestFirst(_ a: TodoTask, _ b: TodoTask) -> Bool {
            a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id < b.id
        }

        let sections: [TaskSection?] = [
            take(.today, { plannedDay($0) == today }, by: byPlannedDay),
            take(.yesterday, { ($0.committedDay ?? today) < today }, by: newestFirst),
            take(.earlier, { (plannedDay($0) ?? today) < today }, by: byPlannedDay),
            take(.upcoming, {
                guard let day = plannedDay($0) else { return false }
                return day >= tomorrow && day <= nextWeek
            }, by: byPlannedDay),
            take(.recentlyAdded, {
                plannedDay($0) == nil && Day($0.createdAt, calendar: calendar) >= recentCutoff
            }, by: newestFirst),
            take(.older, { plannedDay($0) == nil }, by: oldestFirst),
        ]
        return sections.compactMap { $0 }
    }

    // MARK: Search

    /// Matches ignoring case and diacritics, and shows a task under the first field that matched.
    public func search(_ rawQuery: String) -> [TaskSection] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        func matches(_ text: String) -> Bool {
            text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        var buckets: [SectionKind: [TodoTask]] = [:]
        let stepsByTask = Dictionary(grouping: state.steps.values, by: \.taskID)
        for task in state.tasks.values {
            let kind: SectionKind
            if matches(task.title) {
                kind = .hitTasks
            } else if stepsByTask[task.id]?.contains(where: { matches($0.title) }) == true {
                kind = .hitSteps
            } else if matches(task.note) {
                kind = .hitNotes
            } else if task.categories.contains(where: matches) {
                kind = .hitCategories
            } else {
                continue
            }
            buckets[kind, default: []].append(task)
        }
        return [SectionKind.hitTasks, .hitSteps, .hitNotes, .hitCategories].compactMap { kind in
            guard let tasks = buckets[kind] else { return nil }
            let ordered = tasks.sorted { a, b in
                a.isCompleted != b.isCompleted ? b.isCompleted : (a.createdAt, a.id) > (b.createdAt, b.id)
            }
            return TaskSection(kind: kind, tasks: ordered)
        }
    }

    // MARK: Badge

    public var badgeCount: Int {
        switch settings.badge {
        case .never:
            return 0
        case .myDay:
            return count(.myDay)
        case .dueAndOverdue:
            return state.tasks.values.filter { task in
                guard !task.isCompleted, let day = plannedDay(task) else { return false }
                return day <= today
            }.count
        }
    }

    /// Whether the sidebar shows this smart list right now.
    public func isVisible(_ container: Container) -> Bool {
        guard let key = container.smartKey, container != .myDay else { return true }
        if settings.hiddenSmartLists.contains(key) { return false }
        return !settings.hideEmptySmartLists || count(container) > 0
    }
}
