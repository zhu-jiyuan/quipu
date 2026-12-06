import AppKit
import SwiftUI
import TodoCore
import UniformTypeIdentifiers

struct DetailView: View {
    @Bindable var model: AppModel
    let task: TodoTask

    private var store: TodoStore { model.store }
    @Environment(\.journal) private var journal

    /// A tear-off memo pad: a punched band on top, the task below.
    var body: some View {
        VStack(spacing: 0) {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(journal.sticker(.sage)))
                for x in stride(from: 10.0, to: size.width, by: 18) {
                    context.fill(Path(ellipseIn: CGRect(x: x - 3, y: size.height / 2 - 3, width: 6, height: 6)),
                                 with: .color(journal.paper))
                }
            }
            .frame(height: 20)
            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: 2000, y: 0))
            }
            .stroke(journal.muted.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            .frame(height: 1)
            .clipped()
            ScrollView {
                VStack(spacing: 10) {
                    titleCard
                    myDayCard
                    planningCard
                    CategoryCard(store: store, task: task)
                    attachmentsCard
                    NoteEditor(store: store, task: task)
                }
                .padding(12)
            }
            footer
        }
        .background(journal.card)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 4))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .padding(.top, 30)
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(maxHeight: .infinity)
        .onDrop(of: [.fileURL], isTargeted: nil, perform: dropFiles)
        .testID("detail-pane")
    }

    // MARK: Title and steps

    private var titleCard: some View {
        DetailCard {
            HStack(alignment: .top, spacing: 10) {
                CompletionSticker(isCompleted: task.isCompleted, seed: task.id) {
                    model.toggleCompleted([task.id])
                }
                .testID("detail-complete")
                CommitTextField(
                    placeholder: "",
                    text: task.title,
                    font: journal.title(21),
                    strikethrough: task.isCompleted,
                    identifier: "detail-title"
                ) { store.setTitle($0, task: task.id) }
                .id("title-\(task.id)")
                StarButton(isOn: task.isImportant, size: 22) { store.toggleImportant([task.id]) }
                    .testID("detail-star")
            }
            .padding(.vertical, 6)
            ForEach(store.state.steps(of: task.id)) { step in
                StepRow(store: store, model: model, step: step)
            }
            AddStepField(store: store, taskID: task.id, hasSteps: !store.state.steps(of: task.id).isEmpty)
                .id("add-step-\(task.id)")
        }
    }

    // MARK: My Day

    private var myDayCard: some View {
        let inMyDay = model.queries.isInMyDay(task)
        return DetailCard {
            HStack(spacing: 0) {
                DetailActionLabel(
                    icon: "sun.max",
                    title: L(inMyDay ? "Added to My Day " : "Add to My Day"),
                    sticker: inMyDay ? .butter : nil
                )
                .contentShape(Rectangle())
                .onTapGesture { if !inMyDay { store.toggleMyDay([task.id]) } }
                .testID("detail-myday")
                if inMyDay {
                    ClearButton(help: L("Remove from My Day")) { store.toggleMyDay([task.id]) }
                        .testID("detail-myday-remove")
                }
            }
        }
    }

    // MARK: Reminder, due date, repeat

    private var planningCard: some View {
        DetailCard {
            ReminderRow(model: model, task: task)
            DueRow(model: model, task: task)
            RepeatRow(model: model, task: task)
        }
    }

    // MARK: Attachments

    private var attachmentsCard: some View {
        DetailCard {
            ForEach(store.state.attachments(of: task.id)) { attachment in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: model.attachmentURL(attachment).path))
                        .resizable()
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(attachment.name).lineLimit(1)
                        Text(ByteCountFormatter.string(fromByteCount: attachment.size, countStyle: .file))
                            .font(journal.small)
                            .foregroundStyle(journal.muted)
                    }
                    Spacer()
                    ClearButton(help: L("Remove file")) { store.removeAttachment(attachment.id) }
                }
                .padding(.leading, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { NSWorkspace.shared.open(model.attachmentURL(attachment)) }
            }
            Button(action: pickFiles) {
                DetailActionLabel(icon: "paperclip", title: L("Add file"), sticker: nil)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .testID("detail-add-file")
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            model.attach(panel.urls, to: task.id)
        }
    }

    private func dropFiles(_ providers: [NSItemProvider]) -> Bool {
        let taskID = task.id
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { model.attach([url], to: taskID) }
            }
        }
        return !providers.isEmpty
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button {
                model.selectedTasks = []
            } label: {
                Image(systemName: "sidebar.right")
            }
            .help(L("Hide detail view"))
            .testID("detail-hide")
            Spacer()
            Text(footerText)
                .font(journal.small)
                .lineLimit(1)
                .testID("detail-footer")
            Spacer()
            Button {
                model.deleteTasks([task.id])
            } label: {
                Image(systemName: "trash")
            }
            .help(L("Delete task"))
            .testID("detail-delete")
        }
        .buttonStyle(.plain)
        .foregroundStyle(journal.muted)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(journal.line).frame(height: 1) }
    }

    private var footerText: String {
        if let completed = task.completedAt {
            return L("Completed %@", completed.formatted(date: .abbreviated, time: .omitted))
        }
        return L("Created %@", task.createdAt.formatted(date: .abbreviated, time: .omitted))
    }
}

// MARK: Building blocks

/// One part of the memo, ruled off from the next.
private struct DetailCard<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.bottom, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(journal.line).frame(height: 1) }
    }
}

/// A row whose round sticker is stuck on when the thing is set, and an empty spot when it is not.
private struct DetailActionLabel: View {
    let icon: String
    let title: String
    let sticker: Sticker.Color?
    var titleColor: Color?
    var subtitle: String?
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 12) {
            IconSticker(
                symbol: icon,
                color: sticker,
                size: 26,
                tilt: stickerTilt(icon, range: 7)
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .foregroundStyle(titleColor ?? (sticker == nil ? journal.muted : journal.ink))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(journal.small).foregroundStyle(journal.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 42)
    }
}

/// A menu that opens from any view. A macOS `Menu` flattens its label to one line of text and an
/// icon, losing the layout, so the real menu sits invisibly on top of the label and takes the click.
private struct RowMenu<Content: View, Label: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let label: Label

    var body: some View {
        label.overlay {
            Menu {
                content
            } label: {
                Text(" ")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(0.011)
        }
    }
}

private struct ClearButton: View {
    let help: String
    let action: () -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11))
                .foregroundStyle(journal.muted)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Text that commits on Return or when focus leaves, and follows outside changes (undo) while not being edited.
struct CommitTextField: View {
    let placeholder: String
    let text: String
    var font: Font = .body
    var strikethrough = false
    var identifier = ""
    let onCommit: (String) -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $draft, axis: .vertical)
            .textFieldStyle(.plain)
            .font(font)
            .strikethrough(strikethrough)
            .focused($focused)
            .testID(identifier)
            .onAppear { draft = text }
            .onChange(of: text) { _, newValue in if !focused { draft = newValue } }
            .onSubmit(commit)
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
    }

    private func commit() {
        if draft != text {
            onCommit(draft)
            // An empty edit is refused by the store, so show the real value again.
            if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft = text }
        }
    }
}

private struct StepRow: View {
    let store: TodoStore
    let model: AppModel
    let step: TaskStep
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 8) {
            CompletionSticker(isCompleted: step.isCompleted, seed: step.id, size: 16) { store.toggleStep(step.id) }
                .testID("step-complete-\(step.title)")
            CommitTextField(
                placeholder: "",
                text: step.title,
                strikethrough: step.isCompleted,
                identifier: "step-title-\(step.title)"
            ) { store.setStepTitle($0, step: step.id) }
            .foregroundStyle(step.isCompleted ? journal.muted : journal.ink)
            .id(step.id)
            Menu {
                Button(L("Promote to task")) { store.promoteStep(step.id) }
                Button(L("Delete step"), role: .destructive) { store.deleteStep(step.id) }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .overlay(alignment: .bottom) { Rectangle().fill(journal.line).frame(height: 1).padding(.leading, 36) }
        .contextMenu {
            Button(L("Promote to task")) { store.promoteStep(step.id) }
            Button(L("Delete step"), role: .destructive) { store.deleteStep(step.id) }
        }
    }
}

private struct AddStepField: View {
    let store: TodoStore
    let taskID: ID
    let hasSteps: Bool
    @Environment(\.journal) private var journal

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus").fontWeight(.bold).foregroundStyle(journal.inkBlue).frame(width: 24)
            TextField(L(hasSteps ? "Next step" : "Add step"), text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .testID("add-step-field")
                .onSubmit {
                    if store.addStep(title: text, task: taskID) != nil {
                        text = ""
                        focused = true  // Keep typing the next one.
                    }
                }
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 38)
    }
}

private struct ReminderRow: View {
    let model: AppModel
    let task: TodoTask
    @Environment(\.journal) private var journal
    @State private var showPicker = false
    @State private var picked = Date()

    private var store: TodoStore { model.store }

    var body: some View {
        HStack(spacing: 0) {
            RowMenu {
                Button("\(L("Later today")) (\(DateText.time(DateText.laterToday())))") {
                    store.setReminder(DateText.laterToday(), task: task.id)
                }
                Button(L("Tomorrow")) {
                    store.setReminder(model.currentDay.adding(days: 1).date(hour: 9), task: task.id)
                }
                Button(L("Next week")) {
                    store.setReminder(DateText.nextWeek(from: model.currentDay).date(hour: 9), task: task.id)
                }
                Divider()
                Button(L("Pick a date & time")) {
                    picked = task.reminderAt ?? DateText.laterToday()
                    showPicker = true
                }
            } label: {
                if let reminder = task.reminderAt {
                    DetailActionLabel(
                        icon: "bell",
                        title: L("Remind me at %@", DateText.time(reminder)),
                        sticker: .pink,
                        titleColor: reminder > Date() ? nil : journal.alert,
                        subtitle: DateText.day(Day(reminder), today: model.currentDay)
                    )
                } else {
                    DetailActionLabel(icon: "bell", title: L("Remind me"), sticker: nil)
                }
            }
            .testID("detail-remind")
            if task.reminderAt != nil {
                ClearButton(help: L("Remove reminder")) { store.setReminder(nil, task: task.id) }
                    .testID("detail-remind-clear")
            }
        }
        .popover(isPresented: $showPicker) {
            VStack(spacing: 8) {
                DatePicker("", selection: $picked, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Button(L("Save")) {
                    store.setReminder(picked, task: task.id)
                    showPicker = false
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }
}

private struct DueRow: View {
    let model: AppModel
    let task: TodoTask
    @Environment(\.journal) private var journal
    @State private var showPicker = false
    @State private var picked = Date()

    private var store: TodoStore { model.store }

    var body: some View {
        HStack(spacing: 0) {
            RowMenu {
                Button(L("Today")) { store.setDueDay(model.currentDay, tasks: [task.id]) }
                Button(L("Tomorrow")) { store.setDueDay(model.currentDay.adding(days: 1), tasks: [task.id]) }
                Button(L("Next week")) { store.setDueDay(DateText.nextWeek(from: model.currentDay), tasks: [task.id]) }
                Divider()
                Button(L("Pick a date")) {
                    picked = task.dueDay?.date() ?? Date()
                    showPicker = true
                }
            } label: {
                if let day = task.dueDay {
                    DetailActionLabel(
                        icon: "calendar",
                        title: L("Due %@", DateText.day(day, today: model.currentDay)),
                        sticker: .blue,
                        titleColor: day < model.currentDay && !task.isCompleted ? journal.alert : nil
                    )
                } else {
                    DetailActionLabel(icon: "calendar", title: L("Add due date"), sticker: nil)
                }
            }
            .testID("detail-due")
            if task.dueDay != nil {
                ClearButton(help: L("Remove due date")) { store.setDueDay(nil, tasks: [task.id]) }
                    .testID("detail-due-clear")
            }
        }
        .popover(isPresented: $showPicker) {
            VStack(spacing: 8) {
                DatePicker("", selection: $picked, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Button(L("Save")) {
                    store.setDueDay(Day(picked), tasks: [task.id])
                    showPicker = false
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }
}

private struct RepeatRow: View {
    let model: AppModel
    let task: TodoTask
    @State private var showCustom = false

    private var store: TodoStore { model.store }

    var body: some View {
        HStack(spacing: 0) {
            RowMenu {
                Button(L("Daily")) { store.setRecurrence(.daily, task: task.id) }
                Button(L("Weekdays")) { store.setRecurrence(.weekdaysOnly, task: task.id) }
                Button(L("Weekly")) { store.setRecurrence(.weekly, task: task.id) }
                Button(L("Monthly")) { store.setRecurrence(.monthly, task: task.id) }
                Button(L("Yearly")) { store.setRecurrence(.yearly, task: task.id) }
                Divider()
                Button(L("Custom")) { showCustom = true }
            } label: {
                if let rule = task.recurrence {
                    DetailActionLabel(icon: "repeat", title: DateText.recurrence(rule), sticker: .sage)
                } else {
                    DetailActionLabel(icon: "repeat", title: L("Repeat"), sticker: nil)
                }
            }
            .testID("detail-repeat")
            if task.recurrence != nil {
                ClearButton(help: L("Never repeat")) { store.setRecurrence(nil, task: task.id) }
                    .testID("detail-repeat-clear")
            }
        }
        .popover(isPresented: $showCustom) {
            CustomRecurrencePicker(initial: task.recurrence ?? .weekly) { rule in
                if let rule { store.setRecurrence(rule, task: task.id) }
                showCustom = false
            }
        }
    }
}

private struct CustomRecurrencePicker: View {
    let finish: (Recurrence?) -> Void
    @State private var interval: Int
    @State private var unit: RecurrenceUnit
    @State private var weekdays: Set<Int>

    init(initial: Recurrence, finish: @escaping (Recurrence?) -> Void) {
        self.finish = finish
        _interval = State(initialValue: initial.interval)
        _unit = State(initialValue: initial.unit)
        _weekdays = State(initialValue: initial.weekdays)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Repeat every...")).font(.headline)
            HStack {
                Stepper(value: $interval, in: 1...365) {
                    Text("\(interval)").monospacedDigit().frame(minWidth: 28)
                }
                Picker("", selection: $unit) {
                    ForEach(RecurrenceUnit.allCases, id: \.self) { Text(L($0.rawValue)).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            if unit == .week {
                HStack(spacing: 4) {
                    ForEach(orderedWeekdays, id: \.self) { weekday in
                        Toggle(Calendar.current.veryShortWeekdaySymbols[weekday - 1], isOn: Binding(
                            get: { weekdays.contains(weekday) },
                            set: { isOn in
                                if isOn { weekdays.insert(weekday) } else { weekdays.remove(weekday) }
                            }
                        ))
                        .toggleStyle(.button)
                    }
                }
            }
            HStack {
                Spacer()
                Button(L("Cancel")) { finish(nil) }
                Button(L("Save")) {
                    finish(Recurrence(unit: unit, interval: interval, weekdays: unit == .week ? weekdays : []))
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 300)
    }

    private var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }
}

private struct CategoryCard: View {
    let store: TodoStore
    let task: TodoTask

    var body: some View {
        DetailCard {
            RowMenu {
                ForEach(TaskCategory.allCases, id: \.self) { category in
                    Button {
                        toggle(category.rawValue)
                    } label: {
                        if task.categories.contains(category.rawValue) {
                            Label(L(category.rawValue), systemImage: "checkmark")
                        } else {
                            Text(L(category.rawValue))
                        }
                    }
                }
            } label: {
                if task.categories.isEmpty {
                    DetailActionLabel(icon: "tag", title: L("Pick a category"), sticker: nil)
                } else {
                    DetailActionLabel(
                        icon: "tag",
                        title: task.categories.map(TaskCategory.displayName).joined(separator: ", "),
                        sticker: .coral
                    )
                }
            }
            .testID("detail-category")
        }
    }

    private func toggle(_ name: String) {
        var categories = task.categories
        if let index = categories.firstIndex(of: name) {
            categories.remove(at: index)
        } else {
            categories.append(name)
        }
        store.setCategories(categories, task: task.id)
    }
}

/// A sticky note on the memo. Saves as you type; keystrokes coalesce into one undo step in the store.
private struct NoteEditor: View {
    let store: TodoStore
    let task: TodoTask
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(L("Add note"))
                    .foregroundStyle(journal.ink(on: .butter).opacity(0.7))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .scrollContentBackground(.hidden)
                .foregroundStyle(journal.ink(on: .butter))
                .focused($focused)
                .padding(.horizontal, 7)
                .padding(.vertical, 10)
                .frame(minHeight: 110)
                .testID("detail-note")
        }
        .background(journal.sticker(.butter))
        .shadow(color: .black.opacity(journal.stickers ? 0.12 : 0), radius: 0, x: 2, y: 3)
        .rotationEffect(.degrees(journal.stickers ? -0.8 : 0))
        .padding(.top, 6)
        .onAppear { text = task.note }
        .onChange(of: task.id) { text = task.note }
        .onChange(of: task.note) { _, newValue in if !focused { text = newValue } }
        .onChange(of: text) { _, newValue in
            if newValue != task.note { store.setNote(newValue, task: task.id) }
        }
    }
}
