import SwiftUI
import TodoCore

private let dragTaskPrefix = "todo-task:"
private let dragListPrefix = "todo-list:"

func dragPayload(tasks ids: [ID]) -> String { dragTaskPrefix + ids.joined(separator: ",") }

struct SidebarView: View {
    @Bindable var model: AppModel
    @FocusState private var searchFocused: Bool
    /// The row tasks are being dragged over, marked so it is clear where they will land.
    @State private var dropTarget: Container?
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }
    private var queries: Queries { model.queries }

    private var selection: Binding<Container?> {
        Binding(get: { model.selection }, set: { if let value = $0 { model.selection = value } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Index"))
                .font(journal.title(19))
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .labelSticker(cornerRadius: 13)
                .rotationEffect(.degrees(journal.stickers ? -3 : 0))
                .padding(.leading, 18)
                .padding(.bottom, 12)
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
            if case .some(let group) = model.newListGroup {
                NewListCard(model: model, group: group)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            } else {
                footer
            }
        }
        .padding(.top, 34)  // Clears the traffic lights.
        .onChange(of: model.focusSearch) { searchFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(journal.muted)
            TextField(L("Search"), text: $model.search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .testID("search-field")
                .onExitCommand { model.search = "" }
            if !model.search.isEmpty {
                Button { model.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(journal.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Capsule(style: .circular).fill(journal.card))
        .overlay(Capsule(style: .circular).strokeBorder(searchFocused ? journal.inkBlue : journal.muted, lineWidth: searchFocused ? 1.6 : 1.2))
        .animation(.easeOut(duration: 0.15), value: searchFocused)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var smartRows: some View {
        smartRow(.myDay, "sun.max", .butter)
        smartRow(.important, "star", .pink)
        smartRow(.planned, "calendar", .blue)
        smartRow(.all, "infinity", .coral)
        smartRow(.completed, "checkmark", .sage)
    }

    @ViewBuilder private func smartRow(_ container: Container, _ icon: String, _ color: Sticker.Color) -> some View {
        if queries.isVisible(container) {
            SidebarRow(title: model.title(of: container), count: queries.count(container), isSelected: isCurrent(container)) {
                IconSticker(symbol: icon, color: color, size: 22, tilt: stickerTilt(icon, range: 5))
            }
                .tag(container)
                .testID("sidebar-\(container.smartKey ?? "")")
                .selectsOnClick { model.open(container) }
                .listRowBackground(rowBackground(container))
                .dropDestination(for: String.self) { payload, _ in
                    dropTasks(payload, on: container)
                } isTargeted: { targeted(container, $0) }
        }
    }

    /// Drawn here rather than by the table, so that the current list stays marked while keyboard
    /// focus is in another pane, where the system fades or drops its own highlight.
    @ViewBuilder private func rowBackground(_ container: Container) -> some View {
        Color.clear
            .labelSticker(isCurrent(container), cornerRadius: 10)
            .rotationEffect(.degrees(isCurrent(container) && journal.stickers ? -0.8 : 0))
            .overlay {
                if dropTarget == container {
                    RoundedRectangle(cornerRadius: 10, style: .circular)
                        .strokeBorder(journal.inkBlue, style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 1)
    }

    private func targeted(_ container: Container, _ isTargeted: Bool) {
        if isTargeted {
            dropTarget = container
        } else if dropTarget == container {
            dropTarget = nil
        }
    }

    private func isCurrent(_ container: Container) -> Bool {
        model.selection == container && !model.isSearching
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
                RenameField(initial: list.title) { title in
                    if let title { store.renameList(list.id, to: title) }
                    model.renamingList = nil
                }
            } else {
                SidebarRow(title: model.displayTitle(list), count: queries.count(container), isSelected: isCurrent(container)) {
                    StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 18,
                                tilt: stickerTilt(list.id))
                        .frame(width: 22)
                }
                .contextMenu { listMenu(list) }
                .selectsOnClick { model.open(container) }
            }
        }
        .tag(container)
        .listRowBackground(rowBackground(container))
        .testID("sidebar-list-\(list.title)")
        .dropDestination(for: String.self) { payload, _ in
            dropTasks(payload, on: container)
        } isTargeted: { targeted(container, $0) }
        .draggable(dragListPrefix + list.id)
    }

    @ViewBuilder private func listMenu(_ list: TaskList) -> some View {
        Menu(L("Sticker")) {
            ForEach(Sticker.Shape.allCases, id: \.self) { shape in
                Toggle(L(shape.rawValue.capitalized), isOn: Binding(
                    get: { list.sticker.shape == shape },
                    set: { _ in store.setSticker(Sticker(shape, list.sticker.color), list: list.id) }
                ))
            }
            Divider()
            ForEach(Sticker.Color.allCases, id: \.self) { color in
                Toggle(L(color.rawValue.capitalized), isOn: Binding(
                    get: { list.sticker.color == color },
                    set: { _ in store.setSticker(Sticker(list.sticker.shape, color), list: list.id) }
                ))
            }
        }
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
                    RenameField(initial: group.name) { name in
                        if let name { store.renameGroup(group.id, to: name) }
                        model.renamingGroup = nil
                    }
                } else {
                    Label {
                        Text(group.name).font(journal.title(15))
                    } icon: {
                        Image(systemName: "folder").foregroundStyle(journal.muted)
                    }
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
        HStack(spacing: 8) {
            Button { model.newList() } label: {
                Label(L("New list"), systemImage: "plus")
                    .foregroundStyle(journal.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .dashedSpot(cornerRadius: 16, fill: false)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .testID("new-list")
            Spacer(minLength: 0)
            Button { model.showRecap = true } label: {
                Image(systemName: "receipt")
                    .foregroundStyle(journal.muted)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Recap: what was done, as a receipt to print (⌘⇧P)"))
            .testID("sidebar-recap")
            Button { model.newGroup() } label: {
                Image(systemName: "folder.badge.plus")
                    .foregroundStyle(journal.muted)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("New group"))
            .testID("new-group")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

private extension View {
    /// Selection normally arrives through the List. A simultaneous tap sets the same value, so a click
    /// still selects when the table does not report it, and the two cannot disagree.
    func selectsOnClick(_ select: @escaping () -> Void) -> some View {
        simultaneousGesture(TapGesture().onEnded(select))
    }
}

private struct SidebarRow<Icon: View>: View {
    let title: String
    let count: Int
    let isSelected: Bool
    @ViewBuilder let icon: Icon
    @State private var hovering = false
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 10) {
            icon
            Text(title)
                .fontWeight(isSelected ? .semibold : .regular)
                .lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)")
                    .font(journal.title(15))
                    .monospacedDigit()
                    .foregroundStyle(journal.muted)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: count)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .background {
            if hovering && !isSelected {
                RoundedRectangle(cornerRadius: 10)
                    .fill(journal.card.opacity(0.6))
                    .padding(.horizontal, -6)
                    .padding(.vertical, -2)
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// The new list, made like a sticker: name it, pick a colour and a shape, stick it on.
private struct NewListCard: View {
    @Bindable var model: AppModel
    let group: ID?
    @State private var name = ""
    @State private var color: Sticker.Color
    @State private var shape = Sticker.Shape.star
    @FocusState private var focused: Bool
    @Environment(\.journal) private var journal

    init(model: AppModel, group: ID?) {
        self.model = model
        self.group = group
        let colors = Sticker.Color.allCases
        _color = State(initialValue: colors[model.store.state.lists.count % colors.count])
    }

    private var canCreate: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("New list")).font(journal.title(17))
            HStack(spacing: 10) {
                StickerView(shape: shape, color: journal.sticker(color), size: 24, tilt: -8)
                TextField(L("List name"), text: $name)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .testID("new-list-name")
                    .onSubmit(create)
                    .onExitCommand(perform: cancel)
            }
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) { Rectangle().fill(journal.ink).frame(height: 1.2) }
            HStack {
                ForEach(Sticker.Color.allCases, id: \.self) { option in
                    Button { color = option } label: {
                        Circle()
                            .fill(journal.sticker(option))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(journal.stickerBorder, lineWidth: 2))
                            .padding(3)
                            .overlay(Circle().strokeBorder(option == color ? journal.ink : .clear, lineWidth: 1.5))
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L(option.rawValue.capitalized))
                    .accessibilityAddTraits(option == color ? .isSelected : [])
                }
            }
            HStack {
                ForEach(Sticker.Shape.allCases, id: \.self) { option in
                    Button { shape = option } label: {
                        StickerShape(kind: option)
                            .fill(option == shape ? journal.sticker(color) : .clear)
                            .overlay(StickerShape(kind: option).stroke(option == shape ? journal.ink : journal.muted, lineWidth: 1.2))
                            .frame(width: 18, height: 18)
                            .padding(5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(option == shape ? journal.ink : .clear, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                            )
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L(option.rawValue.capitalized))
                    .accessibilityAddTraits(option == shape ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L("Cancel"), action: cancel)
                    .buttonStyle(.plain)
                    .foregroundStyle(journal.muted)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .dashedSpot(cornerRadius: 14, fill: false)
                Button(action: create) {
                    Label(L("Stick it"), systemImage: "checkmark")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .foregroundStyle(canCreate ? journal.ink(on: color) : journal.muted)
                        .background(Capsule().fill(canCreate ? journal.sticker(color) : journal.muted.opacity(0.2)))
                        .overlay(Capsule().strokeBorder(journal.stickerBorder, lineWidth: canCreate ? 2 : 0))
                }
                .buttonStyle(.plain)
                .disabled(!canCreate)
                .testID("new-list-create")
            }
        }
        .padding(12)
        .labelSticker(cornerRadius: 14)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func create() {
        model.createList(title: name, sticker: Sticker(shape, color))
    }

    private func cancel() {
        model.newListGroup = nil
    }
}

/// Inline rename: Return commits, Escape cancels, and clicking away commits.
private struct RenameField: View {
    let onFinish: (String?) -> Void
    @State private var text: String
    @State private var finished = false
    @FocusState private var focused: Bool

    init(initial: String, onFinish: @escaping (String?) -> Void) {
        self.onFinish = onFinish
        _text = State(initialValue: initial)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "pencil").frame(width: 22)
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
