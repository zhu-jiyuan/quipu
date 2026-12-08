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
            SidebarRow(title: model.title(of: container), count: queries.count(container), isSelected: isCurrent(container), tint: color) {
                IconSticker(symbol: icon, color: color, size: 22, tilt: stickerTilt(icon, range: 5))
            }
                .tag(container)
                .testID("sidebar-\(container.smartKey ?? "")")
                .selectsOnClick { model.open(container) }
                .listRowBackground(rowBackground(container, color: color))
                .dropDestination(for: String.self) { payload, _ in
                    dropTasks(payload, on: container)
                } isTargeted: { targeted(container, $0) }
        }
    }

    /// Where a group's rail runs, under its folder sticker, from the row's leading edge.
    private static let railX: CGFloat = 36

    /// Drawn here rather than by the table, so that the current list stays marked while keyboard
    /// focus is in another pane, where the system fades or drops its own highlight. A list in a group
    /// carries the group's rail on its left.
    @ViewBuilder private func rowBackground(_ container: Container, color: Sticker.Color, rail: Sticker.Color? = nil) -> some View {
        ZStack(alignment: .leading) {
            if let rail { Rail(color: rail, x: Self.railX) }
            Color.clear
                .background {
                    if isCurrent(container) { WashiTape(color: color) }
                }
                .overlay {
                    if dropTarget == container {
                        RoundedRectangle(cornerRadius: 10, style: .circular)
                            .strokeBorder(journal.inkBlue, style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                    }
                }
                .padding(.leading, rail == nil ? 0 : Self.railX + 6)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
        }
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

    @ViewBuilder private func listRow(_ list: TaskList, in group: ListGroup? = nil) -> some View {
        let container = Container.list(list.id)
        Group {
            if model.renamingList == list.id {
                RenameField(initial: list.title) { title in
                    if let title { store.renameList(list.id, to: title) }
                    model.renamingList = nil
                }
            } else {
                SidebarRow(title: model.displayTitle(list), count: queries.count(container), isSelected: isCurrent(container), tint: list.sticker.color) {
                    StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 18,
                                tilt: stickerTilt(list.id))
                        .frame(width: 22)
                }
                .contextMenu { listMenu(list) }
                .selectsOnClick { model.open(container) }
            }
        }
        .tag(container)
        .testID("sidebar-list-\(list.title)")
        .dropDestination(for: String.self) { payload, _ in
            dropTasks(payload, on: container)
        } isTargeted: { targeted(container, $0) }
        .draggable(dragListPrefix + list.id)
        // After `draggable`, which otherwise hides the row background from the List.
        .listRowBackground(rowBackground(container, color: list.sticker.color, rail: group?.color))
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
            let lists = store.state.lists(inGroup: group.id)
            if lists.isEmpty {
                EmptyGroupSpot(model: model, group: group)
                    .selectionDisabled()
                    .listRowBackground(Rail(color: group.color, x: Self.railX))
            } else {
                ForEach(lists) { listRow($0, in: group) }
                    .onMove { store.reorderLists(group: group.id, moving: $0, to: $1) }
            }
        } label: {
            GroupLabel(model: model, group: group)
                .contextMenu {
                    Button(L("Rename group")) { model.editingGroup = group.id }
                    Button(L("Colour and icon…")) { model.editingGroup = group.id }
                    Button(L("New list")) { model.newList(group: group.id) }
                    Divider()
                    Button(L("Ungroup lists")) { store.ungroup(group.id) }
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
            .popover(isPresented: $model.makingGroup, arrowEdge: .top) { NewGroupCard(model: model) }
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

/// The pointer over a row: a pencil-grey wash, lighter than the tape of the current row.
private struct HoverWash: View {
    @Environment(\.journal) private var journal

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(journal.ink.opacity(0.075))
            .padding(.horizontal, -6)
            .padding(.vertical, -2)
    }
}

private struct SidebarRow<Icon: View>: View {
    let title: String
    let count: Int
    let isSelected: Bool
    /// The row's sticker colour, which its tape takes when it is the current list.
    let tint: Sticker.Color
    @ViewBuilder let icon: Icon
    @State private var hovering = false
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 10) {
            icon
                .rotationEffect(.degrees(hovering ? 7 : 0))
                .scaleEffect(hovering ? 1.1 : 1)
            Text(title)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(isSelected ? journal.ink(on: tint) : journal.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)")
                    .font(journal.title(15))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? journal.ink(on: tint).opacity(0.7) : journal.muted)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: count)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .background {
            if hovering && !isSelected { HoverWash() }
        }
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
    }
}

/// A list in a group hangs from a rail in the group's colour, under its folder.
private struct Rail: View {
    let color: Sticker.Color
    let x: CGFloat
    @Environment(\.journal) private var journal

    var body: some View {
        Rectangle()
            .fill(journal.sticker(color))
            .frame(width: 3)
            .padding(.leading, x)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Moves dragged lists into a group; anything else dragged is not taken.
private func dropLists(_ payload: [String], into group: ID, store: TodoStore) -> Bool {
    let lists = payload.filter { $0.hasPrefix(dragListPrefix) }.map { String($0.dropFirst(dragListPrefix.count)) }
    lists.forEach { store.moveList($0, toGroup: group) }
    return !lists.isEmpty
}

/// A group's row. A click anywhere on it folds or unfolds the group, like its chevron; the pencil
/// that shows under the pointer, or the context menu, opens the card for its name, colour and icon.
/// Folded, the lists' colours peek out of the folder and the number is what is left to do in them.
/// A list dragged over it is taken in, and a folded group opens if the drag stays a moment.
private struct GroupLabel: View {
    @Bindable var model: AppModel
    let group: ListGroup
    @State private var hovering = false
    @State private var targeted = false
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }

    var body: some View {
        let lists = store.state.lists(inGroup: group.id)
        let left = group.isExpanded ? 0 : lists.reduce(0) { $0 + model.queries.count(.list($1.id)) }
        HStack(spacing: 8) {
            FolderSticker(
                color: group.color, icon: group.icon,
                sheets: group.isExpanded ? [] : lists.map(\.sticker.color),
                tilt: stickerTilt(group.id, range: 5)
            )
            .rotationEffect(.degrees(hovering ? 7 : 0))
            .scaleEffect(hovering ? 1.1 : 1)
            .popover(isPresented: Binding(
                get: { model.editingGroup == group.id },
                set: { if !$0, model.editingGroup == group.id { model.editingGroup = nil } }
            ), arrowEdge: .trailing) {
                GroupLookEditor(model: model, groupID: group.id)
            }
            Text(group.name)
                .font(journal.title(15))
                .lineLimit(1)
            Spacer(minLength: 4)
            if left > 0 {
                Text("\(left)")
                    .font(journal.title(15))
                    .monospacedDigit()
                    .foregroundStyle(journal.muted)
                    .testID("group-left-\(group.name)", value: "\(left)")
            }
            if hovering {
                Button { model.editingGroup = group.id } label: {
                    Image(systemName: "pencil")
                        .foregroundStyle(journal.muted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Colour and icon…"))
                .testID("group-edit-\(group.name)")
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        // Simultaneous, as on the list rows: the table takes a plain tap for itself.
        .simultaneousGesture(TapGesture().onEnded(toggle))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: L(group.isExpanded ? "Fold" : "Unfold"), toggle)
        .testID("group-\(group.name)")
        .background {
            // Reaches under the chevron too, since a click there does the same.
            if targeted {
                RoundedRectangle(cornerRadius: 10, style: .circular)
                    .strokeBorder(journal.inkBlue, style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                    .padding(.leading, -22)
                    .padding(.trailing, -6)
                    .padding(.vertical, -2)
            } else if hovering {
                HoverWash().padding(.leading, -16)
            }
        }
        .onHover { hovering = $0 }
        .dropDestination(for: String.self) { payload, _ in
            dropLists(payload, into: group.id, store: store)
        } isTargeted: { targeted = $0 }
        .task(id: targeted) {
            guard targeted, !group.isExpanded else { return }
            try? await Task.sleep(for: .milliseconds(600))
            if targeted { toggle() }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .animation(.easeOut(duration: 0.2), value: group.isExpanded)
    }

    private func toggle() {
        withAnimation(.snappy) { store.setGroupExpanded(group.id, !group.isExpanded) }
    }
}

/// What an empty group shows: a dashed spot that takes lists dragged onto it.
private struct EmptyGroupSpot: View {
    @Bindable var model: AppModel
    let group: ListGroup
    @State private var targeted = false
    @Environment(\.journal) private var journal

    var body: some View {
        Text(L("Drag lists here"))
            .font(.callout)
            .foregroundStyle(targeted ? journal.inkBlue : journal.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .circular)
                    .strokeBorder(targeted ? journal.inkBlue : journal.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1.3, dash: [4, 3]))
            )
            .padding(.vertical, 2)
            .dropDestination(for: String.self) { payload, _ in
                dropLists(payload, into: group.id, store: model.store)
            } isTargeted: { targeted = $0 }
            .testID("group-empty-\(group.name)")
    }
}

/// A group's name, colour and icon on a card, the same for a new group and an old one.
private struct GroupLookCard: View {
    let title: String
    @Binding var name: String
    @Binding var color: Sticker.Color
    @Binding var icon: ListGroup.Icon
    var note = ""
    let secondary: String
    let primary: String
    let onSecondary: () -> Void
    let onPrimary: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.journal) private var journal

    private var canFinish: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(journal.title(16))
            HStack(spacing: 12) {
                FolderSticker(color: color, icon: icon, size: 44, tilt: -6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Name")).font(.caption).foregroundStyle(journal.muted)
                    TextField(L("e.g. Projects"), text: $name)
                        .textFieldStyle(.plain)
                        .font(journal.title(15))
                        .focused($focused)
                        .testID("group-name")
                        .onSubmit { if canFinish { onPrimary() } }
                        .padding(.bottom, 3)
                        .overlay(alignment: .bottom) { Rectangle().fill(journal.ink).frame(height: 1.2) }
                }
            }
            Text(L("Colour")).font(.caption).foregroundStyle(journal.muted)
            HStack {
                ForEach(Sticker.Color.allCases, id: \.self) { option in
                    Button { color = option } label: {
                        Circle()
                            .fill(journal.sticker(option))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(journal.stickerBorder, lineWidth: 2))
                            .padding(4)
                            .overlay(Circle().strokeBorder(option == color ? journal.ink : .clear, lineWidth: 1.5))
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L(option.rawValue.capitalized))
                    .accessibilityAddTraits(option == color ? .isSelected : [])
                    .testID("group-colour-\(option.rawValue)")
                }
            }
            Text(L("Icon")).font(.caption).foregroundStyle(journal.muted)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
                ForEach(ListGroup.Icon.allCases, id: \.self) { option in
                    Button { icon = option } label: {
                        Image(systemName: option.symbol ?? "folder")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(option == icon ? journal.ink(on: color) : journal.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 8).fill(option == icon ? journal.sticker(color) : .clear))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(option == icon ? journal.ink : .clear, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(option.label)
                    .accessibilityAddTraits(option == icon ? .isSelected : [])
                    .testID("group-icon-\(option.rawValue)")
                }
            }
            HStack(spacing: 8) {
                Text(note).font(.caption).foregroundStyle(journal.muted)
                Spacer()
                Button(secondary, action: onSecondary)
                    .buttonStyle(.plain)
                    .foregroundStyle(journal.muted)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .dashedSpot(cornerRadius: 14, fill: false)
                    .testID("group-secondary")
                Button(action: onPrimary) {
                    Text(primary)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .foregroundStyle(canFinish ? journal.ink(on: color) : journal.muted)
                        .background(Capsule().fill(canFinish ? journal.sticker(color) : journal.muted.opacity(0.2)))
                        .overlay(Capsule().strokeBorder(journal.stickerBorder, lineWidth: canFinish ? 2 : 0))
                }
                .buttonStyle(.plain)
                .disabled(!canFinish)
                .testID("group-primary")
            }
        }
        .padding(14)
        .frame(width: 300)
        .onExitCommand(perform: onSecondary)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

/// Picks show in the sidebar at once; Revert puts the group back as it was when the card opened. The
/// name is kept when the card closes, however it closes, unless it was left empty.
private struct GroupLookEditor: View {
    @Bindable var model: AppModel
    let groupID: ID
    /// State, so it is taken once when the card opens and not again each time the sidebar redraws.
    @State private var original: ListGroup?
    @State private var name: String

    init(model: AppModel, groupID: ID) {
        self.model = model
        self.groupID = groupID
        let group = model.store.state.groups[groupID]
        _original = State(initialValue: group)
        _name = State(initialValue: group?.name ?? "")
    }

    var body: some View {
        let store = model.store
        let group = store.state.groups[groupID]
        let color = group?.color ?? .blue
        let icon = group?.icon ?? .folder
        GroupLookCard(
            title: L("Group"),
            name: $name,
            color: Binding(get: { color }, set: { store.setGroupLook(groupID, color: $0, icon: icon) }),
            icon: Binding(get: { icon }, set: { store.setGroupLook(groupID, color: color, icon: $0) }),
            note: L("Changes show at once"),
            secondary: L("Revert"),
            primary: L("Done"),
            onSecondary: revert,
            onPrimary: { model.editingGroup = nil }
        )
        .onDisappear { store.renameGroup(groupID, to: name) }
    }

    private func revert() {
        if let original {
            model.store.setGroupLook(groupID, color: original.color, icon: original.icon)
            name = original.name
        }
        model.editingGroup = nil
    }
}

/// Nothing is made until Stick it, so cancelling leaves nothing behind to undo.
private struct NewGroupCard: View {
    @Bindable var model: AppModel
    @State private var name = ""
    @State private var color: Sticker.Color
    @State private var icon = ListGroup.Icon.folder

    init(model: AppModel) {
        self.model = model
        let colors = Sticker.Color.allCases
        _color = State(initialValue: colors[model.store.state.groups.count % colors.count])
    }

    var body: some View {
        GroupLookCard(
            title: L("New group"),
            name: $name, color: $color, icon: $icon,
            secondary: L("Cancel"),
            primary: L("Stick it"),
            onSecondary: { model.makingGroup = false },
            onPrimary: {
                model.store.createGroup(name: name.trimmingCharacters(in: .whitespaces), color: color, icon: icon)
                model.makingGroup = false
            }
        )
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
