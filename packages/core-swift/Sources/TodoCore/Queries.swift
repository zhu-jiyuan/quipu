import Foundation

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

    var placement: WritableKeyPath<TodoTask, Double> { self == .myDay ? \.committedOrder : \.position }
}

public enum SectionKind: Hashable, Sendable {
    case plain
    case completed
    case list(ID)
    case earlier, today, tomorrow, thisWeek, later
    case hitTasks, hitSteps, hitNotes, hitCategories
    case hitMemories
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

    public var unseenMemories: Int {
        guard let seen = settings.memoriesSeenAt else { return 0 }
        return state.keptRecaps.values.filter { $0.keptAt > seen }.count + state.archivedLists.filter { $0.archivedAt! > seen }.count
    }

    public func plannedDay(_ task: TodoTask) -> Day? {
        task.dueDay ?? task.reminderAt.map { Day($0, calendar: calendar) }
    }

    public func isInMyDay(_ task: TodoTask) -> Bool {
        task.committedDay == today || (task.postponedDay != today && plannedDay(task) == today)
    }

    public func isActive(_ task: TodoTask) -> Bool {
        state.lists[task.listID]?.isArchived != true
    }

    private func includes(_ task: TodoTask, _ container: Container) -> Bool {
        if case .list(let id) = container { return task.listID == id }
        guard isActive(task) else { return false }
        switch container {
        case .myDay: return isInMyDay(task)
        case .important: return task.isImportant && !task.isCompleted
        case .planned: return plannedDay(task) != nil && !task.isCompleted
        case .all: return !task.isCompleted
        case .completed: return task.isCompleted
        case .list: return false
        }
    }

    public func count(_ container: Container) -> Int {
        state.tasks.values.reduce(into: 0) { total, task in
            guard includes(task, container) else { return }
            if container == .completed || !task.isCompleted { total += 1 }
        }
    }

    public func sort(of container: Container) -> SortOrder {
        switch container {
        case .list(let id): return state.lists[id]?.sort ?? SortOrder()
        default: return settings.smartSort[container.smartKey ?? ""] ?? SortOrder()
        }
    }

    public func allowsSorting(_ container: Container) -> Bool {
        container != .planned && container != .completed
    }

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

    func sorted(_ tasks: [TodoTask], in container: Container) -> [TodoTask] {
        let order = sort(of: container)
        let placed = container.placement
        return tasks.sorted { a, b in
            if order.type == .manual, settings.moveStarredToTop, a.isImportant != b.isImportant {
                return a.isImportant
            }
            if let decided = compare(a, b, by: order) { return decided }
            return (a[keyPath: placed], a.id) < (b[keyPath: placed], b.id)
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
        let sortChosen = sort(of: container).type != .manual
        return ordered.map { list in
            let members = byList[list.id]!
            return TaskSection(
                kind: .list(list.id),
                tasks: container == .completed
                    ? members.sorted(by: Self.recentlyCompletedFirst)
                    : sorted(members, in: sortChosen ? container : .list(list.id))
            )
        }
    }

    public func sidebarOrderedLists() -> [TaskList] {
        var result = state.inbox.map { [$0] } ?? []
        for item in state.sidebarItems {
            switch item {
            case .list(let id): result += state.lists[id].map { [$0] } ?? []
            case .group(let id): result += state.lists(inGroup: id)
            }
        }
        return result
    }

    private func plannedBucket(_ day: Day) -> SectionKind {
        if day < today { return .earlier }
        if day == today { return .today }
        if day == today.adding(days: 1, calendar: calendar) { return .tomorrow }
        return day <= today.startOfWeek(calendar: calendar).adding(days: 6, calendar: calendar) ? .thisWeek : .later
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

    public func suggestions() -> [TaskSection] {
        var candidates = state.tasks.values.filter {
            !$0.isCompleted && isActive($0) && !isInMyDay($0) && $0.postponedDay != today
        }
        let tomorrow = today.adding(days: 1, calendar: calendar)
        let nextWeek = today.adding(days: 7, calendar: calendar)
        let recentCutoff = today.adding(days: -7, calendar: calendar)

        func take(_ kind: SectionKind, _ test: (TodoTask) -> Bool, by order: (TodoTask, TodoTask) -> Bool) -> TaskSection? {
            let matched = candidates.filter(test).sorted(by: order)
            guard !matched.isEmpty else { return nil }
            candidates.removeAll(where: test)
            return TaskSection(kind: kind, tasks: Array(matched.prefix(8)))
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

    public func search(_ rawQuery: String) -> [TaskSection] {
        let query = rawQuery.trimmed
        guard !query.isEmpty else { return [] }
        func matches(_ text: String) -> Bool {
            text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        var buckets: [SectionKind: [TodoTask]] = [:]
        let stepsByTask = Dictionary(grouping: state.steps.values, by: \.taskID)
        for task in state.tasks.values {
            var kind: SectionKind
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
            if !isActive(task) { kind = .hitMemories }
            buckets[kind, default: []].append(task)
        }
        return [SectionKind.hitTasks, .hitSteps, .hitNotes, .hitCategories, .hitMemories].compactMap { kind in
            guard let tasks = buckets[kind] else { return nil }
            let ordered = tasks.sorted { a, b in
                a.isCompleted != b.isCompleted ? b.isCompleted : (a.createdAt, a.id) > (b.createdAt, b.id)
            }
            return TaskSection(kind: kind, tasks: ordered)
        }
    }

    public var badgeCount: Int {
        switch settings.badge {
        case .never:
            return 0
        case .myDay:
            return count(.myDay)
        case .dueAndOverdue:
            return state.tasks.values.filter { task in
                guard !task.isCompleted, isActive(task), let day = plannedDay(task) else { return false }
                return day <= today
            }.count
        }
    }

    public func pendingReminders(after now: Date, limit: Int) -> [TodoTask] {
        let pending = state.tasks.values.filter { !$0.isCompleted && isActive($0) && ($0.reminderAt ?? .distantPast) > now }
        return Array(pending.sorted { ($0.reminderAt!, $0.id) < ($1.reminderAt!, $1.id) }.prefix(limit))
    }

    public static let inboxKey = "inbox"

    public func builtInKey(_ container: Container) -> String? {
        if case .list(let id) = container { return state.lists[id]?.isInbox == true ? Self.inboxKey : nil }
        return container.smartKey
    }

    public func isVisible(_ container: Container) -> Bool {
        guard container != .myDay, let key = builtInKey(container) else { return true }
        if settings.hiddenSmartLists.contains(key) { return false }
        return !settings.hideEmptySmartLists || count(container) > 0
    }
}
