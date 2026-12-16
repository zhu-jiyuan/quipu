import SwiftUI
import TodoCore

func sectionTitle(_ kind: SectionKind, store: TodoStore) -> String? {
    switch kind {
    case .plain: return nil
    case .completed: return L("Completed")
    case .list(let id): return store.state.lists[id]?.displayTitle
    case .earlier: return L("Earlier")
    case .today: return L("Today")
    case .tomorrow: return L("Tomorrow")
    case .thisWeek: return L("This week")
    case .later: return L("Later")
    case .hitTasks: return L("Tasks")
    case .hitSteps: return L("Steps")
    case .hitNotes: return L("Notes")
    case .hitCategories: return L("Categories")
    case .hitMemories: return L("In Memories")
    case .yesterday: return L("Yesterday")
    case .upcoming: return L("Upcoming")
    case .older: return L("Older")
    case .recentlyAdded: return L("Recently added")
    }
}

struct TaskPaneView: View {
    @Bindable var model: AppModel
    @State private var collapsed: Set<SectionKind> = []
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }
    private var container: Container { model.selection }
    private var queries: Queries { model.queries }

    private var sections: [TaskSection] {
        model.isSearching ? queries.search(model.search) : queries.sections(for: container)
    }

    var body: some View {
        let sections = sections
        VStack(spacing: 0) {
            if model.isSearching {
                searchHeader(found: !sections.isEmpty)
            } else {
                TaskHeader(model: model, container: container, sections: sections)
            }
            content(sections)
            if !model.isSearching, container != .completed {
                AddTaskBar(model: model, container: container)
            }
        }
    }

    private func searchHeader(found: Bool) -> some View {
        Text(L(found ? "Results for: %@" : "No results for: %@", model.search))
            .font(journal.title(28))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 34)
            .padding(.bottom, 14)
    }

    @ViewBuilder private func content(_ sections: [TaskSection]) -> some View {
        if sections.isEmpty {
            EmptyStateView(text: model.isSearching ? L("Try another word.") : emptyText) { emptyArt }
        } else {
            let allowsMove = !model.isSearching && queries.allowsReordering(container)
            ScrollViewReader { proxy in
                List(selection: $model.selectedTasks) {
                    ForEach(sections) { section in
                        sectionView(section, allowsMove: allowsMove)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 10)
                .background(HidesListSelectionHighlight())
                .background(TableMarquee(color: NSColor(journal.inkBlue)))
                .onDeleteCommand { model.deleteTasks() }
                .testID("task-list")
                .contextMenu(forSelectionType: ID.self) { ids in
                    TaskContextMenu(model: model, ids: Array(ids))
                }
                .animation(.snappy(duration: 0.3), value: rowLayout(sections))
                .onChange(of: model.revealTask) { _, id in
                    guard let id else { return }
                    withAnimation(.snappy) { proxy.scrollTo(id) }
                    model.revealTask = nil
                }
            }
            .id(container)
        }
    }

    private func rowLayout(_ sections: [TaskSection]) -> [String] {
        sections.flatMap { section in
            ["\(section.kind)"] + (collapsed.contains(section.kind) ? [] : section.tasks.map(\.id))
        }
    }

    @ViewBuilder private var emptyArt: some View {
        if model.isSearching {
            IconSticker(symbol: "magnifyingglass", color: .blue, size: 76, tilt: -8)
        } else if let smart = SmartList.of(container) {
            IconSticker(symbol: smart.icon, color: smart.color, size: 76, tilt: -8)
        } else if case .list(let id) = container, let list = store.state.lists[id] {
            if list.isInbox {
                InboxSticker(size: 76, tilt: -8)
            } else {
                StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 68, tilt: stickerTilt(id))
            }
        }
    }

    @ViewBuilder private func sectionView(_ section: TaskSection, allowsMove: Bool) -> some View {
        if let title = sectionTitle(section.kind, store: store) {
            SectionHeaderRow(
                title: title,
                count: section.tasks.count,
                isCollapsed: collapsed.contains(section.kind),
                toggle: {
                    withAnimation(.snappy(duration: 0.25)) {
                        if collapsed.contains(section.kind) {
                            collapsed.remove(section.kind)
                        } else {
                            collapsed.insert(section.kind)
                        }
                    }
                }
            )
            .selectionDisabled()
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 2, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
        if !collapsed.contains(section.kind) {
            let ids = section.tasks.map(\.id)
            if section.kind == .hitMemories {
                ForEach(section.tasks) { memoryHit($0) }
            } else if allowsMove, section.kind == .plain {
                ForEach(section.tasks) { taskRow($0) }
                    .onMove { store.reorderTasks(visible: ids, moving: $0, to: $1, in: container) }
            } else {
                ForEach(section.tasks) { taskRow($0) }
            }
        }
    }

    private func taskRow(_ task: TodoTask) -> some View {
        let isSelected = model.selectedTasks.contains(task.id)
        return TaskRow(model: model, task: task, showListName: !isInSingleList, isSelected: isSelected)
            .tag(task.id)
            .listRowInsets(EdgeInsets(top: 1.5, leading: 18, bottom: 1.5, trailing: 18))
            .listRowSeparator(.hidden)
            .itemProvider {
                let shown = sections.flatMap(\.tasks).map(\.id)
                let dragged = isSelected ? shown.filter(model.selectedTasks.contains) : [task.id]
                return NSItemProvider(object: model.beginDrag(.tasks(dragged)) as NSString)
            }
            .listRowBackground(
                Color.clear
                    .labelSticker(isSelected, cornerRadius: 12, edge: journal.inkBlue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
            )
    }

    private func memoryHit(_ task: TodoTask) -> some View {
        Button { model.showMemory(.list(task.listID)) } label: {
            HStack(spacing: 10) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle").foregroundStyle(journal.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).strikethrough(task.isCompleted).foregroundStyle(journal.ink)
                    Text(L("%@ · in Memories", store.state.lists[task.listID]?.title ?? ""))
                        .font(.system(size: 11))
                        .foregroundStyle(journal.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "archivebox").foregroundStyle(journal.muted)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .selectionDisabled()
        .listRowInsets(EdgeInsets(top: 1.5, leading: 26, bottom: 1.5, trailing: 26))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .testID("memory-hit-\(task.title)")
    }

    private var isInSingleList: Bool {
        if case .list = container, !model.isSearching { return true }
        return false
    }

    private var emptyText: String {
        switch container {
        case .myDay: return L("Get things done, every day. Tasks you add here clear out overnight.")
        case .important: return L("Try starring some tasks to see them here.")
        case .planned: return L("Tasks with due dates or reminders show up here.")
        case .all: return L("All your incomplete tasks show up here.")
        case .completed: return L("All your completed tasks show up here.")
        case .list: return L("Nothing here yet. Add a task below.")
        }
    }
}

private struct SectionHeaderRow: View {
    let title: String
    let count: Int
    let isCollapsed: Bool
    let toggle: () -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                Text(title).font(journal.title(17))
                Text("\(count)").font(journal.title(15))
                Spacer()
            }
            .foregroundStyle(journal.muted)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .testID("section-\(title)")
    }
}

private struct EmptyStateView<Art: View>: View {
    let text: String
    @ViewBuilder let art: Art
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            art
            Text(text)
                .font(journal.title(19))
                .multilineTextAlignment(.center)
                .foregroundStyle(journal.muted)
                .frame(maxWidth: 320)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TaskHeader: View {
    @Bindable var model: AppModel
    let container: Container
    let sections: [TaskSection]
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }
    private var queries: Queries { model.queries }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if case .list(let id) = container, let list = store.state.lists[id] {
                Group {
                    if list.isInbox {
                        InboxSticker(size: 40)
                    } else {
                        StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 40, tilt: stickerTilt(id))
                    }
                }
                .padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(model.title(of: container))
                    .font(journal.title(34))
                    .lineLimit(1)
                    .testID("pane-title", value: model.title(of: container))
                WavyLine()
                    .stroke(journal.inkBlue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 130, height: 7)
                if container == .myDay, !model.sidebarDocked {
                    let date = model.currentDay.date(calendar: store.calendar, hour: 12)
                    Text(date.formatted(.dateTime.month(.abbreviated).day().weekday(.wide)))
                        .font(.system(size: 12))
                        .foregroundStyle(journal.muted)
                }
                let tasks = sections.flatMap(\.tasks)
                HStack(spacing: 10) {
                    if !tasks.isEmpty {
                        ProgressDots(done: tasks.filter(\.isCompleted).count, total: tasks.count)
                    }
                    putAway
                }
                .padding(.top, 4)
                sortIndicator
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if container == .planned { plannedFilter }
                listOptions
                if container == .myDay {
                    Button { model.showSuggestions.toggle() } label: {
                        IconSticker(symbol: model.showSuggestions ? "lightbulb.fill" : "lightbulb", color: .blue, size: 30, tilt: 5)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help(L(model.showSuggestions ? "Hide suggestions" : "Show suggestions"))
                    .testID("toggle-suggestions")
                }
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var putAway: some View {
        if case .list(let id) = container, let list = store.state.lists[id], !list.isInbox {
            let tasks = store.state.tasks(inList: id)
            if !tasks.isEmpty, tasks.allSatisfy(\.isCompleted) {
                Button { model.archiveLists([id]) } label: {
                    Label(L("Put away in Memories"), systemImage: "archivebox")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(journal.inkBlue)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .overlay(Capsule().strokeBorder(journal.inkBlue, lineWidth: 1.2))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .testID("put-away")
            }
        }
    }

    @ViewBuilder private var sortIndicator: some View {
        let order = queries.sort(of: container)
        if queries.allowsSorting(container), order.type != .manual {
            HStack(spacing: 6) {
                Button {
                    store.setSort(SortOrder(type: order.type, ascending: !order.ascending), for: container)
                } label: {
                    Image(systemName: order.ascending ? "arrow.up" : "arrow.down")
                }
                .help(L("Reverse sort order"))
                Text(L(Self.sortIndicatorKey(order.type)))
                Button {
                    store.setSort(SortOrder(), for: container)
                } label: {
                    Image(systemName: "xmark")
                }
                .help(L("Remove sort order"))
            }
            .buttonStyle(.plain)
            .font(journal.small)
            .foregroundStyle(journal.muted)
            .padding(.top, 2)
        }
    }

    private static func sortIndicatorKey(_ type: SortType) -> String {
        switch type {
        case .manual: return ""
        case .importance: return "Sorted by importance"
        case .dueDate: return "Sorted by due date"
        case .myDay: return "Sorted by added to My Day"
        case .alphabetical: return "Sorted alphabetically"
        case .creationDate: return "Sorted by creation date"
        }
    }

    private var plannedFilter: some View {
        RowMenu {
            ForEach(PlannedFilter.allCases, id: \.self) { filter in
                Button {
                    store.settings.plannedFilter = filter
                } label: {
                    if store.settings.plannedFilter == filter {
                        Label(Self.filterTitle(filter), systemImage: "checkmark")
                    } else {
                        Text(Self.filterTitle(filter))
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                Text(Self.filterTitle(store.settings.plannedFilter))
                Image(systemName: "chevron.down").imageScale(.small).fontWeight(.semibold)
            }
            .foregroundStyle(journal.ink(on: .blue))
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Capsule().fill(journal.sticker(.blue)))
            .overlay(Capsule().strokeBorder(journal.stickerBorder, lineWidth: journal.stickers ? 2.5 : 0))
        }
        .fixedSize()
    }

    private static func filterTitle(_ filter: PlannedFilter) -> String {
        switch filter {
        case .all: return L("All")
        case .overdue: return L("Overdue")
        case .today: return L("Today")
        case .tomorrow: return L("Tomorrow")
        case .thisWeek: return L("This week")
        case .later: return L("Later")
        }
    }

    private var listOptions: some View {
        RowMenu {
            if queries.allowsSorting(container) {
                Menu(L("Sort by")) { sortMenu }
            }
            ListActions(model: model)
            if case .list(let id) = container, store.state.lists[id]?.isInbox == false {
                Button(L("Delete list"), role: .destructive) { model.deleteLists([id]) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(journal.ink(on: .sage))
                .frame(width: 30, height: 30)
                .background(Circle().fill(journal.sticker(.sage)))
                .overlay(Circle().strokeBorder(journal.stickerBorder, lineWidth: journal.stickers ? 2.5 : 0))
        }
        .rotationEffect(journal.tilt(-6))
        .help(L("List options"))
    }

    @ViewBuilder private var sortMenu: some View {
        sortButton(.importance, L("Importance"))
        sortButton(.dueDate, L("Due date"))
        if container != .myDay { sortButton(.myDay, L("Added to My Day")) }
        sortButton(.alphabetical, L("Alphabetically"))
        sortButton(.creationDate, L("Creation date"))
    }

    private func sortButton(_ type: SortType, _ title: String) -> some View {
        Button(title) {
            store.setSort(SortOrder(type: type, ascending: type.defaultAscending), for: container)
        }
    }
}

struct TaskContextMenu: View {
    @Bindable var model: AppModel
    let ids: [ID]

    private var store: TodoStore { model.store }
    private var tasks: [TodoTask] { ids.compactMap { store.state.tasks[$0] } }

    var body: some View {
        if !tasks.isEmpty {
            let inMyDay = tasks.allSatisfy { model.queries.isInMyDay($0) }
            Button(L(inMyDay ? "Remove from My Day" : "Add to My Day")) { store.toggleMyDay(ids) }
            let important = tasks.allSatisfy(\.isImportant)
            Button(L(important ? "Remove importance" : "Mark as important")) { store.toggleImportant(ids) }
            let completed = tasks.allSatisfy(\.isCompleted)
            Button(L(completed ? "Mark as not completed" : "Mark as completed")) { model.toggleCompleted(ids) }
            Divider()
            Button(L("Due today")) { store.setDueDay(model.currentDay, tasks: ids) }
            Button(L("Due tomorrow")) { store.setDueDay(model.currentDay.adding(days: 1), tasks: ids) }
            if tasks.contains(where: { $0.dueDay != nil }) {
                Button(L("Remove due date")) { store.setDueDay(nil, tasks: ids) }
            }
            Divider()
            Menu(L("Move task to...")) {
                ForEach(model.queries.sidebarOrderedLists()) { list in
                    Button(list.displayTitle) { store.moveTasks(ids, toList: list.id) }
                }
            }
            Button(ids.count == 1 ? L("Create new list from this task") : L("Create new list from %d tasks", ids.count)) {
                model.selectedTasks = Set(ids)
                model.createListFromSelection()
            }
            Button(L("Copy task")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(tasks.map(\.title).joined(separator: "\n"), forType: .string)
            }
            Divider()
            Button(ids.count == 1 ? L("Delete task") : L("Delete %d tasks", ids.count), role: .destructive) {
                model.deleteTasks(ids)
            }
        } else {
            Button(L("New task")) { model.focusAddTask += 1 }
            ListActions(model: model)
        }
    }
}

private struct ListActions: View {
    let model: AppModel

    var body: some View {
        let container = model.selection
        let list: ID? = if case .list(let id) = container { id } else { nil }
        if container == .myDay || list != nil {
            let showing = model.queries.showCompleted(in: container)
            Button(L(showing ? "Hide completed tasks" : "Show completed tasks")) {
                model.store.setShowCompleted(!showing, for: container)
            }
        }
        Button(L("Print list")) { model.printCurrentList() }
        if let list = model.editableList {
            Divider()
            Button(L("Edit list…")) { model.edit(.list(list)) }
        }
    }
}
