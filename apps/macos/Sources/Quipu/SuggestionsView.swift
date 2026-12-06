import SwiftUI
import TodoCore

/// The My Day planning pane: tasks worth considering today, grouped by why they are suggested.
struct SuggestionsView: View {
    @Bindable var model: AppModel
    @Environment(\.journal) private var journal

    private var store: TodoStore { model.store }

    var body: some View {
        let sections = model.queries.suggestions()
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting).font(journal.title(24))
                Text(L(sections.isEmpty
                    ? "Tasks you may not have had a chance to finish show up here."
                    : "Here are some suggestions for what to focus on today"))
                    .font(journal.small)
                    .foregroundStyle(journal.muted)
            }
            .padding(.horizontal, 14)
            .padding(.top, 36)
            .padding(.bottom, 10)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(sections) { section in
                        if let title = sectionTitle(section.kind, store: store) {
                            Text(title)
                                .font(journal.title(16))
                                .foregroundStyle(journal.muted)
                                .padding(.top, 10)
                                .testID("suggestion-section-\(title)")
                        }
                        ForEach(section.tasks) { suggestionRow($0) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .testID("suggestions-pane")
    }

    private func suggestionRow(_ task: TodoTask) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).lineLimit(2)
                if let list = store.state.lists[task.listID] {
                    Text(model.displayTitle(list)).font(journal.small).foregroundStyle(journal.muted)
                }
            }
            Spacer(minLength: 4)
            Button {
                store.toggleMyDay([task.id])
            } label: {
                IconSticker(symbol: "plus", color: .butter, size: 24, tilt: stickerTilt(task.id, range: 6))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Add to My Day"))
            .testID("suggest-add-\(task.title)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .labelSticker(cornerRadius: 10)
        .padding(.vertical, 2)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return L("Good morning")
        case 12..<18: return L("Good afternoon")
        default: return L("Good evening")
        }
    }
}
