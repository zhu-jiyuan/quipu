import SwiftUI
import UniformTypeIdentifiers
import TodoCore

enum SidebarDraft: Hashable {
    case list(group: ID?)
    case group
}

struct SidebarSpot {
    var key: String
    var testID: String
    var title: String
    var count: Int
    var isCurrent: Bool
    var isTarget: Bool
    var hint: String?
    var lineBefore = false
    var lineAfter = false
    var drop: (Dragged, RowZone) -> SidebarDrop?
    var open: () -> Void
}

struct SidebarView: View {
    @Bindable var model: AppModel
    @FocusState private var searchFocused: Bool
    @FocusState private var rowsFocused: Bool
    @Environment(\.journal) var journal

    var store: TodoStore { model.store }
    var queries: Queries { model.queries }

    private static let trafficLightsHeight: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchField
            ScrollViewReader { proxy in
                ScrollView {
                    rows.padding(.horizontal, 14).padding(.vertical, 4)
                }
                .scrollIndicators(.automatic)
                .contextMenu { blankMenu }
                .focusable()
                .focused($rowsFocused)
                .focusEffectDisabled()
                .onKeyPress(.upArrow) { step(-1) }
                .onKeyPress(.downArrow) { step(1) }
                .onChange(of: model.drafting) { _, draft in
                    guard draft != nil else { return }
                    DispatchQueue.main.async { withAnimation { proxy.scrollTo(DraftRow.id) } }
                }
            }
            newListBar
        }
        .padding(.top, Self.trafficLightsHeight)
        .onChange(of: model.focusSearch) { searchFocused = true }
    }

    private var newListBar: some View {
        Group {
            if model.drafting == .list(group: nil) {
                DraftRow(model: model, draft: .list(group: nil))
            } else {
                NewListRow(model: model, group: nil)
            }
        }
        .frame(height: AddTaskBar.height)
        .padding(.horizontal, 14)
        .padding(.bottom, AddTaskBar.bottomPadding)
    }

    @ViewBuilder private var rows: some View {
        if journal.theme.sidebar == .grid { grid } else { list }
    }

    private var list: some View {
        let order = store.state.sidebarItems
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(SmartList.all.filter { queries.isVisible($0.container) }, id: \.container) { smart in
                Row(model: model, spot: spot(smart.container), tint: smart.color) {
                    IconSticker(symbol: smart.icon, color: smart.color, size: 22, tilt: stickerTilt(smart.icon, range: 5))
                } actions: {
                    smartMenu(smart.container)
                }
            }
            if let inbox = store.state.inbox { listRow(inbox, among: []) }
            Spacer().frame(height: 12)
            ForEach(order, id: \.self) { item in
                switch item {
                case .list(let id): if let list = store.state.lists[id] { listRow(list, among: order) }
                case .group(let id): if let group = store.state.groups[id] { groupBlock(group, among: order) }
                }
            }
            if model.drafting == .group {
                DraftRow(model: model, draft: .group)
            }
        }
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

    private func listRow(_ list: TaskList, in group: ListGroup? = nil, among order: [SidebarItem]) -> some View {
        Row(model: model, spot: spot(list, in: group, among: order), tint: list.sticker.color, inGroup: group != nil) {
            StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 18, tilt: stickerTilt(list.id))
                .frame(width: 22, height: 22)
        } actions: {
            listMenu(list)
        }
        .modifier(ListSpot(model: model, list: list))
    }

    func spot(_ container: Container) -> SidebarSpot {
        SidebarSpot(
            key: "\(container)", testID: "sidebar-\(container.smartKey ?? "")", title: model.title(of: container),
            count: queries.count(container), isCurrent: model.selection == container && !model.isSearching,
            isTarget: model.sidebarDrop == .ontoList(container),
            drop: { dragged, _ in
                if case .tasks = dragged, container != .all { return .ontoList(container) }
                return nil
            },
            open: {
                model.open(container)
                rowsFocused = true
            }
        )
    }

    func spot(_ list: TaskList, in group: ListGroup?, among order: [SidebarItem]) -> SidebarSpot {
        let index = order.firstIndex(of: .list(list.id))
        let insert = { (place: Int) in model.sidebarDrop == .insert(group: group?.id, index: place) }
        let stacked = model.sidebarDrop == .stack(onto: list.id)
        var spot = spot(.list(list.id))
        spot.testID = "sidebar-list-\(list.title)"
        spot.isTarget = spot.isTarget || stacked
        spot.hint = stacked ? group.map { L("Into “%@”", $0.name) } ?? L("Stack to make a group") : nil
        spot.lineBefore = index.map(insert) ?? false
        spot.lineAfter = index.map { $0 == order.count - 1 && insert(order.count) } ?? false
        spot.drop = { dragged, zone in
            switch dragged {
            case .tasks: return .ontoList(.list(list.id))
            case .list(let id):
                guard let index else { return nil }
                if zone == .middle, id != list.id { return .stack(onto: list.id) }
                return .insert(group: group?.id, index: zone == .above ? index : index + 1)
            case .group:
                guard let index, group == nil, zone != .middle else { return nil }
                return .insert(group: nil, index: zone == .above ? index : index + 1)
            }
        }
        return spot
    }

    func isInsert(before index: Int?) -> Bool {
        index.map { model.sidebarDrop == .insert(group: nil, index: $0) } ?? false
    }

    @ViewBuilder private func groupBlock(_ group: ListGroup, among order: [SidebarItem]) -> some View {
        let lists = store.state.lists(inGroup: group.id)
        let index = order.firstIndex(of: .group(group.id))
        VStack(alignment: .leading, spacing: 2) {
            GroupHeader(model: model, group: group, lists: lists, index: index) { groupMenu(group) }
            if group.isExpanded {
                let inside = lists.map { SidebarItem.list($0.id) }
                ForEach(lists) { listRow($0, in: group, among: inside) }
                if model.drafting == .list(group: group.id) {
                    DraftRow(model: model, draft: .list(group: group.id))
                } else if lists.isEmpty {
                    NewListRow(model: model, group: group)
                }
            }
        }
        .padding(5)
        .background(PaperStack(color: group.color, targeted: model.sidebarDrop == .intoGroup(group.id)))
        .padding(.vertical, 4)
        .padding(.trailing, 3)
        .overlay(alignment: .top) {
            if isInsert(before: index) { InsertionLine().offset(y: -2.5) }
        }
    }

    private func step(_ offset: Int) -> KeyPress.Result {
        var order = SmartList.all.map(\.container).filter(queries.isVisible)
        order += queries.sidebarOrderedLists()
            .filter { list in list.groupID.map { store.state.groups[$0]?.isExpanded == true } ?? true }
            .map { .list($0.id) }
        guard !order.isEmpty else { return .ignored }
        let next = order.firstIndex(of: model.selection).map { min(max($0 + offset, 0), order.count - 1) } ?? 0
        model.open(order[next])
        return .handled
    }

    @ViewBuilder func smartMenu(_ container: Container) -> some View {
        if container == .myDay {
            Button(L(model.showSuggestions ? "Hide suggestions" : "Show suggestions")) {
                model.open(.myDay)
                model.showSuggestions.toggle()
            }
        } else if let key = container.smartKey {
            Button(L("Hide from sidebar")) {
                if model.selection == container { model.open(.myDay) }
                store.settings.hiddenSmartLists.insert(key)
            }
        }
    }

    @ViewBuilder func listMenu(_ list: TaskList) -> some View {
        Button(L("Edit…")) { model.edit(.list(list.id)) }
        if !list.isInbox {
            Menu(L("Move list to...")) {
                ForEach(store.state.sortedGroups.filter { $0.id != list.groupID }) { group in
                    Button(group.name) { store.moveList(list.id, toGroup: group.id) }
                }
                if !store.state.sortedGroups.isEmpty { Divider() }
                Button(L("New group…")) { model.groupAlone(list.id) }
                if list.groupID != nil {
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
            Button(L("Put away in Memories")) { model.archiveList(list.id) }
            Divider()
            Button(L("Delete list"), role: .destructive) { model.deleteList(list.id) }
        }
    }

    @ViewBuilder func groupMenu(_ group: ListGroup) -> some View {
        Button(L("Edit…")) { model.edit(.group(group.id)) }
        Button(L("New list")) { model.newList(group: group.id) }
        Divider()
        Button(L("Ungroup lists")) { store.ungroup(group.id) }
    }

    @ViewBuilder private var blankMenu: some View {
        Button(L("New list")) { model.newList() }
        Button(L("New group")) { model.newGroup() }
        let hidden = SmartList.all.filter { store.settings.hiddenSmartLists.contains($0.container.smartKey ?? "") }
        if !hidden.isEmpty {
            Divider()
            Menu(L("Show hidden smart lists")) {
                ForEach(hidden, id: \.container) { smart in
                    Button(smart.title) { store.settings.hiddenSmartLists.remove(smart.container.smartKey ?? "") }
                }
            }
        }
    }

    private var header: some View {
        let date = model.currentDay.date(calendar: store.calendar, hour: 12)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(date.formatted(.dateTime.month(.abbreviated).day())).font(journal.title(22)).fixedSize()
            ViewThatFits(in: .horizontal) {
                Text(date.formatted(.dateTime.weekday(.wide))).fixedSize()
                Text(date.formatted(.dateTime.weekday(.abbreviated))).fixedSize()
            }
            .font(.system(size: 13))
            .foregroundStyle(journal.muted)
            Spacer(minLength: 4)
            Button { model.showMemory() } label: {
                ViewThatFits(in: .horizontal) {
                    Label(L("Memories"), systemImage: "archivebox").fixedSize()
                    Image(systemName: "archivebox")
                }
                .font(.system(size: 12))
                .foregroundStyle(journal.muted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .help(L("Memories (⌘⇧P)"))
            .testID("sidebar-recap")
        }
        .padding(.leading, 24)
        .padding(.trailing, 16)
        .padding(.bottom, 12)
    }
}

private extension View {
    func tipped(_ hovering: Bool) -> some View {
        rotationEffect(.degrees(hovering ? 7 : 0)).scaleEffect(hovering ? 1.1 : 1)
    }
}

struct HoverWash: View {
    @Environment(\.journal) private var journal

    var body: some View {
        RoundedRectangle(cornerRadius: 10).fill(journal.ink.opacity(0.075))
    }
}

private struct Row<Icon: View, Actions: View>: View {
    let model: AppModel
    let spot: SidebarSpot
    let tint: Sticker.Color
    var inGroup = false
    @ViewBuilder let icon: Icon
    @ViewBuilder let actions: Actions
    @State private var hovering = false
    @State private var height: CGFloat = 34
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 10) {
            icon
                .tipped(hovering)
            Text(spot.title)
                .fontWeight(spot.isCurrent ? .semibold : .regular)
                .foregroundStyle(spot.isCurrent ? journal.ink(on: tint) : journal.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            if spot.count > 0 {
                Text("\(spot.count)")
                    .font(journal.title(15))
                    .monospacedDigit()
                    .foregroundStyle(spot.isCurrent ? journal.ink(on: tint).opacity(0.7) : journal.muted)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: spot.count)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .background {
            if spot.isCurrent {
                WashiTape(color: tint)
                    .padding(.leading, inGroup ? 0 : -4)
                    .padding(.trailing, -4)
                    .padding(.vertical, 1)
            } else if hovering {
                HoverWash()
            }
        }
        .dropOutline(spot.isTarget, RoundedRectangle(cornerRadius: 10, style: .circular))
        .overlay(alignment: .trailing) {
            if let hint = spot.hint { DropHint(text: hint).padding(.trailing, 6) }
        }
        .overlay(alignment: .top) {
            if spot.lineBefore { InsertionLine().offset(y: -4.5) }
        }
        .overlay(alignment: .bottom) {
            if spot.lineAfter { InsertionLine().offset(y: 4.5) }
        }
        .onTapGesture(perform: spot.open)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, spot.open)
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onDrop(of: [.plainText], delegate: SidebarDropDelegate(model: model, key: spot.key, length: height, answer: spot.drop))
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .testID(spot.testID)
    }
}

struct ListSpot: ViewModifier {
    let model: AppModel
    let list: TaskList

    func body(content: Content) -> some View {
        let editable = content.popover(isPresented: model.isEditing(.list(list.id)), arrowEdge: .trailing) {
            ListLookEditor(model: model, listID: list.id)
        }
        if list.isInbox {
            editable
        } else {
            editable.onDrag { NSItemProvider(object: model.beginDrag(.list(list.id)) as NSString) }
        }
    }
}

struct GroupHeader<Actions: View>: View {
    @Bindable var model: AppModel
    let group: ListGroup
    let lists: [TaskList]
    let index: Int?
    @ViewBuilder let actions: Actions
    @State private var hovering = false
    @State private var height: CGFloat = 34
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }

    var body: some View {
        let left = group.isExpanded ? 0 : lists.reduce(0) { $0 + model.queries.count(.list($1.id)) }
        ZStack(alignment: .trailing) {
            HStack(spacing: 10) {
                Group {
                    if group.isExpanded || lists.isEmpty {
                        FolderSticker(color: group.color, icon: group.icon, tilt: stickerTilt(group.id, range: 5))
                    } else {
                        StickerPile(stickers: lists.prefix(3).map(\.sticker))
                    }
                }
                .tipped(hovering)
                Text(group.name)
                    .font(journal.title(15))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if left > 0 {
                    Text("\(left)")
                        .font(journal.title(15))
                        .monospacedDigit()
                        .foregroundStyle(journal.muted)
                        .opacity(hovering ? 0 : 1)
                        .testID("group-left-\(group.name)", value: "\(left)")
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(journal.muted)
                    .rotationEffect(.degrees(group.isExpanded ? 90 : 0))
                    .frame(width: 12)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            Button { model.newList(group: group.id) } label: {
                NewListSticker(sticker: store.nextSticker, size: 16)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("New list in this group"))
            .padding(.trailing, 28)
            .opacity(hovering ? 1 : 0)
        }
        .background {
            if hovering { HoverWash() }
        }
        .popover(isPresented: model.isEditing(.group(group.id)), arrowEdge: .trailing) {
            GroupLookEditor(model: model, groupID: group.id)
        }
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: model.beginDrag(.group(group.id)) as NSString) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onDrop(of: [.plainText], delegate: SidebarDropDelegate(
            model: model, key: "group-\(group.id)", length: height, opens: group.isExpanded ? nil : group.id
        ) { dragged, zone in
            let before = index.map { SidebarDrop.insert(group: nil, index: $0) }
            switch dragged {
            case .list: return zone == .above ? before : .intoGroup(group.id)
            case .group(let id): return zone == .above && id != group.id ? before : nil
            case .tasks: return nil
            }
        })
        .testID("group-\(group.name)")
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .animation(.easeOut(duration: 0.2), value: group.isExpanded)
    }

    private func toggle() {
        withAnimation(.snappy) { store.setGroupExpanded(group.id, !group.isExpanded) }
    }
}

struct NewListRow: View {
    @Bindable var model: AppModel
    let group: ListGroup?
    @State private var hovering = false
    @Environment(\.journal) private var journal

    var body: some View {
        let spot = NewListSpot(model: model, group: group)
        HStack(spacing: 10) {
            NewListSticker(sticker: model.store.nextSticker)
                .frame(width: 22)
                .tipped(hovering)
            Text(spot.isTargeted ? spot.dropText : group == nil ? L("New list") : L("New list, or drop one"))
                .font(journal.title(14))
                .foregroundStyle(spot.isTargeted ? journal.inkBlue : journal.muted)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background { if hovering { HoverWash() } }
        .dropOutline(spot.isTargeted, RoundedRectangle(cornerRadius: 10, style: .circular))
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .modifier(spot)
    }
}

struct NewListSpot: ViewModifier {
    let model: AppModel
    let group: ListGroup?

    var isTargeted: Bool { model.sidebarDrop == .intoGroup(group?.id) }
    var dropText: String { group.map { L("Into “%@”", $0.name) } ?? L("To the bottom") }

    func body(content: Content) -> some View {
        let spot = content
            .contentShape(Rectangle())
            .onTapGesture { model.newList(group: group?.id) }
            .accessibilityAddTraits(.isButton)
            .help(group == nil ? L("New list (⌘L)") : L("New list in this group"))
            .onDrop(of: [.plainText], delegate: SidebarDropDelegate(model: model, key: "new-list-\(group?.id ?? "")", length: 0) { dragged, _ in
                switch dragged {
                case .list: return .intoGroup(group?.id)
                case .group: return group == nil ? .intoGroup(nil) : nil
                case .tasks: return nil
                }
            })
        Group {
            if let group {
                spot.contextMenu { Button(L("New list")) { model.newList(group: group.id) } }
            } else {
                spot
            }
        }
        .testID(group.map { "group-empty-\($0.name)" } ?? "new-list")
    }
}

private struct PaperStack: View {
    let color: Sticker.Color
    let targeted: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            sheet.fill(journal.sticker(color).opacity(0.6)).offset(x: 3, y: 3)
            sheet.fill(journal.card)
                .overlay(sheet.fill(journal.sticker(color).opacity(0.25)))
                .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
        }
        .dropOutline(targeted, sheet)
    }
}

private struct StickerPile: View {
    let stickers: [Sticker]
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(stickers.enumerated()), id: \.offset) { index, sticker in
                StickerView(shape: sticker.shape, color: journal.sticker(sticker.color), size: 16, tilt: [-12, 4, 14][index % 3])
                    .offset(x: CGFloat(index) * 7)
            }
        }
        .frame(width: 22 + CGFloat(max(stickers.count - 1, 0)) * 7, height: 24, alignment: .leading)
    }
}

struct DraftRow: View {
    static let id = "sidebar-draft"
    @Bindable var model: AppModel
    let draft: SidebarDraft
    @State private var name = ""
    @State private var sticker: Sticker?
    @State private var picking = false
    @State private var finished = false
    @FocusState private var focused: Bool
    @Environment(\.journal) private var journal

    private enum End { case returned, elsewhere, dropped }

    var body: some View {
        HStack(spacing: 10) {
            if draft == .group {
                FolderSticker(color: model.store.nextGroupColor, icon: .folder, tilt: -4)
                field.font(journal.title(15))
            } else {
                let shown = sticker ?? model.store.nextSticker
                Button { picking = true } label: {
                    StickerView(shape: shown.shape, color: journal.sticker(shown.color), size: 18, tilt: -4)
                        .frame(width: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Pick a sticker"))
                .popover(isPresented: $picking, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        ShapeRow(shape: shown.shape, color: shown.color) { sticker = Sticker($0, shown.color) }
                        ColourRow(color: Binding(get: { shown.color }, set: { sticker = Sticker(shown.shape, $0) }))
                    }
                    .padding(12)
                    .frame(width: 260)
                }
                .testID("new-list-sticker")
                field
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, draft == .group ? 5 : 6)
        .dashedSpot(cornerRadius: 10)
        .id(Self.id)
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onDisappear { finish(.elsewhere) }
    }

    private var field: some View {
        TextField(draft == .group ? L("Group name") : L("List name"), text: $name)
            .textFieldStyle(.plain)
            .focused($focused)
            .testID(draft == .group ? "new-group-name" : "new-list-name")
            .onSubmit { finish(.returned) }
            .onExitCommand { finish(.dropped) }
            .onChange(of: focused) { _, isFocused in
                if !isFocused, !picking { finish(.elsewhere) }
            }
            .onChange(of: picking) { _, isPicking in
                if !isPicking { focused = true }
            }
    }

    private func finish(_ end: End) {
        guard !finished else { return }
        finished = true
        if end == .dropped {
            if model.drafting == draft { model.drafting = nil }
        } else {
            model.finishDraft(draft, named: name, sticker: sticker, open: end == .returned)
        }
    }
}
