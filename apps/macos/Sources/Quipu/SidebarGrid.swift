import SwiftUI
import TodoCore

private enum Shelf: Identifiable {
    case lists([TaskList])
    case group(ListGroup)

    var id: ID {
        switch self {
        case .lists(let lists): lists[0].id
        case .group(let group): group.id
        }
    }
}

extension SidebarView {
    var grid: some View {
        let order = store.state.sidebarItems
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) { stamps }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 2)], spacing: 2) { stamps }
            }
            ForEach(shelves(order)) { shelf in
                switch shelf {
                case .lists(let lists): tiles(lists, in: nil, among: order)
                case .group(let group): pocket(group, among: order)
                }
            }
            if model.drafting == .group {
                DraftRow(model: model, draft: .group)
            }
        }
    }

    private func shelves(_ order: [SidebarItem]) -> [Shelf] {
        order.reduce(into: []) { shelves, item in
            switch item {
            case .group(let id):
                if let group = store.state.groups[id] { shelves.append(.group(group)) }
            case .list(let id):
                guard let list = store.state.lists[id] else { return }
                if case .lists(let run) = shelves.last {
                    shelves[shelves.count - 1] = .lists(run + [list])
                } else {
                    shelves.append(.lists([list]))
                }
            }
        }
    }

    private func pocket(_ group: ListGroup, among order: [SidebarItem]) -> some View {
        let lists = store.state.lists(inGroup: group.id)
        let index = order.firstIndex(of: .group(group.id))
        return VStack(alignment: .leading, spacing: 4) {
            GroupHeader(model: model, group: group, lists: lists, index: index) { groupMenu(group) }
            if group.isExpanded {
                tiles(lists, in: group, among: lists.map { .list($0.id) })
                if model.drafting == .list(group: group.id) {
                    DraftRow(model: model, draft: .list(group: group.id))
                }
            }
        }
        .padding(5)
        .background(Pocket(color: group.color, targeted: model.sidebarDrop == .intoGroup(group.id)))
        .padding(.vertical, 2)
        .overlay(alignment: .top) {
            if isInsert(before: index) { InsertionLine().offset(y: -6) }
        }
    }

    @ViewBuilder private var stamps: some View {
        ForEach(SmartList.all.filter { queries.isVisible($0.container) }, id: \.container) { smart in
            Tile(model: model, spot: spot(smart.container), isStamp: true) {
                IconSticker(symbol: smart.icon, color: smart.color, size: 28, tilt: stickerTilt(smart.icon, range: 5))
            } actions: {
                smartMenu(smart.container)
            }
        }
        if let inbox = store.state.inbox {
            Tile(model: model, spot: spot(inbox, in: nil, among: []), isStamp: true) {
                StickerView(shape: inbox.sticker.shape, color: journal.sticker(inbox.sticker.color), size: 28, tilt: stickerTilt(inbox.id, range: 4))
            } actions: {
                listMenu(inbox)
            }
            .modifier(ListSpot(model: model, list: inbox))
        }
    }

    private func tiles(_ lists: [TaskList], in group: ListGroup?, among order: [SidebarItem]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(lists) { list in
                let spot = spot(list, in: group, among: order)
                Tile(model: model, spot: spot) {
                    StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 30, tilt: spot.isCurrent ? -6 : stickerTilt(list.id, range: 4))
                } actions: {
                    listMenu(list)
                }
                .modifier(ListSpot(model: model, list: list))
            }
            if let group, lists.isEmpty, model.drafting != .list(group: group.id) { NewListTile(model: model, group: group) }
        }
    }
}

private struct NewListTile: View {
    @Bindable var model: AppModel
    let group: ListGroup
    @State private var hovering = false
    @Environment(\.journal) private var journal

    var body: some View {
        let spot = NewListSpot(model: model, group: group)
        VStack(spacing: 6) {
            NewListSticker(sticker: model.store.nextSticker, size: 30)
                .scaleEffect(hovering ? 1.08 : 1)
            Text(spot.isTargeted ? spot.dropText : L("Drag here"))
                .font(.system(size: 11.5))
                .foregroundStyle(spot.isTargeted ? journal.inkBlue : journal.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .background { SlotBackground(isCurrent: false, hovering: hovering) }
        .dropOutline(spot.isTargeted, RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .modifier(spot)
    }
}

private struct Tile<Icon: View, Actions: View>: View {
    let model: AppModel
    let spot: SidebarSpot
    var isStamp = false
    @ViewBuilder let icon: Icon
    @ViewBuilder let actions: Actions
    @State private var hovering = false
    @State private var width: CGFloat = 80
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(spacing: isStamp ? 4 : 6) {
            icon
                .overlay(alignment: .topTrailing) {
                    if spot.count > 0 { CountBadge(count: spot.count).offset(x: 8, y: -6) }
                }
                .scaleEffect(hovering ? 1.08 : 1)
            Text(spot.title)
                .font(.system(size: isStamp ? 11 : 12))
                .fontWeight(spot.isCurrent ? .semibold : .regular)
                .lineLimit(1)
                .fixedSize(horizontal: isStamp, vertical: false)
                .padding(.horizontal, isStamp ? 3 : 4)
        }
        .frame(maxWidth: .infinity)
        .frame(height: isStamp ? nil : 72)
        .padding(.vertical, isStamp ? 6 : 0)
        .background { SlotBackground(isCurrent: spot.isCurrent, hovering: hovering) }
        .dropOutline(spot.isTarget, RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottom) {
            if let hint = spot.hint { DropHint(text: hint, compact: true).offset(y: 9) }
        }
        .overlay(alignment: .leading) { if spot.lineBefore { UprightInsertionLine().offset(x: -3) } }
        .overlay(alignment: .trailing) { if spot.lineAfter { UprightInsertionLine().offset(x: 3) } }
        .contentShape(Rectangle())
        .onTapGesture(perform: spot.open)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(spot.title)
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onDrop(of: [.plainText], delegate: SidebarDropDelegate(model: model, key: spot.key, length: width, across: true, answer: spot.drop))
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .testID(spot.testID)
    }
}

private struct SlotBackground: View {
    let isCurrent: Bool
    let hovering: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if isCurrent {
            shape.fill(journal.card).shadow(color: .black.opacity(0.14), radius: 2.5, y: 1.5)
        } else if hovering {
            shape.fill(journal.ink.opacity(0.075))
        }
    }
}

private struct CountBadge: View {
    let count: Int
    @Environment(\.journal) private var journal

    var body: some View {
        Text("\(count)")
            .font(.system(size: 9.5, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(journal.paper)
            .padding(.horizontal, 4)
            .frame(minWidth: 16, minHeight: 16)
            .background(Capsule().fill(journal.ink))
            .overlay(Capsule().strokeBorder(journal.paper, lineWidth: 1.5))
            .contentTransition(.numericText())
    }
}

private struct Pocket: View {
    let color: Sticker.Color
    let targeted: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        shape.fill(journal.sticker(color).opacity(0.38))
            .overlay(shape.inset(by: 3.5).stroke(journal.card.opacity(0.9), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
            .dropOutline(targeted, shape)
    }
}

private struct UprightInsertionLine: View {
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(spacing: 0) {
            Circle().strokeBorder(journal.inkBlue, lineWidth: 2).frame(width: 7, height: 7)
            Rectangle().fill(journal.inkBlue).frame(width: 2)
        }
        .frame(width: 7)
        .padding(.vertical, 6)
        .allowsHitTesting(false)
    }
}
