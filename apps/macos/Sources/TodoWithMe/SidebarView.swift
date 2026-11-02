import SwiftUI
import TodoCore

private let dragTaskPrefix = "todo-task:"
private let dragListPrefix = "todo-list:"

func dragPayload(tasks ids: [ID]) -> String { dragTaskPrefix + ids.joined(separator: ",") }

struct SidebarView: View {
    @Bindable var model: AppModel
    @FocusState private var searchFocused: Bool

    private var store: TodoStore { model.store }
    private var queries: Queries { model.queries }

    private var selection: Binding<Container?> {
        Binding(get: { model.selection }, set: { if let value = $0 { model.selection = value } })
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            List(selection: selection) {
                Section { smartRows }
                Section {
                    if let inbox = store.state.inbox { listRow(inbox) }
                    ForEach(store.state.lists(inGroup: nil)) { listRow($0) }
                        .onMove { store.reorderLists(group: nil, moving: $0, to: $1) }
                    ForEach(store.state.sortedGroups) { groupRow($0) }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background(HidesListSelectionHighlight())
            footer
        }
        .padding(.top, 30)  // Clears the traffic lights.
        .background(VisualEffectBackground().ignoresSafeArea())
        .onChange(of: model.focusSearch) { searchFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("Search"), text: $model.search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .testID("search-field")
                .onExitCommand { model.search = "" }
            if !model.search.isEmpty {
                Button { model.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var smartRows: some View {
        smartRow(.myDay, "sun.max", .gray)
        smartRow(.important, "star", .pink)
        smartRow(.planned, "calendar", .teal)
        smartRow(.all, "infinity", .purple)
        smartRow(.completed, "checkmark.circle", .green)
    }

    @ViewBuilder private func smartRow(_ container: Container, _ icon: String, _ tint: Color) -> some View {
        if queries.isVisible(container) {
            SidebarRow(icon: icon, tint: tint, title: model.title(of: container), count: queries.count(container))
                .tag(container)
                .testID("sidebar-\(container.smartKey ?? "")")
                .selectsOnClick { model.open(container) }
                .listRowBackground(rowBackground(container))
                .dropDestination(for: String.self) { payload, _ in
                    dropTasks(payload, on: container)
                }
        }
    }

    /// Drawn here rather than by the table, so that the current list stays marked while keyboard
    /// focus is in another pane, where the system fades or drops its own highlight.
    @ViewBuilder private func rowBackground(_ container: Container) -> some View {
        if model.selection == container, !model.isSearching {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.11))
                .padding(.horizontal, 8)
        } else {
            Color.clear
        }
    }

    /// Dropping on a smart list applies what that list means rather than moving the task.
    private func dropTasks(_ payload: [String], on container: Container) -> Bool {
        let ids = taskIDs(in: payload)
        guard !ids.isEmpty else { return false }
        switch container {
        case .myDay:
            let missing = ids.filter { store.state.tasks[$0].map { !queries.isInMyDay($0) } ?? false }
            store.toggleMyDay(missing)
        case .important:
            store.toggleImportant(ids.filter { store.state.tasks[$0]?.isImportant == false })
        case .planned:
            store.setDueDay(model.currentDay, tasks: ids.filter { store.state.tasks[$0]?.dueDay == nil })
        case .completed:
            model.toggleCompleted(ids.filter { store.state.tasks[$0]?.isCompleted == false })
        case .all:
            return false
        case .list(let id):
            store.moveTasks(ids, toList: id)
        }
        return true
    }

    private func taskIDs(in payload: [String]) -> [ID] {
        payload.flatMap { item -> [ID] in
            guard item.hasPrefix(dragTaskPrefix) else { return [] }
            return item.dropFirst(dragTaskPrefix.count).split(separator: ",").map(String.init)
        }
    }

    @ViewBuilder private func listRow(_ list: TaskList) -> some View {
        let container = Container.list(list.id)
        Group {
            if model.renamingList == list.id {
                RenameField(icon: "list.bullet", initial: list.title) { title in
                    if let title { store.renameList(list.id, to: title) }
                    model.renamingList = nil
                }
            } else {
                SidebarRow(
                    icon: list.isInbox ? "house" : "list.bullet",
                    tint: AppTheme.named(list.theme).accent,
                    title: model.displayTitle(list),
                    count: queries.count(container)
                )
                .contextMenu { listMenu(list) }
                .selectsOnClick { model.open(container) }
            }
        }
        .tag(container)
        .listRowBackground(rowBackground(container))
        .testID("sidebar-list-\(list.title)")
        .dropDestination(for: String.self) { payload, _ in
            dropTasks(payload, on: container)
        }
        .draggable(dragListPrefix + list.id)
    }

    @ViewBuilder private func listMenu(_ list: TaskList) -> some View {
        if !list.isInbox {
            Button(L("Rename list")) { model.renamingList = list.id }
            Menu(L("Move list to...")) {
                ForEach(store.state.sortedGroups) { group in
                    Button(group.name) { store.moveList(list.id, toGroup: group.id) }
                        .disabled(list.groupID == group.id)
                }
                if list.groupID != nil {
                    Divider()
                    Button(L("Remove from group")) { store.moveList(list.id, toGroup: nil) }
                }
            }
        }
        Button(L("Duplicate list")) {
            if let copy = store.duplicateList(list.id, copySuffix: L("copy")) {
                model.selection = .list(copy)
            }
        }
        if !list.isInbox {
            Divider()
            Button(L("Delete list"), role: .destructive) { model.deleteList(list.id) }
        }
    }

    @ViewBuilder private func groupRow(_ group: ListGroup) -> some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { store.state.groups[group.id]?.isExpanded ?? true },
                set: { store.setGroupExpanded(group.id, $0) }
            )
        ) {
            ForEach(store.state.lists(inGroup: group.id)) { listRow($0) }
                .onMove { store.reorderLists(group: group.id, moving: $0, to: $1) }
        } label: {
            Group {
                if model.renamingGroup == group.id {
                    RenameField(icon: "folder", initial: group.name) { name in
                        if let name { store.renameGroup(group.id, to: name) }
                        model.renamingGroup = nil
                    }
                } else {
                    Label(group.name, systemImage: "folder")
                        .contextMenu {
                            Button(L("Rename group")) { model.renamingGroup = group.id }
                            Button(L("New list")) { model.newList(group: group.id) }
                            Divider()
                            Button(L("Ungroup lists")) { store.ungroup(group.id) }
                        }
                }
            }
            .dropDestination(for: String.self) { payload, _ in
                let lists = payload.filter { $0.hasPrefix(dragListPrefix) }.map { String($0.dropFirst(dragListPrefix.count)) }
                lists.forEach { store.moveList($0, toGroup: group.id) }
                return !lists.isEmpty
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button { model.newList() } label: {
                Label(L("New list"), systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .testID("new-list")
            Button { model.newGroup() } label: {
                Image(systemName: "folder.badge.plus")
            }
            .buttonStyle(.plain)
            .help(L("New group"))
            .testID("new-group")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private extension View {
    /// Selection normally arrives through the List. A simultaneous tap sets the same value, so a click
    /// still selects when the table does not report it, and the two cannot disagree.
    func selectsOnClick(_ select: @escaping () -> Void) -> some View {
        simultaneousGesture(TapGesture().onEnded(select))
    }
}

private struct SidebarRow: View {
    let icon: String
    let tint: Color
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .frame(width: 18)
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .contentShape(Rectangle())
    }
}

/// Inline rename: Return commits, Escape cancels, and clicking away commits.
private struct RenameField: View {
    let icon: String
    let onFinish: (String?) -> Void
    @State private var text: String
    @State private var finished = false
    @FocusState private var focused: Bool

    init(icon: String, initial: String, onFinish: @escaping (String?) -> Void) {
        self.icon = icon
        self.onFinish = onFinish
        _text = State(initialValue: initial)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 18)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .testID("rename-field")
                .onSubmit { finish(text) }
                .onExitCommand { finish(nil) }
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { finish(text) }
                }
        }
        .onAppear {
            DispatchQueue.main.async { focused = true }
        }
    }

    private func finish(_ value: String?) {
        guard !finished else { return }
        finished = true
        onFinish(value)
    }
}
