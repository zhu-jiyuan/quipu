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
                EvenRow { stamps(labelSize: 11) }
                EvenRow { stamps(labelSize: 10) }
                LazyVGrid(columns: columns, spacing: 4) { stamps(labelSize: 11) }
            }
            ForEach(shelves(order)) { shelf in
                switch shelf {
                case .lists(let lists): tiles(lists, in: nil, among: order)
                case .group(let group): pocket(group, among: order)
                }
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
            }
        }
        .padding(5)
        .background(Pocket(color: group.color, targeted: model.sidebarDrop == .intoGroup(group.id)))
        .padding(.vertical, 2)
        .overlay(alignment: .top) {
            if isInsert(before: index) { InsertionLine().offset(y: -6) }
        }
    }

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4), count: 3) }

    @ViewBuilder private func stamps(labelSize: CGFloat) -> some View {
        ForEach(SmartList.all.filter { queries.isVisible($0.container) }, id: \.container) { smart in
            Tile(model: model, spot: spot(smart.container), isStamp: true, labelSize: labelSize) {
                IconSticker(symbol: smart.icon, color: smart.color, size: 28, tilt: stickerTilt(smart.icon, range: 5))
            } actions: {
                smartMenu(smart.container)
            }
        }
        if let inbox = store.state.inbox, queries.isVisible(.list(inbox.id)) {
            Tile(model: model, spot: spot(inbox, in: nil, among: []), isStamp: true, labelSize: labelSize) {
                StickerView(shape: inbox.sticker.shape, color: journal.sticker(inbox.sticker.color), size: 28, tilt: stickerTilt(inbox.id, range: 4))
            } actions: {
                listMenu(inbox)
            }
        }
    }

    private func tiles(_ lists: [TaskList], in group: ListGroup?, among order: [SidebarItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(lists) { list in
                let spot = spot(list, in: group, among: order)
                Tile(model: model, spot: spot) {
                    StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 30, tilt: spot.isCurrent ? -6 : stickerTilt(list.id, range: 4))
                } actions: {
                    listMenu(list)
                }
                .modifier(ListSpot(model: model, list: list))
            }
            if let group, lists.isEmpty { NewListTile(model: model, group: group) }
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
        .background { SlotBackground(isCurrent: false, isPicked: false, hovering: hovering) }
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
    var labelSize: CGFloat = 12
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
                .font(.system(size: labelSize))
                .fontWeight(spot.isCurrent ? .semibold : .regular)
                .lineLimit(1)
                .fixedSize(horizontal: isStamp, vertical: false)
                .padding(.horizontal, isStamp ? 3 : 4)
        }
        .frame(maxWidth: .infinity)
        .frame(height: isStamp ? nil : 72)
        .padding(.vertical, isStamp ? 6 : 0)
        .background { SlotBackground(isCurrent: spot.isCurrent, isPicked: spot.isPicked, hovering: hovering) }
        .dropOutline(spot.isTarget, RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottom) {
            if let hint = spot.hint { DropHint(text: hint, compact: true).offset(y: 9) }
        }
        .overlay(alignment: .leading) { if spot.lineBefore { UprightInsertionLine().offset(x: -3) } }
        .overlay(alignment: .trailing) { if spot.lineAfter { UprightInsertionLine().offset(x: 3) } }
        .contentShape(Rectangle())
        .onTapGesture { model.click(spot.item, otherwise: spot.open) }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(spot.title)
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onDrop(of: [.plainText], delegate: SidebarDropDelegate(model: model, key: spot.key, length: width, across: true, answer: spot.drop))
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .testID(spot.testID, value: spot.isPicked ? "picked" : nil)
        .pickFrame(spot.item)
    }
}

private struct EvenRow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let step = zip(sizes, sizes.dropFirst()).map { ($0.width + $1.width) / 2 }.max() ?? 0
        let narrowest = step * CGFloat(max(sizes.count - 1, 0)) + ((sizes.first?.width ?? 0) + (sizes.last?.width ?? 0)) / 2
        return CGSize(width: max(narrowest, proposal.width ?? 0), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard let first = sizes.first, let last = sizes.last else { return }
        let start = bounds.minX + first.width / 2
        let step = sizes.count > 1 ? (bounds.maxX - last.width / 2 - start) / CGFloat(sizes.count - 1) : 0
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: start + step * CGFloat(index), y: bounds.midY), anchor: .center, proposal: ProposedViewSize(sizes[index]))
        }
    }
}

private struct SlotBackground: View {
    let isCurrent: Bool
    let isPicked: Bool
    let hovering: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            if isCurrent {
                shape.fill(journal.card).shadow(color: .black.opacity(0.14), radius: 2.5, y: 1.5)
            } else if hovering && !isPicked {
                shape.fill(journal.ink.opacity(0.075))
            }
            if isPicked { PickedWash(cornerRadius: 12) }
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
            .allowsHitTesting(false)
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
