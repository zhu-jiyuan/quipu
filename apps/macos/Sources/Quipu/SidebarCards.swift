import SwiftUI
import TodoCore

private struct LookCard<Preview: View, Picker: View>: View {
    let title: String
    let name: Binding<String>?
    let namePrompt: String
    let color: Sticker.Color?
    let tint: Sticker.Color
    let pickColor: (Sticker.Color) -> Void
    let pickerTitle: String
    let onRevert: () -> Void
    let onDone: () -> Void
    @ViewBuilder let preview: Preview
    @ViewBuilder let picker: Picker
    @FocusState private var fieldFocused: Bool
    @FocusState private var cardFocused: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(journal.title(16))
            HStack(spacing: 12) {
                preview
                if let name {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Name")).font(.caption).foregroundStyle(journal.muted)
                        TextField(namePrompt, text: name)
                            .textFieldStyle(.plain)
                            .font(journal.title(15))
                            .focused($fieldFocused)
                            .onSubmit(onDone)
                            .padding(.bottom, 3)
                            .overlay(alignment: .bottom) { Rectangle().fill(journal.ink).frame(height: 1.2) }
                            .testID("look-name")
                    }
                }
            }
            Text(L("Colour")).font(.caption).foregroundStyle(journal.muted)
            ColourRow(chosen: color, pick: pickColor)
            Text(pickerTitle).font(.caption).foregroundStyle(journal.muted)
            picker
            HStack(spacing: 8) {
                Text(L("Changes show at once")).font(.caption).foregroundStyle(journal.muted)
                Spacer()
                Button(L("Revert"), action: onRevert)
                    .buttonStyle(.plain)
                    .foregroundStyle(journal.muted)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .dashedSpot(cornerRadius: 14, fill: false)
                    .testID("look-revert")
                Button(action: onDone) {
                    Text(L("Done"))
                        .fontWeight(.semibold)
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .foregroundStyle(journal.ink(on: tint))
                        .background(Capsule().fill(journal.sticker(tint)))
                        .overlay(Capsule().strokeBorder(journal.stickerBorder, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .testID("look-done")
            }
        }
        .padding(14)
        .frame(width: 300)
        .focusable(name == nil)
        .focusEffectDisabled()
        .focused($cardFocused)
        .onExitCommand(perform: onRevert)
        .onAppear {
            DispatchQueue.main.async {
                if name == nil { cardFocused = true } else { fieldFocused = true }
            }
        }
    }
}

struct ListLookEditor: View {
    @Bindable var model: AppModel
    let listIDs: [ID]
    @State private var originals: [TaskList]
    @State private var name: String
    @Environment(\.journal) private var journal

    init(model: AppModel, listIDs: [ID]) {
        self.model = model
        self.listIDs = listIDs
        let lists = listIDs.compactMap { model.store.state.lists[$0] }
        _originals = State(initialValue: lists)
        _name = State(initialValue: model.made == .list(listIDs[0]) ? "" : lists.first?.title ?? "")
    }

    private var isOne: Bool { listIDs.count == 1 }
    private var isMade: Bool { isOne && model.made == .list(listIDs[0]) }

    var body: some View {
        let stickers = listIDs.compactMap { model.store.state.lists[$0]?.sticker }
        let first = stickers.first ?? Sticker(.circle, .blue)
        let color = Set(stickers.map(\.color)).count == 1 ? first.color : nil
        let shape = Set(stickers.map(\.shape)).count == 1 ? first.shape : nil
        LookCard(
            title: isOne ? L("List") : L("%d lists", listIDs.count),
            name: isOne ? $name : nil,
            namePrompt: originals.first?.title ?? "",
            color: color,
            tint: first.color,
            pickColor: { picked in restyle { Sticker($0.shape, picked) } },
            pickerTitle: L("Shape"),
            onRevert: revert,
            onDone: done
        ) {
            if isOne {
                StickerView(shape: first.shape, color: journal.sticker(first.color), size: 40, tilt: -8)
                    .frame(width: 44, height: 44)
            } else {
                StickerPile(stickers: Array(stickers.prefix(3)), size: 32)
                    .frame(width: 56, height: 44)
            }
        } picker: {
            ShapeRow(shape: shape, color: color ?? first.color) { picked in restyle { Sticker(picked, $0.color) } }
        }
        .onChange(of: name) {
            if isOne, let original = originals.first { model.store.renameList(original.id, to: name.isBlank ? original.title : name) }
        }
    }

    private func restyle(_ change: (Sticker) -> Sticker) {
        let lists = model.store.state.lists
        model.store.setStickers(Dictionary(uniqueKeysWithValues: listIDs.compactMap { id in lists[id].map { (id, change($0.sticker)) } }))
    }

    private func done() {
        if isMade { model.focusAddTask += 1 }
        model.editing = nil
    }

    private func revert() {
        if isMade { return model.discardMade() }
        model.store.setStickers(Dictionary(uniqueKeysWithValues: originals.map { ($0.id, $0.sticker) }))
        if isOne, let original = originals.first { model.store.renameList(original.id, to: original.title) }
        model.editing = nil
    }
}

struct GroupLookEditor: View {
    @Bindable var model: AppModel
    let groupID: ID
    @State private var original: ListGroup?
    @State private var name: String
    @Environment(\.journal) private var journal

    init(model: AppModel, groupID: ID) {
        self.model = model
        self.groupID = groupID
        let group = model.store.state.groups[groupID]
        _original = State(initialValue: group)
        _name = State(initialValue: model.made == .group(groupID) ? "" : group?.name ?? "")
    }

    var body: some View {
        let store = model.store
        let group = store.state.groups[groupID]
        let color = group?.color ?? .blue
        let icon = group?.icon ?? .folder
        LookCard(
            title: L("Group"),
            name: $name,
            namePrompt: original?.name ?? "",
            color: color,
            tint: color,
            pickColor: { store.setGroupLook(groupID, color: $0, icon: icon) },
            pickerTitle: L("Icon"),
            onRevert: revert,
            onDone: { model.editing = nil }
        ) {
            FolderSticker(color: color, icon: icon, size: 44, tilt: -6)
        } picker: {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
                ForEach(ListGroup.Icon.allCases, id: \.self) { option in
                    Button { store.setGroupLook(groupID, color: color, icon: option) } label: {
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
                    .testID("look-icon-\(option.rawValue)")
                }
            }
        }
        .onChange(of: name) { store.renameGroup(groupID, to: name.isBlank ? original?.name ?? "" : name) }
    }

    private func revert() {
        if model.made == .group(groupID) { return model.discardMade() }
        if let original {
            model.store.setGroupLook(groupID, color: original.color, icon: original.icon)
            model.store.renameGroup(groupID, to: original.name)
        }
        model.editing = nil
    }
}

struct ColourRow: View {
    let chosen: Sticker.Color?
    let pick: (Sticker.Color) -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        HStack {
            ForEach(Sticker.Color.allCases, id: \.self) { option in
                Button { pick(option) } label: {
                    Circle()
                        .fill(journal.sticker(option))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(journal.stickerBorder, lineWidth: 2))
                        .padding(4)
                        .overlay(Circle().strokeBorder(option == chosen ? journal.ink : .clear, lineWidth: 1.5))
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L(option.rawValue.capitalized))
                .accessibilityAddTraits(option == chosen ? .isSelected : [])
                .testID("look-colour-\(option.rawValue)")
            }
        }
    }
}

struct ShapeRow: View {
    let shape: Sticker.Shape?
    let color: Sticker.Color
    let pick: (Sticker.Shape) -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        HStack {
            ForEach(Sticker.Shape.allCases, id: \.self) { option in
                Button { pick(option) } label: {
                    StickerShape(kind: option)
                        .fill(option == shape ? journal.sticker(color) : .clear)
                        .overlay(StickerShape(kind: option).stroke(option == shape ? journal.ink : journal.muted, lineWidth: 1.2))
                        .frame(width: 20, height: 20)
                        .padding(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(option == shape ? journal.ink : .clear, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                        )
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L(option.rawValue.capitalized))
                .accessibilityAddTraits(option == shape ? .isSelected : [])
                .testID("look-shape-\(option.rawValue)")
            }
        }
    }
}
