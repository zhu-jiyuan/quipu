import SwiftUI
import TodoCore

struct TaskRow: View {
    @Bindable var model: AppModel
    let task: TodoTask
    var showListName = true

    private var store: TodoStore { model.store }

    var body: some View {
        HStack(spacing: 10) {
            CompletionCircle(isCompleted: task.isCompleted, tint: model.theme(of: model.selection).accent) {
                model.toggleCompleted([task.id])
            }
            .testID("complete-\(task.title)")
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                    .lineLimit(2)
                    .testID("task-title-\(task.title)")
                subtitle
            }
            Spacer(minLength: 6)
            StarButton(isOn: task.isImportant, tint: model.theme(of: model.selection).accent) {
                store.toggleImportant([task.id])
            }
            .testID("star-\(task.title)")
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    /// One line of facts about the task, in the order: where, then when, then what's attached.
    @ViewBuilder private var subtitle: some View {
        let today = model.currentDay
        let steps = store.state.steps(of: task.id)
        let hasAttachments = !store.state.attachments(of: task.id).isEmpty
        let list = store.state.lists[task.listID]
        let items = subtitleItems(today: today, steps: steps, hasAttachments: hasAttachments, list: list)
        if !items.isEmpty {
            HStack(spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    if index > 0 { Text("·").foregroundStyle(.secondary) }
                    item
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func subtitleItems(today: Day, steps: [TaskStep], hasAttachments: Bool, list: TaskList?) -> [AnyView] {
        var items: [AnyView] = []
        if showListName, let list {
            items.append(AnyView(Text(model.displayTitle(list))))
        }
        if model.selection != .myDay, model.queries.isInMyDay(task) {
            items.append(AnyView(Label(L("My Day"), systemImage: "sun.max").labelStyle(.titleAndIcon)))
        }
        if !steps.isEmpty {
            let done = steps.filter(\.isCompleted).count
            items.append(AnyView(Text("\(done) / \(steps.count)")))
        }
        if let day = task.dueDay {
            let overdue = day < today && !task.isCompleted
            let symbol = task.recurrence != nil ? "repeat" : "calendar"
            items.append(AnyView(
                Label(DateText.day(day, today: today), systemImage: symbol)
                    .foregroundStyle(overdue ? Color.red : day == today ? Color.blue : Color.secondary)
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
            items.append(AnyView(
                Text(TaskCategory.displayName(category)).foregroundStyle(TaskCategory.color(for: category))
            ))
        }
        return items
    }
}

struct CompletionCircle: View {
    let isCompleted: Bool
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: isCompleted ? "checkmark.circle.fill" : hovering ? "checkmark.circle" : "circle")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(isCompleted || hovering ? tint : Color.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(L(isCompleted ? "Mark as not completed" : "Mark as completed"))
    }
}

struct StarButton: View {
    let isOn: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "star.fill" : "star")
                .font(.system(size: 15))
                .foregroundStyle(isOn ? tint : Color.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L(isOn ? "Remove importance" : "Mark as important"))
    }
}
