import AppKit
import SwiftUI
import TodoCore

struct AddTaskBar: View {
    static let height: CGFloat = 44
    static let bottomPadding: CGFloat = 18

    @Bindable var model: AppModel
    let container: Container

    @State private var text = ""
    @State private var dueDay: Day?
    @State private var showDatePicker = false
    @State private var ignored: [String] = []
    @State private var drafting: Drafting?
    @Environment(\.journal) private var journal

    private var placeholder: String {
        switch container {
        case .myDay: return L("What will you focus on today?")
        case .planned: return L("Add a task due today")
        case .list(let id):
            if let list = model.store.state.lists[id], !list.isInbox {
                return L("Add a task in “%@”", list.title)
            }
            return L("Add a task")
        default: return L("Add a task")
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            if let drafting {
                DraftCard(
                    model: model, drafting: drafting, text: text,
                    add: addDrafts, readAgain: draft, cancel: escape, close: closeDrafts
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            bar(drafting != nil ? nil : parsed)
        }
        .animation(.snappy(duration: 0.25), value: drafting != nil)
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, Self.bottomPadding)
        .onChange(of: text) {
            if text.isEmpty {
                ignored = []
                closeDrafts()
            } else if drafting?.current == nil {
                closeDrafts()
            }
        }
    }

    private func bar(_ parsed: TaskDraft?) -> some View {
        HStack(spacing: 10) {
            Circle()
                .strokeBorder(text.isEmpty ? journal.muted : journal.inkBlue, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.4]))
                .frame(width: 20, height: 20)
                .frame(width: 24)
            TaskField(
                text: $text,
                placeholder: NSAttributedString(string: placeholder, attributes: [
                    .font: journal.titleFont(15), .foregroundColor: NSColor(journal.muted),
                ]),
                marks: parsed?.spans.map(\.range) ?? [],
                font: journal.bodyFont,
                textColor: NSColor(journal.ink),
                markColor: NSColor(journal.inkBlue).withAlphaComponent(0.24),
                focusRequest: model.focusAddTask,
                onSubmit: submit,
                onCancel: escape
            )
            .testID("add-task-field", value: text)
            if let parsed { chips(parsed) }
            if !text.isEmpty { dueMenu }
            if model.drafter.isReady, !text.isEmpty { aiButton }
            if !text.isEmpty {
                Text("↩")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(journal.muted)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(journal.muted.opacity(0.6), lineWidth: 1))
                    .help(L("Return adds it"))
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .overlay(alignment: .bottom) {
            Rectangle().fill(text.isEmpty ? journal.ink.opacity(0.32) : journal.inkBlue).frame(height: text.isEmpty ? 1.5 : 2)
        }
    }

    private var parsed: TaskDraft? {
        let draft = model.store.draft(from: text, ignoring: ignored)
        return draft.hasDetails ? draft : nil
    }

    private struct Chip {
        let id: String
        let text: String
        let symbol: String
        let phrases: [String]
    }

    private func chipItems(_ parsed: TaskDraft) -> [Chip] {
        func phrases(_ fields: Set<TaskDraft.Span.Field>) -> [String] {
            parsed.spans.filter { fields.contains($0.field) }.map(\.text)
        }
        let today = model.currentDay
        var items: [Chip] = []
        if let reminder = parsed.reminderAt {
            items.append(Chip(id: "reminder", text: DateText.reminder(reminder, today: today), symbol: "bell", phrases: phrases([.day, .time])))
        } else if dueDay == nil, let day = parsed.dueDay, !phrases([.day]).isEmpty {
            items.append(Chip(id: "day", text: DateText.day(day, today: today), symbol: "calendar", phrases: phrases([.day])))
        }
        if let rule = parsed.recurrence {
            items.append(Chip(id: "repeat", text: DateText.recurrence(rule), symbol: "repeat", phrases: phrases([.recurrence])))
        }
        for span in parsed.spans where span.field == .category {
            let name = String(span.text.dropFirst())
            items.append(Chip(id: "tag-\(name)", text: TaskCategory.displayName(name), symbol: "tag", phrases: [span.text]))
        }
        return items
    }

    private func chips(_ parsed: TaskDraft) -> some View {
        HStack(spacing: 6) {
            ForEach(chipItems(parsed), id: \.id) { chip in
                Button {
                    ignored += chip.phrases
                } label: {
                    HStack(spacing: 5) {
                        Label(chip.text, systemImage: chip.symbol)
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .opacity(0.55)
                    }
                    .font(journal.small)
                    .lineLimit(1)
                    .foregroundStyle(journal.ink(on: .blue))
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule(style: .circular).fill(journal.sticker(.blue)))
                    .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(PressableStyle())
                .help(L("Keep “%@” as text", chip.phrases.joined(separator: " ")))
                .testID("chip-\(chip.id)")
            }
        }
        .fixedSize()
        .testID("add-task-chips")
    }

    private var aiButton: some View {
        Button(action: draft) {
            Group {
                if drafting?.asking != nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "sparkles").fontWeight(.semibold)
                }
            }
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(journal.inkBlue)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(drafting?.asking != nil)
        .help(L("Sort it out with AI (⌘↩)"))
        .testID("add-task-ai")
    }

    private var dueMenu: some View {
        Menu {
            Button(L("Due today")) { dueDay = model.currentDay }
            Button(L("Due tomorrow")) { dueDay = model.currentDay.adding(days: 1) }
            Button(L("Due next week")) { dueDay = DateText.nextWeek(from: model.currentDay) }
            Button(L("Pick a date")) { showDatePicker = true }
            if dueDay != nil {
                Divider()
                Button(L("Remove due date")) { dueDay = nil }
            }
        } label: {
            if let dueDay {
                Label(DateText.day(dueDay, today: model.currentDay), systemImage: "calendar")
            } else {
                Image(systemName: "calendar")
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("Add due date"))
        .datePopover(isPresented: $showDatePicker, from: (dueDay ?? model.currentDay).date(hour: 12)) { dueDay = Day($0) }
    }

    private func submit() {
        if drafting != nil { return addDrafts() }
        guard let id = model.store.addTask(title: text, to: container, dueDay: dueDay, ignoring: ignored) else { return }
        clear()
        model.revealTask = id
        if model.store.settings.openDetailOnCreate {
            model.selectedTasks = [id]
        }
    }

    private func addDrafts() {
        guard let drafting, drafting.asking == nil else { return }
        let drafts = drafting.items.map(\.task).filter { !$0.title.isBlank }
        guard !drafts.isEmpty else { return }
        let ids = model.store.addTasks(drafts, to: container)
        closeDrafts()
        clear()
        model.revealTask = ids.first
        model.showToast(L("Added “%@”", drafts.map(\.title).joined(separator: L(", "))))
    }

    private func clear() {
        text = ""
        dueDay = nil
        ignored = []
    }

    private func draft() {
        guard !text.isBlank, drafting?.asking == nil else { return }
        let session = drafting ?? Drafting(drafter: model.drafter)
        drafting = session
        session.read(text)
    }

    private func escape() {
        guard let drafting else { return }
        if drafting.asking != nil, drafting.current != nil {
            drafting.cancel()
        } else {
            closeDrafts()
        }
    }

    private func closeDrafts() {
        drafting?.cancel()
        drafting = nil
    }
}
