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
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }
    private var container: Container { model.selection }
    private var queries: Queries { model.queries }

    private var sections: [TaskSection] {
        model.isSearching ? queries.search(model.search) : queries.sections(for: container)
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.isSearching {
                searchHeader
            } else {
                TaskHeader(model: model, container: container, sections: sections)
            }
            content
            if !model.isSearching, container != .completed {
                AddTaskBar(model: model, container: container)
            }
        }
    }

    private var searchHeader: some View {
        let empty = sections.isEmpty
        return Text(L(empty ? "No results for: %@" : "Results for: %@", model.search))
            .font(journal.title(28))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 34)
            .padding(.bottom, 14)
            .testID("search-title")
    }

    @ViewBuilder private var content: some View {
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
                .onDeleteCommand { model.deleteTasks() }
                .testID("task-list")
                .contextMenu(forSelectionType: ID.self) { ids in
                    TaskContextMenu(model: model, ids: Array(ids))
                }
                // Rows slide in, out and between sections whatever moved them, undo included.
                .animation(.snappy(duration: 0.3), value: rowLayout)
                .onChange(of: model.revealTask) { _, id in
                    guard let id else { return }
                    withAnimation(.snappy) { proxy.scrollTo(id) }
                    model.revealTask = nil
                }
            }
            // Another list is another page: it replaces this one instead of animating row by row.
            .id(container)
        }
    }

    /// What the rows are and where they sit, without their contents.
    private var rowLayout: [String] {
        sections.flatMap { section in
            ["\(section.kind)"] + (collapsed.contains(section.kind) ? [] : section.tasks.map(\.id))
        }
    }

    @ViewBuilder private var emptyArt: some View {
        switch container {
        case _ where model.isSearching: IconSticker(symbol: "magnifyingglass", color: .blue, size: 76, tilt: -8)
        case .myDay: IconSticker(symbol: "sun.max", color: .butter, size: 76, tilt: -8)
        case .important: IconSticker(symbol: "star", color: .pink, size: 76, tilt: -8)
        case .planned: IconSticker(symbol: "calendar", color: .blue, size: 76, tilt: -8)
        case .all: IconSticker(symbol: "infinity", color: .coral, size: 76, tilt: -8)
        case .completed: IconSticker(symbol: "checkmark", color: .sage, size: 76, tilt: -8)
        case .list(let id):
            if let sticker = store.state.lists[id]?.sticker {
                StickerView(shape: sticker.shape, color: journal.sticker(sticker.color), size: 68, tilt: stickerTilt(id))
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
        return TaskRow(model: model, task: task, showListName: !isInSingleList, isSelected: isSelected)
            .tag(task.id)
            .listRowInsets(EdgeInsets(top: 1.5, leading: 18, bottom: 1.5, trailing: 18))
            .listRowSeparator(.hidden)
            .listRowBackground(
                Color.clear
                    .labelSticker(isSelected, cornerRadius: 12)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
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
    let sections: [TaskSection]
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }
    private var queries: Queries { model.queries }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            if container == .myDay {
                CalendarSticker(day: model.currentDay)
                    .padding(.top, 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(model.title(of: container))
                    .font(journal.title(34))
                    .lineLimit(1)
                    .testID("pane-title", value: model.title(of: container))
                WavyLine()
                    .stroke(journal.inkBlue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 130, height: 7)
                let tasks = sections.flatMap(\.tasks)
                if !tasks.isEmpty {
                    ProgressDots(done: tasks.filter(\.isCompleted).count, total: tasks.count)
                        .padding(.top, 4)
                }
                sortIndicator
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if container == .planned { plannedFilter }
                listOptions
                if container == .myDay {
                    StickerButton(
                        symbol: model.showSuggestions ? "lightbulb.fill" : "lightbulb",
                        color: .blue,
                        help: L(model.showSuggestions ? "Hide suggestions" : "Show suggestions"),
                        tilt: 5
                    ) {
                        model.showSuggestions.toggle()
                    }
                    .testID("toggle-suggestions")
                }
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, 12)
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
        .foregroundStyle(journal.ink(on: .blue))
        .tint(journal.ink(on: .blue))
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Capsule().fill(journal.sticker(.blue)))
        .overlay(Capsule().strokeBorder(journal.stickerBorder, lineWidth: journal.stickers ? 2.5 : 0))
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
        .foregroundStyle(journal.ink(on: .sage))
        .tint(journal.ink(on: .sage))
        .frame(width: 30, height: 30)
        .background(Circle().fill(journal.sticker(.sage)))
        .overlay(Circle().strokeBorder(journal.stickerBorder, lineWidth: journal.stickers ? 2.5 : 0))
        .rotationEffect(.degrees(journal.stickers ? -6 : 0))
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
    /// Phrases taken back from the date parser: they stay in the title as typed.
    @State private var ignored: [String] = []
    @State private var drafting: Task<Void, Never>?
    @State private var drafts: [TaskDraft]?
    @State private var draftError: String?
    @Environment(\.journal) private var journal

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
        VStack(spacing: 8) {
            if drafting != nil || drafts != nil || draftError != nil {
                DraftCard(
                    model: model, drafts: drafts, error: draftError,
                    remove: { index in
                        drafts?.remove(at: index)
                        if drafts?.isEmpty == true { closeDrafts() }
                    },
                    add: { if let drafts { add(drafts) } },
                    close: closeDrafts
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            // The date parser reads one task; once AI is reading the text as several, its marks mislead.
            bar(drafting != nil || drafts != nil || draftError != nil ? nil : parsed)
        }
        .animation(.snappy(duration: 0.25), value: drafts != nil || drafting != nil || draftError != nil)
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .onChange(of: text) {
            // A draft read from other words would be a surprise.
            if drafting != nil || drafts != nil || draftError != nil { closeDrafts() }
            if text.isEmpty { ignored = [] }
        }
    }

    private func bar(_ parsed: TaskDraft?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .fontWeight(.bold)
                .foregroundStyle(journal.inkBlue)
                .frame(width: 20)
            // Drawn by hand: macOS ignores colour on a text field's placeholder, and the system grey can
            // be unreadable on a theme's paper.
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(journal.muted)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
                TaskField(
                    text: $text,
                    marks: parsed?.spans.map(\.range) ?? [],
                    font: journal.bodyFont,
                    textColor: NSColor(journal.ink),
                    markColor: NSColor(journal.inkBlue).withAlphaComponent(0.24),
                    focusRequest: model.focusAddTask,
                    onSubmit: submit,
                    onCancel: closeDrafts
                )
                .testID("add-task-field", value: text)
            }
            if let parsed { chips(parsed) }
            if !text.isEmpty { dueMenu }
            if model.canDraftWithAI, !text.isEmpty { aiButton }
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .dashedSpot(cornerRadius: 23)
    }

    /// What the title will turn into, shown while typing so a recognised date is no surprise.
    private var parsed: TaskDraft? {
        let store = model.store
        guard store.settings.recognizeDates, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let result = DateParser(now: store.now(), calendar: store.calendar).parse(text, ignoring: ignored)
        return result.hasDetails ? result : nil
    }

    private struct Chip {
        let id: String
        let text: String
        let symbol: String
        /// The typed words behind it, which its ✕ hands back to the title.
        let phrases: [String]
    }

    private func chipItems(_ parsed: TaskDraft) -> [Chip] {
        func phrases(_ fields: Set<TaskDraft.Span.Field>) -> [String] {
            parsed.spans.filter { fields.contains($0.field) }.map(\.text)
        }
        let today = model.currentDay
        var items: [Chip] = []
        if let reminder = parsed.reminderAt {
            items.append(Chip(id: "reminder", text: DateText.reminder(reminder, today: today), symbol: "bell", phrases: phrases([.day, .time])))
        } else if dueDay == nil, let day = parsed.dueDay, !phrases([.day]).isEmpty {
            items.append(Chip(id: "day", text: DateText.day(day, today: today), symbol: "calendar", phrases: phrases([.day])))
        }
        if let rule = parsed.recurrence {
            items.append(Chip(id: "repeat", text: DateText.recurrence(rule), symbol: "repeat", phrases: phrases([.recurrence])))
        }
        for span in parsed.spans where span.field == .category {
            let name = String(span.text.dropFirst())
            items.append(Chip(id: "tag-\(name)", text: TaskCategory.displayName(name), symbol: "tag", phrases: [span.text]))
        }
        return items
    }

    private func chips(_ parsed: TaskDraft) -> some View {
        HStack(spacing: 6) {
            ForEach(chipItems(parsed), id: \.id) { chip in
                Button {
                    ignored += chip.phrases
                } label: {
                    HStack(spacing: 5) {
                        Label(chip.text, systemImage: chip.symbol)
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .opacity(0.55)
                    }
                    .font(journal.small)
                    .lineLimit(1)
                    .foregroundStyle(journal.ink(on: .blue))
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule(style: .circular).fill(journal.sticker(.blue)))
                    .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(PressableStyle())
                .help(L("Keep “%@” as text", chip.phrases.joined(separator: " ")))
                .testID("chip-\(chip.id)")
            }
        }
        .fixedSize()
        .testID("add-task-chips")
    }

    private var aiButton: some View {
        Button(action: draft) {
            Group {
                if drafting != nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "sparkles").fontWeight(.semibold)
                }
            }
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(journal.inkBlue)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(drafting != nil)
        .help(L("Turn into tasks with AI (⌘↩)"))
        .testID("add-task-ai")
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
        if let drafts, !drafts.isEmpty { return add(drafts) }
        guard let id = model.store.addTask(title: text, to: container, dueDay: dueDay, ignoring: ignored) else { return }
        clear()
        model.revealTask = id
        if model.store.settings.openDetailOnCreate {
            model.selectedTasks = [id]
        }
    }

    private func add(_ drafts: [TaskDraft]) {
        let ids = model.store.addTasks(drafts, to: container)
        closeDrafts()
        clear()
        model.revealTask = ids.first
    }

    private func clear() {
        text = ""
        dueDay = nil
        ignored = []
    }

    private func draft() {
        let source = text
        closeDrafts()
        drafting = Task {
            do {
                let result = try await model.draftTasks(from: source)
                guard !Task.isCancelled else { return }
                if result.isEmpty { draftError = L("Found nothing to add.") } else { drafts = result }
            } catch {
                guard !Task.isCancelled else { return }
                draftError = error.localizedDescription
            }
            drafting = nil
        }
    }

    private func closeDrafts() {
        drafting?.cancel()
        drafting = nil
        drafts = nil
        draftError = nil
    }
}

/// What AI made of a text, to look over before anything is added.
private struct DraftCard: View {
    @Bindable var model: AppModel
    let drafts: [TaskDraft]?
    let error: String?
    let remove: (Int) -> Void
    let add: () -> Void
    let close: () -> Void
    @Environment(\.journal) private var journal

    private var heading: String {
        if let drafts { return L("%d tasks from your text", drafts.count) }
        if error != nil { return L("Couldn’t turn this into tasks") }
        return L("Reading your text…")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if drafts == nil, error == nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "sparkles").foregroundStyle(journal.inkBlue)
                }
                Text(heading).font(journal.title(15)).foregroundStyle(journal.ink)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(journal.muted)
                    .help(L("Close"))
                    .testID("task-drafts-close")
            }
            if let error {
                Text(error).font(journal.small).foregroundStyle(journal.alert).textSelection(.enabled)
            }
            if let drafts {
                ViewThatFits(in: .vertical) {
                    rows(drafts)
                    ScrollView { rows(drafts) }
                }
                .frame(maxHeight: 280)
                HStack(spacing: 10) {
                    Spacer()
                    Button(L("Cancel"), action: close)
                    Button(action: add) {
                        Text(L("Add %d tasks", drafts.count)).fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(journal.inkBlue)
                    .testID("task-drafts-add")
                }
            }
        }
        .padding(14)
        .labelSticker(cornerRadius: 18)
        .testID("task-drafts")
    }

    private func rows(_ drafts: [TaskDraft]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(drafts.enumerated()), id: \.offset) { index, draft in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle()
                        .strokeBorder(journal.muted, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2]))
                        .frame(width: 14, height: 14)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(draft.title).fontWeight(.medium).foregroundStyle(journal.ink)
                        facts(draft)
                    }
                    Spacer(minLength: 6)
                    if draft.isImportant {
                        Image(systemName: "star.fill").foregroundStyle(journal.sticker(.coral))
                    }
                    Button { remove(index) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .foregroundStyle(journal.muted)
                        .help(L("Remove"))
                        .testID("draft-remove-\(index)")
                }
            }
        }
        .font(journal.body)
    }

    private func facts(_ draft: TaskDraft) -> some View {
        let today = model.currentDay
        return HStack(spacing: 8) {
            if let list = draft.listID.flatMap({ model.store.state.lists[$0] }) {
                HStack(spacing: 4) {
                    StickerShape(kind: list.sticker.shape).fill(journal.sticker(list.sticker.color)).frame(width: 9, height: 9)
                    Text(model.displayTitle(list))
                }
            }
            if let reminder = draft.reminderAt {
                Label(DateText.reminder(reminder, today: today), systemImage: "bell")
            } else if let day = draft.dueDay {
                Label(DateText.day(day, today: today), systemImage: "calendar")
            }
            if let rule = draft.recurrence {
                Label(DateText.recurrence(rule), systemImage: "repeat")
            }
            if !draft.steps.isEmpty {
                Label(draft.steps.joined(separator: L(", ")), systemImage: "checklist")
            }
            ForEach(draft.categories, id: \.self) { Label(TaskCategory.displayName($0), systemImage: "tag") }
            if !draft.note.isEmpty {
                Label(draft.note, systemImage: "note.text")
            }
        }
        .font(journal.small)
        .foregroundStyle(journal.muted)
        .lineLimit(1)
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
