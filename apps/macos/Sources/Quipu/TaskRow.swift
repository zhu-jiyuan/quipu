import SwiftUI
import TodoCore

struct TaskRow: View {
    @Bindable var model: AppModel
    let task: TodoTask
    var showListName = true
    var isSelected = false

    @State private var hovering = false
    private var store: TodoStore { model.store }
    @Environment(\.journal) private var journal

    var body: some View {
        let done = model.looksCompleted(task)
        HStack(spacing: 8) {
            CompletionSticker(isCompleted: done, seed: task.id) {
                model.tickOff(task.id)
            }
            .testID("complete-\(task.title)")
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .fontWeight(done ? .regular : .medium)
                    .strikethrough(done, color: journal.muted)
                    .foregroundStyle(done ? journal.muted : journal.ink)
                    .lineLimit(2)
                    .animation(.easeOut(duration: 0.2), value: done)
                    .testID("task-title-\(task.title)")
                subtitle
            }
            Spacer(minLength: 6)
            // Only an important task shows its star at rest; the empty one appears under the pointer.
            StarButton(isOn: task.isImportant, showsEmpty: hovering || isSelected) {
                store.toggleImportant([task.id])
            }
            .testID("star-\(task.title)")
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .background {
            if hovering && !isSelected {
                RoundedRectangle(cornerRadius: 12)
                    .fill(journal.ink.opacity(0.06))
                    .padding(.horizontal, -6)
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    /// One line of facts about the task, in the order: where, then when, then what's attached.
    @ViewBuilder private var subtitle: some View {
        let today = model.currentDay
        let steps = store.state.steps(of: task.id)
        let hasAttachments = !store.state.attachments(of: task.id).isEmpty
        let list = store.state.lists[task.listID]
        let items = subtitleItems(today: today, steps: steps, hasAttachments: hasAttachments, list: list)
        if !items.isEmpty {
            // When the row is narrow, whole items drop off the end rather than each shrinking to "…".
            ViewThatFits(in: .horizontal) {
                ForEach((1...items.count).reversed(), id: \.self) { count in
                    facts(items.prefix(count)).fixedSize()
                }
                facts(items.prefix(1))
            }
            .font(journal.small)
            .foregroundStyle(journal.muted)
            .lineLimit(1)
        }
    }

    private func facts(_ items: ArraySlice<AnyView>) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { Text("·") }
                item
            }
        }
    }

    private func subtitleItems(today: Day, steps: [TaskStep], hasAttachments: Bool, list: TaskList?) -> [AnyView] {
        var items: [AnyView] = []
        if showListName, let list {
            items.append(AnyView(HStack(spacing: 4) {
                StickerShape(kind: list.sticker.shape).fill(journal.sticker(list.sticker.color)).frame(width: 9, height: 9)
                Text(model.displayTitle(list))
            }))
        }
        if model.selection != .myDay, model.queries.isInMyDay(task) {
            items.append(AnyView(Label(L("My Day"), systemImage: "sun.max").labelStyle(.titleAndIcon)))
        }
        if !steps.isEmpty {
            let done = steps.filter(\.isCompleted).count
            items.append(AnyView(Label("\(done)/\(steps.count)", systemImage: "checklist")))
        }
        if let day = task.dueDay {
            let overdue = day < today && !task.isCompleted
            let symbol = task.recurrence != nil ? "repeat" : "calendar"
            items.append(AnyView(
                Label(DateText.day(day, today: today), systemImage: symbol)
                    .foregroundStyle(overdue ? journal.alert : day == today ? journal.inkBlue : journal.muted)
            ))
        }
        if let reminder = task.reminderAt {
            items.append(AnyView(Label(DateText.time(reminder), systemImage: "bell")))
        }
        if !task.note.isEmpty {
            items.append(AnyView(Image(systemName: "note.text")))
        }
        if hasAttachments {
            items.append(AnyView(Image(systemName: "paperclip")))
        }
        for category in task.categories {
            items.append(AnyView(HStack(spacing: 4) {
                Circle().fill(TaskCategory.color(for: category)).frame(width: 7, height: 7)
                Text(TaskCategory.displayName(category))
            }))
        }
        return items
    }
}

