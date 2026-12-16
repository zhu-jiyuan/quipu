import SwiftUI
import UniformTypeIdentifiers
import TodoCore

struct SidebarSpot {
    var key: String
    var testID: String
    var title: String
    var count: Int
    var isCurrent: Bool
    var isTarget: Bool
    var item: SidebarItem?
    var isPicked = false
    var hint: String?
    var lineBefore = false
    var lineAfter = false
    var drop: (Dragged, RowZone) -> SidebarDrop?
    var open: () -> Void
}

struct SidebarView: View {
    @Bindable var model: AppModel
    var picked: () -> Void = {}
    @FocusState private var searchFocused: Bool
    @FocusState private var rowsFocused: Bool
    @State private var scrollHeight: CGFloat = 0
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
                        .frame(maxWidth: .infinity, minHeight: scrollHeight, alignment: .top)
                        .modifier(Marquee(model: model))
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrollHeight = $0 }
                .scrollIndicators(.automatic)
                .contextMenu { blankMenu }
                .focusable()
                .focused($rowsFocused)
                .focusEffectDisabled()
                .onKeyPress(.upArrow) { step(-1) }
                .onKeyPress(.downArrow) { step(1) }
                .onKeyPress(.escape) {
                    guard !model.picked.isEmpty else { return .ignored }
                    model.clearPicked()
                    return .handled
                }
                .onChange(of: model.picked) { if !model.picked.isEmpty { rowsFocused = true } }
                .onChange(of: model.editing) { _, item in
                    guard let item else { return }
                    DispatchQueue.main.async { withAnimation { proxy.scrollTo(item) } }
                }
            }
            NewListRow(model: model, group: nil)
                .frame(height: AddTaskBar.height)
                .padding(.horizontal, 14)
                .padding(.bottom, AddTaskBar.bottomPadding)
        }
        .padding(.top, Self.trafficLightsHeight)
        .onChange(of: model.wantsSearch, initial: true) {
            guard model.wantsSearch else { return }
            model.wantsSearch = false
            searchFocused = true
        }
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
            if let inbox = store.state.inbox, queries.isVisible(.list(inbox.id)) { listRow(inbox, among: []) }
            Spacer().frame(height: 12)
            ForEach(order, id: \.self) { item in
                switch item {
                case .list(let id): if let list = store.state.lists[id] { listRow(list, among: order) }
                case .group(let id): if let group = store.state.groups[id] { groupBlock(group, among: order) }
                }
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
        Row(model: model, spot: spot(list, in: group, among: order), tint: list.displaySticker.color, inGroup: group != nil) {
            if list.isInbox {
                InboxSticker(size: 22)
            } else {
                StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 18, tilt: stickerTilt(list.id))
                    .frame(width: 22, height: 22)
            }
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
                picked()
            }
        )
    }

    func spot(_ list: TaskList, in group: ListGroup?, among order: [SidebarItem]) -> SidebarSpot {
        let index = order.firstIndex(of: .list(list.id))
        let insert = { (place: Int) in model.sidebarDrop == .insert(group: group?.id, index: place) }
        let stacked = model.sidebarDrop == .stack(onto: list.id)
        var spot = spot(.list(list.id))
        spot.testID = "sidebar-list-\(list.title)"
        spot.item = list.isInbox ? nil : .list(list.id)
        spot.isPicked = model.picked.contains(.list(list.id))
        spot.isTarget = spot.isTarget || stacked
        spot.hint = stacked ? group.map { L("Into “%@”", $0.name) } ?? L("Stack to make a group") : nil
        spot.lineBefore = index.map(insert) ?? false
        spot.lineAfter = index.map { $0 == order.count - 1 && insert(order.count) } ?? false
        spot.drop = { dragged, zone in
            switch dragged {
            case .tasks: return .ontoList(.list(list.id))
            case .lists(let ids):
                guard let index else { return nil }
                if zone == .middle, !ids.contains(list.id) { return .stack(onto: list.id) }
                return .insert(group: group?.id, index: zone == .above ? index : index + 1)
            case .groups:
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
                if lists.isEmpty {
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
            .filter(queries.isVisible)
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
        } else if let key = queries.builtInKey(container) {
            Button(L("Hide from sidebar")) {
                if model.selection == container { model.open(.myDay) }
                store.settings.hiddenSmartLists.insert(key)
            }
        }
    }

    @ViewBuilder func listMenu(_ list: TaskList) -> some View {
        let ids = model.lists(for: list.id)
        if list.isInbox {
            smartMenu(.list(list.id))
        } else if ids.count > 1 {
            listsMenu(ids, at: list.id)
        } else {
            Button(L("Edit…")) { model.edit(.list(list.id)) }
            Menu(L("Move list to...")) {
                ForEach(store.state.sortedGroups.filter { $0.id != list.groupID }) { group in
                    Button(group.name) { store.moveLists([list.id], toGroup: group.id) }
                }
                if !store.state.sortedGroups.isEmpty { Divider() }
                Button(L("New group…")) { model.groupLists([list.id]) }
                if list.groupID != nil {
                    Button(L("Remove from group")) { store.moveLists([list.id], toGroup: nil) }
                }
            }
            Button(L("Duplicate list")) {
                if let copy = store.duplicateList(list.id, copySuffix: L("copy")) {
                    model.selection = .list(copy)
                }
            }
            Button(L("Put away in Memories")) { model.archiveLists([list.id]) }
            Divider()
            Button(L("Delete list"), role: .destructive) { model.deleteLists([list.id]) }
        }
    }

    @ViewBuilder private func listsMenu(_ ids: [ID], at anchor: ID) -> some View {
        let grouped = ids.filter { store.state.lists[$0]?.groupID != nil }
        Button(L("Edit look…")) { model.restyle(ids, at: anchor) }
        Menu(L("Move %d lists to", ids.count)) {
            ForEach(store.state.sortedGroups) { group in
                Button(group.name) { store.moveLists(ids, toGroup: group.id) }
            }
            if !store.state.sortedGroups.isEmpty { Divider() }
            Button(L("New group…")) { model.groupLists(ids) }
            if !grouped.isEmpty {
                Button(L("Remove from group")) { store.moveLists(grouped, toGroup: nil) }
            }
        }
        Button(L("Put away in Memories")) { model.archiveLists(ids) }
        Divider()
        Button(L("Delete %d lists", ids.count), role: .destructive) { model.deleteLists(ids) }
    }

    @ViewBuilder func groupMenu(_ group: ListGroup) -> some View {
        let ids = model.groups(for: group.id)
        if ids.count > 1 {
            Button(L("Ungroup %d groups", ids.count)) { store.ungroup(ids) }
        } else {
            Button(L("Edit…")) { model.edit(.group(group.id)) }
            Button(L("New list")) { model.newList(group: group.id) }
            Divider()
            Button(L("Ungroup lists")) { store.ungroup([group.id]) }
        }
    }

    @ViewBuilder private var blankMenu: some View {
        Button(L("New list")) { model.newList() }
        Button(L("New group")) { model.newGroup() }
        let hidden = SmartList.builtIn.filter { store.settings.hiddenSmartLists.contains($0.key) }
        if !hidden.isEmpty {
            Divider()
            Menu(L("Show hidden lists")) {
                ForEach(hidden, id: \.key) { list in
                    Button(list.title) { store.settings.hiddenSmartLists.remove(list.key) }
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
            let unseen = queries.unseenMemories
            Button { model.showMemory() } label: {
                MemoryPocket(unseen: unseen).contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 8 }
            .help(L("Memories (⌘⇧P)"))
            .accessibilityLabel(L("Memories"))
            .accessibilityValue(unseen > 0 ? L("%d new", unseen) : "")
            .testID("sidebar-recap", value: unseen > 0 ? "\(unseen)" : nil)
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

struct PickedWash: View {
    var cornerRadius: CGFloat = 10
    @Environment(\.journal) private var journal

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(journal.inkBlue.opacity(0.12)).overlay(shape.strokeBorder(journal.inkBlue.opacity(0.45), lineWidth: 1))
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
                .testID("sidebar-title-\(spot.title)")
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
            } else if hovering && !spot.isPicked {
                HoverWash()
            }
            if spot.isPicked { PickedWash() }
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
        .onTapGesture { model.click(spot.item, otherwise: spot.open) }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, spot.open)
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onDrop(of: [.plainText], delegate: SidebarDropDelegate(model: model, key: spot.key, length: height, answer: spot.drop))
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .testID(spot.testID, value: spot.isPicked ? "picked" : nil)
        .pickFrame(spot.item)
    }
}

struct ListSpot: ViewModifier {
    let model: AppModel
    let list: TaskList

    func body(content: Content) -> some View {
        if list.isInbox {
            content
        } else {
            content
                .popover(isPresented: model.isEditing(.list(list.id)), arrowEdge: .trailing) {
                    ListLookEditor(model: model, listIDs: model.restyling.contains(list.id) ? model.restyling : [list.id])
                }
                .onDrag { NSItemProvider(object: model.beginDrag(.lists(model.lists(for: list.id))) as NSString) }
                .id(SidebarItem.list(list.id))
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

    private var picked: Bool { model.picked.contains(.group(group.id)) }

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
                .frame(width: 22)
                Text(group.name)
                    .font(journal.title(15))
                    .lineLimit(1)
                    .testID("group-name-\(group.name)")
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
            .onTapGesture { model.click(.group(group.id), otherwise: toggle) }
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
            if picked {
                PickedWash()
            } else if hovering {
                HoverWash()
            }
        }
        .popover(isPresented: model.isEditing(.group(group.id)), arrowEdge: .trailing) {
            GroupLookEditor(model: model, groupID: group.id)
        }
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: model.beginDrag(.groups(model.groups(for: group.id))) as NSString) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onDrop(of: [.plainText], delegate: SidebarDropDelegate(
            model: model, key: "group-\(group.id)", length: height, opens: group.isExpanded ? nil : group.id
        ) { dragged, zone in
            let before = index.map { SidebarDrop.insert(group: nil, index: $0) }
            switch dragged {
            case .lists: return zone == .above ? before : .intoGroup(group.id)
            case .groups(let ids): return zone == .above && !ids.contains(group.id) ? before : nil
            case .tasks: return nil
            }
        })
        .testID("group-\(group.name)", value: picked ? "picked" : nil)
        .pickFrame(.group(group.id))
        .id(SidebarItem.group(group.id))
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .animation(.easeOut(duration: 0.2), value: group.isExpanded)
    }

    private func toggle() {
        withAnimation(.fold) { store.setGroupExpanded(group.id, !group.isExpanded) }
    }
}

extension Animation {
    static let fold = Animation.snappy(duration: 0.35)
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
                case .lists: return .intoGroup(group?.id)
                case .groups: return group == nil ? .intoGroup(nil) : nil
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
        .allowsHitTesting(false)
    }
}

struct StickerPile: View {
    let stickers: [Sticker]
    var size: CGFloat = 16
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack {
            ForEach(Array(stickers.enumerated()), id: \.offset) { index, sticker in
                StickerView(shape: sticker.shape, color: journal.sticker(sticker.color), size: size, tilt: [-12, 4, 14][index % 3])
                    .offset(x: (CGFloat(index) - CGFloat(stickers.count - 1) / 2) * size / 3)
            }
        }
        .frame(height: size * 1.5)
    }
}

