import SwiftUI
import TodoCore

func sectionTitle(_ kind: SectionKind, store: TodoStore) -> String? {
    switch kind {
    case .plain: return nil
    case .completed: return L("Completed")
    case .list(let id):
        guard let list = store.state.lists[id] else { return nil }
        return list.isInbox ? L("Tasks") : list.title
    case .earlier: return L("Earlier")
    case .today: return L("Today")
    case .tomorrow: return L("Tomorrow")
    case .thisWeek: return L("This week")
    case .later: return L("Later")
    case .hitTasks: return L("Tasks")
    case .hitSteps: return L("Steps")
    case .hitNotes: return L("Notes")
    case .hitCategories: return L("Categories")
    case .yesterday: return L("Yesterday")
    case .upcoming: return L("Upcoming")
    case .older: return L("Older")
    case .recentlyAdded: return L("Recently added")
    }
}

struct TaskPaneView: View {
    @Bindable var model: AppModel
    @State private var collapsed: Set<SectionKind> = []

    private var store: TodoStore { model.store }
    private var container: Container { model.selection }
    private var queries: Queries { model.queries }

    private var sections: [TaskSection] {
        model.isSearching ? queries.search(model.search) : queries.sections(for: container)
    }

    private var theme: AppTheme { model.theme(of: container) }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                if model.isSearching {
                    searchHeader
                } else {
                    TaskHeader(model: model, container: container)
                }
                content
                if !model.isSearching, container != .completed {
                    AddTaskBar(model: model, container: container)
                }
            }
        }
    }

    private var searchHeader: some View {
        let empty = sections.isEmpty
        return Text(L(empty ? "No results for: %@" : "Results for: %@", model.search))
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 34)
            .padding(.bottom, 14)
            .testID("search-title")
    }

    @ViewBuilder private var content: some View {
        if sections.isEmpty {
            EmptyStateView(text: model.isSearching ? "" : emptyText)
        } else {
            let allowsMove = !model.isSearching && queries.allowsReordering(container)
            List(selection: $model.selectedTasks) {
                ForEach(sections) { section in
                    sectionView(section, allowsMove: allowsMove)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 10)
            .background(HidesListSelectionHighlight())
            .onDeleteCommand { model.deleteTasks() }
            .testID("task-list")
            .contextMenu(forSelectionType: ID.self) { ids in
                TaskContextMenu(model: model, ids: Array(ids))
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
                    if collapsed.contains(section.kind) {
                        collapsed.remove(section.kind)
                    } else {
                        collapsed.insert(section.kind)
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
            if allowsMove, section.kind == .plain {
                ForEach(section.tasks) { taskRow($0) }
                    .onMove { store.reorderTasks(visible: ids, moving: $0, to: $1, in: container) }
            } else {
                ForEach(section.tasks) { taskRow($0) }
            }
        }
    }

    private func taskRow(_ task: TodoTask) -> some View {
        let isSelected = model.selectedTasks.contains(task.id)
        let dragged = isSelected ? Array(model.selectedTasks) : [task.id]
        return TaskRow(model: model, task: task, showListName: !isInSingleList)
            .tag(task.id)
            .listRowInsets(EdgeInsets(top: 1.5, leading: 18, bottom: 1.5, trailing: 18))
            .listRowSeparator(.hidden)
            .listRowBackground(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? AnyShapeStyle(Color.rowSelected) : AnyShapeStyle(Color.rowBackground))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 1.5)
            )
            .itemProvider { NSItemProvider(object: dragPayload(tasks: dragged) as NSString) }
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

extension Color {
    static let rowBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.16, alpha: 0.94)
            : NSColor(white: 1, alpha: 0.94)
    })
    static let rowSelected = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.20, green: 0.27, blue: 0.40, alpha: 0.98)
            : NSColor(red: 0.87, green: 0.92, blue: 1.0, alpha: 0.98)
    })
}

private struct SectionHeaderRow: View {
    let title: String
    let count: Int
    let isCollapsed: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                Text(title).fontWeight(.semibold)
                Text("\(count)").opacity(0.8)
                Spacer()
            }
            .foregroundStyle(.white)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .testID("section-\(title)")
    }
}

private struct EmptyStateView: View {
    let text: String

    var body: some View {
        VStack {
            Spacer()
            Text(text)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: 320)
                .testID("empty-state")
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Header

private struct TaskHeader: View {
    @Bindable var model: AppModel
    let container: Container

    private var store: TodoStore { model.store }
    private var queries: Queries { model.queries }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(model.title(of: container))
                    .font(.system(size: 26, weight: .semibold))
                    .lineLimit(1)
                    .testID("pane-title", value: model.title(of: container))
                listOptions
                Spacer()
                if container == .planned { plannedFilter }
                if container == .myDay {
                    Button {
                        model.showSuggestions.toggle()
                    } label: {
                        Image(systemName: model.showSuggestions ? "lightbulb.fill" : "lightbulb")
                    }
                    .buttonStyle(.plain)
                    .help(L(model.showSuggestions ? "Hide suggestions" : "Show suggestions"))
                    .testID("toggle-suggestions")
                }
            }
            if container == .myDay {
                Text(Date().formatted(Date.FormatStyle().weekday(.wide).month(.wide).day()))
                    .font(.subheadline)
                    .opacity(0.9)
            }
            sortIndicator
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 14)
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
            .font(.caption)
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
        Menu {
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
            Label(Self.filterTitle(store.settings.plannedFilter), systemImage: "line.3.horizontal.decrease")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .tint(.white)
        .testID("planned-filter")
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
        Menu {
            if queries.allowsSorting(container) {
                Menu(L("Sort by")) { sortMenu }
            }
            if showsCompletedToggle {
                let showing = queries.showCompleted(in: container)
                Button(L(showing ? "Hide completed tasks" : "Show completed tasks")) {
                    store.setShowCompleted(!showing, for: container)
                }
            }
            Menu(L("Theme")) {
                ForEach(AppTheme.all) { theme in
                    Button {
                        store.setTheme(theme.id, for: container)
                    } label: {
                        if model.theme(of: container) == theme {
                            Label(theme.id.capitalized, systemImage: "checkmark")
                        } else {
                            Text(theme.id.capitalized)
                        }
                    }
                }
            }
            Button(L("Print list")) { model.printCurrentList() }
            if case .list(let id) = container, store.state.lists[id]?.isInbox == false {
                Divider()
                Button(L("Rename list")) { model.renamingList = id }
                Button(L("Delete list"), role: .destructive) { model.deleteList(id) }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(.white)
        .help(L("List options"))
        .testID("list-options")
    }

    private var showsCompletedToggle: Bool {
        switch container {
        case .myDay, .list: return true
        default: return false
        }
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

// MARK: Add task

private struct AddTaskBar: View {
    @Bindable var model: AppModel
    let container: Container

    @State private var text = ""
    @State private var dueDay: Day?
    @State private var showDatePicker = false
    @State private var pickedDate = Date()
    @FocusState private var focused: Bool

    private var placeholder: String {
        switch container {
        case .myDay: return L("What will you focus on today?")
        case .planned: return L("Add a task due today")
        case .list(let id):
            if let list = model.store.state.lists[id], !list.isInbox {
                return L("Add a task in “%@”", list.title)
            }
            return L("Add a task")
        default: return L("Add a task")
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .foregroundStyle(.white)
                .frame(width: 20)
            // Drawn by hand: macOS ignores colour on a TextField prompt, and the system grey is
            // unreadable on a theme background.
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)
                    .focused($focused)
                    .onSubmit(submit)
                    .testID("add-task-field", value: text)
            }
            if !text.isEmpty { dueMenu }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .onChange(of: model.focusAddTask) { focused = true }
    }

    private var dueMenu: some View {
        Menu {
            Button(L("Due today")) { dueDay = model.currentDay }
            Button(L("Due tomorrow")) { dueDay = model.currentDay.adding(days: 1) }
            Button(L("Due next week")) { dueDay = DateText.nextWeek(from: model.currentDay) }
            Button(L("Pick a date")) { showDatePicker = true }
            if dueDay != nil {
                Divider()
                Button(L("Remove due date")) { dueDay = nil }
            }
        } label: {
            if let dueDay {
                Label(DateText.day(dueDay, today: model.currentDay), systemImage: "calendar")
            } else {
                Image(systemName: "calendar")
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(.white)
        .help(L("Add due date"))
        .popover(isPresented: $showDatePicker) {
            VStack(spacing: 8) {
                DatePicker("", selection: $pickedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Button(L("Save")) {
                    dueDay = Day(pickedDate)
                    showDatePicker = false
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }

    private func submit() {
        guard let id = model.store.addTask(title: text, to: container, dueDay: dueDay) else { return }
        text = ""
        dueDay = nil
        if model.store.settings.openDetailOnCreate {
            model.selectedTasks = [id]
        }
    }
}

// MARK: Context menu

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
                    Button(model.displayTitle(list)) { store.moveTasks(ids, toList: list.id) }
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
        }
    }
}
