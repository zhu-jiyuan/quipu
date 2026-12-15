import SwiftUI
import TodoCore

private struct LookCard<Preview: View, Picker: View>: View {
    let title: String
    @Binding var name: String
    let namePrompt: String
    @Binding var color: Sticker.Color
    let pickerTitle: String
    let onRevert: () -> Void
    let onDone: () -> Void
    @ViewBuilder let preview: Preview
    @ViewBuilder let picker: Picker
    @FocusState private var focused: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(journal.title(16))
            HStack(spacing: 12) {
                preview
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Name")).font(.caption).foregroundStyle(journal.muted)
                    TextField(namePrompt, text: $name)
                        .textFieldStyle(.plain)
                        .font(journal.title(15))
                        .focused($focused)
                        .onSubmit(onDone)
                        .padding(.bottom, 3)
                        .overlay(alignment: .bottom) { Rectangle().fill(journal.ink).frame(height: 1.2) }
                        .testID("look-name")
                }
            }
            Text(L("Colour")).font(.caption).foregroundStyle(journal.muted)
            ColourRow(color: $color)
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
                        .foregroundStyle(journal.ink(on: color))
                        .background(Capsule().fill(journal.sticker(color)))
                        .overlay(Capsule().strokeBorder(journal.stickerBorder, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .testID("look-done")
            }
        }
        .padding(14)
        .frame(width: 300)
        .onExitCommand(perform: onRevert)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

struct ListLookEditor: View {
    @Bindable var model: AppModel
    let listID: ID
    @State private var original: TaskList?
    @State private var name: String
    @Environment(\.journal) private var journal

    init(model: AppModel, listID: ID) {
        self.model = model
        self.listID = listID
        let list = model.store.state.lists[listID]
        _original = State(initialValue: list)
        _name = State(initialValue: model.made == .list(listID) ? "" : list?.title ?? "")
    }

    var body: some View {
        let store = model.store
        let list = store.state.lists[listID]
        let sticker = list?.sticker ?? Sticker(.circle, .blue)
        LookCard(
            title: L("List"),
            name: $name,
            namePrompt: original?.title ?? "",
            color: Binding(get: { sticker.color }, set: { store.setSticker(Sticker(sticker.shape, $0), list: listID) }),
            pickerTitle: L("Shape"),
            onRevert: revert,
            onDone: done
        ) {
            StickerView(shape: sticker.shape, color: journal.sticker(sticker.color), size: 40, tilt: -8)
                .frame(width: 44, height: 44)
        } picker: {
            ShapeRow(shape: sticker.shape, color: sticker.color) { store.setSticker(Sticker($0, sticker.color), list: listID) }
        }
        .onChange(of: name) { store.renameList(listID, to: name.isBlank ? original?.title ?? "" : name) }
    }

    private func done() {
        if model.made == .list(listID) { model.focusAddTask += 1 }
        model.editing = nil
    }

    private func revert() {
        if model.made == .list(listID) { return model.discardMade() }
        if let original {
            model.store.setSticker(original.sticker, list: listID)
            model.store.renameList(listID, to: original.title)
        }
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
            color: Binding(get: { color }, set: { store.setGroupLook(groupID, color: $0, icon: icon) }),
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
    @Binding var color: Sticker.Color
    @Environment(\.journal) private var journal

    var body: some View {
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
                .testID("look-colour-\(option.rawValue)")
            }
        }
    }
}

struct ShapeRow: View {
    let shape: Sticker.Shape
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
