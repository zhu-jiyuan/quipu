import SwiftUI
import TodoCore

/// A draft as the card edits it. Steps keep their identity while they are typed, inserted and
/// removed, and AI's latest changes stay marked until the person edits them.
struct DraftItem: Identifiable {
    enum Field { case title, day, reminder, repeats, list, important, note }

    struct Step: Identifiable {
        var id = UUID()
        var text: String
        var changed = false
    }

    var id = UUID()
    /// Everything but the steps, which are in `steps`.
    var draft: TaskDraft
    var steps: [Step]
    var changed: Set<Field> = []
    /// Made by AI's last change, not just changed by it.
    var isNew = false

    init(_ draft: TaskDraft) {
        self.draft = draft
        self.draft.steps = []
        steps = draft.steps.map { Step(text: $0) }
    }

    var task: TaskDraft {
        var task = draft
        task.steps = steps.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return task
    }

    /// AI's answer to a change, marked where it differs from the drafts it was asked to change.
    static func marked(_ drafts: [TaskDraft], from old: [DraftItem]) -> [DraftItem] {
        var unmatched = old
        return drafts.enumerated().map { index, draft in
            var item = DraftItem(draft)
            // The same title, or else the same place when nothing was added or taken away.
            let match = unmatched.firstIndex { $0.draft.title == draft.title }
                ?? (drafts.count == old.count ? unmatched.firstIndex { $0.id == old[index].id } : nil)
            guard let match else {
                item.isNew = true
                return item
            }
            let before = unmatched.remove(at: match)
            let was = before.draft
            item.id = before.id
            let differs: [(Field, Bool)] = [
                (.title, draft.title != was.title), (.day, draft.dueDay != was.dueDay),
                (.reminder, draft.reminderAt != was.reminderAt), (.repeats, draft.recurrence != was.recurrence),
                (.list, draft.listID != was.listID), (.important, draft.isImportant != was.isImportant),
                (.note, draft.note != was.note),
            ]
            item.changed = Set(differs.filter(\.1).map(\.0))
            var oldSteps = before.task.steps
            var oldIDs = before.steps.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.id)
            for index in item.steps.indices {
                if let same = oldSteps.firstIndex(of: item.steps[index].text) {
                    oldSteps.remove(at: same)
                    item.steps[index].id = oldIDs.remove(at: same)
                } else {
                    item.steps[index].changed = true
                }
            }
            return item
        }
    }
}

/// What AI made of the add field's text while the person looks it over, edits it and asks for changes.
/// Each answer is a version, so a change that went wrong can be taken back.
@Observable
final class Drafting {
    struct Version {
        /// The text it was read from.
        var source: String
        var items: [DraftItem]
        /// What AI said it changed.
        var summary = ""
    }

    private(set) var versions: [Version] = []
    /// What is being asked, while a request runs.
    private(set) var asking: String?
    private(set) var failure: String?
    /// The change being typed for AI.
    var change = ""
    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var again: (() -> Void)?

    init(model: AppModel) {
        self.model = model
    }

    var current: Version? { versions.last }

    /// The person's own edits change the version on screen; only AI's answers make new ones.
    var items: [DraftItem] {
        get { versions.last?.items ?? [] }
        set { if !versions.isEmpty { versions[versions.count - 1].items = newValue } }
    }

    func read(_ text: String) {
        ask(L("Reading your text…")) { model in
            let reply = try await model.draftTasks(from: text)
            guard !reply.drafts.isEmpty else { throw OpenAIDrafter.Failure(message: L("Found nothing to add.")) }
            return Version(source: text, items: reply.drafts.map(DraftItem.init))
        }
    }

    func revise(_ change: String) {
        let change = change.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let current, asking == nil, !change.isEmpty else { return }
        ask(L("Making your change…")) { [weak self] model in
            let reply = try await model.draftTasks(from: current.source, revising: (current.items.map(\.task), change))
            if self?.change.trimmingCharacters(in: .whitespacesAndNewlines) == change { self?.change = "" }
            return Version(source: current.source, items: DraftItem.marked(reply.drafts, from: current.items), summary: reply.summary)
        }
    }

    private func ask(_ what: String, _ work: @escaping (AppModel) async throws -> Version) {
        request?.cancel()
        asking = what
        failure = nil
        again = { [weak self] in self?.ask(what, work) }
        request = Task { @MainActor [model] in
            do {
                let version = try await work(model)
                guard !Task.isCancelled else { return }
                versions.append(version)
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
            asking = nil
        }
    }

    /// Stops the request; the drafts on screen stay.
    func cancel() {
        request?.cancel()
        request = nil
        asking = nil
    }

    func retry() { again?() }

    func undo() {
        guard versions.count > 1, asking == nil else { return }
        versions.removeLast()
        failure = nil
    }

    func edit(_ id: DraftItem.ID, _ change: (inout DraftItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    func remove(_ id: DraftItem.ID) {
        items.removeAll { $0.id == id }
    }

    /// A step left empty goes, as in a list.
    func dropEmptyStep(_ id: DraftItem.Step.ID) {
        guard let index = items.firstIndex(where: { $0.steps.contains { $0.id == id } }) else { return }
        items[index].steps.removeAll { $0.id == id && $0.text.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

enum DraftFocus: Hashable {
    case title(DraftItem.ID), step(DraftItem.Step.ID), note(DraftItem.ID), change
}

/// The drafts above the add field: edit any of them in place, or tell AI what to change.
struct DraftCard: View {
    @Bindable var model: AppModel
    @Bindable var drafting: Drafting
    /// The add field's text now, to tell when the drafts came from something else.
    let text: String
    let add: () -> Void
    let readAgain: () -> Void
    let cancel: () -> Void
    let close: () -> Void
    @FocusState private var focus: DraftFocus?
    @State private var height: CGFloat = 0
    @Environment(\.journal) private var journal

    private var items: [DraftItem] { drafting.items }
    private var busy: Bool { drafting.asking != nil }
    private var stale: Bool { !busy && (drafting.current.map { $0.source != text } ?? false) }

    private var suggestions: [String] {
        var list: [String] = []
        if items.count > 1 { list.append(L("Make it one task")) }
        if items.contains(where: { $0.draft.dueDay != nil && $0.draft.reminderAt == nil }) { list.append(L("Add a reminder")) }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let failure = drafting.failure {
                HStack(spacing: 10) {
                    Text(failure).foregroundStyle(journal.alert).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button(L("Try again"), action: drafting.retry).testID("task-drafts-retry")
                }
                .font(journal.small)
            }
            if stale, !items.isEmpty {
                HStack(spacing: 10) {
                    Text(L("The text has changed since these were read."))
                    Spacer(minLength: 0)
                    Button(L("Read again") + " ⌘↩", action: readAgain).controlSize(.small)
                }
                .font(journal.small)
                .foregroundStyle(journal.ink(on: .butter))
                .padding(.leading, 10)
                .padding(.trailing, 5)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(journal.sticker(.butter)))
                .testID("task-drafts-stale")
            }
            if let summary = drafting.current?.summary, !summary.isEmpty, !busy {
                Text(summary)
                    .font(journal.small)
                    .foregroundStyle(journal.inkBlue)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(journal.inkBlue.opacity(0.08)))
                    .transition(.opacity)
                    .testID("task-drafts-summary", value: summary)
            }
            if items.isEmpty, busy { Skeleton() }
            if !items.isEmpty {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            DraftBlock(
                                model: model, drafting: drafting, item: item, index: index, removable: items.count > 1,
                                focus: $focus, add: add
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(height, 380))
                .disabled(busy)
                .opacity(busy ? 0.5 : stale ? 0.65 : 1)
            }
            if drafting.current != nil {
                changeBox
                footer
            }
        }
        .padding(14)
        .labelSticker(cornerRadius: 18)
        .animation(.snappy(duration: 0.25), value: items.map(\.id))
        .animation(.snappy(duration: 0.25), value: busy)
        .onChange(of: focus) { old, _ in
            if case .step(let id)? = old { drafting.dropEmptyStep(id) }
        }
        .testID("task-drafts")
    }

    private var header: some View {
        HStack(spacing: 8) {
            if busy {
                ProgressView().controlSize(.small)
            } else if drafting.failure != nil, items.isEmpty {
                Image(systemName: "exclamationmark.circle").foregroundStyle(journal.alert)
            } else {
                Image(systemName: "sparkles").foregroundStyle(journal.inkBlue)
            }
            Text(drafting.asking ?? (items.isEmpty ? L("Couldn’t turn this into tasks") : L("Here’s what AI made of it")))
                .font(journal.title(15))
                .foregroundStyle(journal.ink)
            if busy {
                // Esc reaches this wherever the focus is, even with the drafts disabled.
                Button(L("Esc to cancel"), action: cancel)
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .testID("task-drafts-cancel")
            } else if !items.isEmpty {
                Text(L("Click any text to change it"))
            }
            Spacer(minLength: 6)
            if drafting.versions.count > 1, !busy {
                Button(action: drafting.undo) {
                    Label(L("Undo this change"), systemImage: "arrow.uturn.backward")
                }
                .controlSize(.small)
                .testID("task-drafts-undo")
            }
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .help(L("Close"))
                .testID("task-drafts-close")
        }
        .font(journal.small)
        .foregroundStyle(journal.muted)
    }

    private var changeBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !suggestions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(suggestions.enumerated()), id: \.element) { index, suggestion in
                        Button { drafting.revise(suggestion) } label: {
                            Label(suggestion, systemImage: "sparkles")
                                .font(journal.small)
                                .foregroundStyle(journal.inkBlue)
                                .padding(.horizontal, 9)
                                .frame(height: 22)
                                .background(Capsule().strokeBorder(journal.inkBlue.opacity(0.35)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(busy)
                        .testID("draft-suggestion-\(index)")
                    }
                }
            }
            HStack(spacing: 8) {
                TextField(L("Anything to change? Tell AI"), text: $drafting.change)
                    .textFieldStyle(.plain)
                    .focused($focus, equals: .change)
                    .onSubmit { drafting.revise(drafting.change) }
                    .onExitCommand {
                        if !drafting.change.isEmpty { drafting.change = "" } else { focus = nil; model.focusAddTask += 1 }
                    }
                    .testID("draft-change", value: drafting.change)
                Button { drafting.revise(drafting.change) } label: {
                    Image(systemName: "arrow.up")
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(journal.inkBlue))
                }
                .buttonStyle(PressableStyle())
                .disabled(busy || drafting.change.trimmingCharacters(in: .whitespaces).isEmpty)
                .help(L("Send to AI"))
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(journal.paper.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(journal.ink.opacity(0.15)))
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(L("↩ Add   ⌘↩ Read again   Esc Close"))
                .font(journal.small)
                .foregroundStyle(journal.muted)
                .lineLimit(1)
            Spacer(minLength: 6)
            Button(L("Cancel"), action: close)
            Button(action: add) { Text(L("Add")).fontWeight(.semibold) }
                .buttonStyle(.borderedProminent)
                .tint(journal.inkBlue)
                .disabled(busy || items.isEmpty)
                .testID("task-drafts-add")
        }
    }
}

/// One draft: its title, day and facts, steps and note, each editable where it is.
private struct DraftBlock: View {
    let model: AppModel
    let drafting: Drafting
    let item: DraftItem
    let index: Int
    let removable: Bool
    var focus: FocusState<DraftFocus?>.Binding
    let add: () -> Void
    @State private var noteOpen = false
    @State private var showPicker = false
    @State private var picked = Date()
    @Environment(\.journal) private var journal

    private var draft: TaskDraft { item.draft }
    private var today: Day { model.currentDay }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .strokeBorder(journal.muted, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2]))
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    TextField(L("Title"), text: text(\.draft.title, clearing: .title), axis: .vertical)
                        .fontWeight(.semibold)
                        .focused(focus, equals: .title(item.id))
                        .onSubmit(add)
                        .onExitCommand(perform: leave)
                        .marked(item.changed.contains(.title))
                        .testID("draft-title-\(index)", value: draft.title)
                    if item.isNew {
                        Text(L("Changed by AI"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(journal.inkBlue))
                            .testID("draft-new-\(index)")
                    }
                    Button { edit(clearing: .important) { $0.draft.isImportant.toggle() } } label: {
                        Image(systemName: draft.isImportant ? "star.fill" : "star")
                            .foregroundStyle(draft.isImportant ? journal.sticker(.coral) : journal.muted)
                    }
                    .buttonStyle(PressableStyle())
                    .marked(item.changed.contains(.important))
                    .help(L("Mark as important"))
                    .testID("draft-star-\(index)")
                    if removable {
                        Button { drafting.remove(item.id) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                            .buttonStyle(.plain)
                            .foregroundStyle(journal.muted)
                            .help(L("Remove"))
                            .testID("draft-remove-\(index)")
                    }
                }
                facts
                ForEach(item.steps) { step in
                    HStack(spacing: 8) {
                        Circle().strokeBorder(journal.muted, lineWidth: 1.2).frame(width: 11, height: 11)
                        TextField(L("Step"), text: stepText(step.id))
                            .focused(focus, equals: .step(step.id))
                            .onSubmit { submitStep(step.id) }
                            .onExitCommand(perform: leave)
                            .marked(step.changed)
                            .testID("draft-step-\(index)-\(item.steps.firstIndex { $0.id == step.id } ?? 0)", value: step.text)
                        Button { removeStep(step.id) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                            .buttonStyle(.plain)
                            .foregroundStyle(journal.muted.opacity(0.8))
                            .help(L("Delete step"))
                    }
                }
                if !draft.note.isEmpty || noteOpen {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "note.text").font(journal.small).foregroundStyle(journal.muted)
                        TextField(L("Note"), text: text(\.draft.note, clearing: .note), axis: .vertical)
                            .focused(focus, equals: .note(item.id))
                            .onExitCommand(perform: leave)
                            .marked(item.changed.contains(.note))
                            .testID("draft-note-\(index)", value: draft.note)
                    }
                }
                HStack(spacing: 14) {
                    Button { insertStep(after: item.steps.last?.id) } label: { Label(L("Step"), systemImage: "plus") }
                        .testID("draft-add-step-\(index)")
                    if draft.note.isEmpty, !noteOpen {
                        Button {
                            noteOpen = true
                            focusSoon(.note(item.id))
                        } label: { Label(L("Note"), systemImage: "plus") }
                    }
                }
                .buttonStyle(.plain)
                .font(journal.small)
                .foregroundStyle(journal.inkBlue)
            }
        }
        .textFieldStyle(.plain)
        .font(journal.body)
        .foregroundStyle(journal.ink)
        .padding(.vertical, 9)
        .padding(.leading, 11)
        .padding(.trailing, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(journal.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(journal.ink.opacity(0.1)))
    }

    private var facts: some View {
        HStack(spacing: 8) {
            Menu {
                Button(L("Today")) { setDay(today) }
                Button(L("Tomorrow")) { setDay(today.adding(days: 1)) }
                Button(L("Next week")) { setDay(DateText.nextWeek(from: today)) }
                Button(L("Pick a date")) {
                    picked = (draft.dueDay ?? today).date(hour: 12)
                    showPicker = true
                }
                if draft.dueDay != nil {
                    Divider()
                    Button(L("Remove due date")) { setDay(nil) }
                }
            } label: {
                Label(draft.dueDay.map { DateText.day($0, today: today) } ?? L("No date"), systemImage: "calendar")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .controlSize(.small)
            .fixedSize()
            .marked(item.changed.contains(.day))
            .help(L("Change the day"))
            .testID("draft-day-\(index)")
            .popover(isPresented: $showPicker) {
                VStack(spacing: 8) {
                    DatePicker("", selection: $picked, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                    Button(L("Save")) {
                        setDay(Day(picked))
                        showPicker = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .padding()
            }
            if let reminder = draft.reminderAt {
                Label(DateText.reminder(reminder, today: today), systemImage: "bell").marked(item.changed.contains(.reminder))
            }
            if let rule = draft.recurrence {
                Label(DateText.recurrence(rule), systemImage: "repeat").marked(item.changed.contains(.repeats))
            }
            if let list = draft.listID.flatMap({ model.store.state.lists[$0] }) {
                HStack(spacing: 4) {
                    StickerShape(kind: list.sticker.shape).fill(journal.sticker(list.sticker.color)).frame(width: 9, height: 9)
                    Text(model.displayTitle(list))
                }
                .marked(item.changed.contains(.list))
            }
            ForEach(draft.categories, id: \.self) { Label(TaskCategory.displayName($0), systemImage: "tag") }
        }
        .font(journal.small)
        .foregroundStyle(journal.muted)
        .lineLimit(1)
    }

    // MARK: Editing

    private func edit(clearing field: DraftItem.Field? = nil, _ change: (inout DraftItem) -> Void) {
        drafting.edit(item.id) { item in
            change(&item)
            if let field { item.changed.remove(field) }
        }
    }

    /// Read from the session, not from `item`, so a binding outliving its draft reads nothing stale.
    private func text(_ path: WritableKeyPath<DraftItem, String>, clearing field: DraftItem.Field) -> Binding<String> {
        let id = item.id
        return Binding(
            get: { drafting.items.first { $0.id == id }?[keyPath: path] ?? "" },
            set: { value in edit(clearing: field) { $0[keyPath: path] = value } }
        )
    }

    private func stepText(_ stepID: DraftItem.Step.ID) -> Binding<String> {
        let id = item.id
        return Binding(
            get: { drafting.items.first { $0.id == id }?.steps.first { $0.id == stepID }?.text ?? "" },
            set: { value in
                edit { item in
                    guard let index = item.steps.firstIndex(where: { $0.id == stepID }) else { return }
                    item.steps[index].text = value
                    item.steps[index].changed = false
                }
            }
        )
    }

    private func insertStep(after stepID: DraftItem.Step.ID?) {
        let step = DraftItem.Step(text: "")
        edit { item in
            let index = item.steps.firstIndex { $0.id == stepID }.map { $0 + 1 } ?? item.steps.count
            item.steps.insert(step, at: index)
        }
        focusSoon(.step(step.id))
    }

    private func removeStep(_ stepID: DraftItem.Step.ID) {
        edit { $0.steps.removeAll { $0.id == stepID } }
    }

    /// Return starts the next step; on an empty one it ends the list, as in a checklist.
    private func submitStep(_ stepID: DraftItem.Step.ID) {
        if item.steps.first(where: { $0.id == stepID })?.text.trimmingCharacters(in: .whitespaces).isEmpty == true {
            removeStep(stepID)
            leave()
        } else {
            insertStep(after: stepID)
        }
    }

    /// A field that has just been inserted takes focus only once it is on screen.
    private func focusSoon(_ field: DraftFocus) {
        DispatchQueue.main.async { focus.wrappedValue = field }
    }

    private func leave() {
        focus.wrappedValue = nil
        model.focusAddTask += 1
    }

    /// A reminder on the draft's day moves with it; without a day there is nothing to remind or repeat on.
    private func setDay(_ day: Day?) {
        let calendar = model.store.calendar
        edit { item in
            if let reminder = item.draft.reminderAt {
                if let day, item.draft.dueDay == Day(reminder, calendar: calendar) {
                    let time = calendar.dateComponents([.hour, .minute], from: reminder)
                    item.draft.reminderAt = day.date(calendar: calendar, hour: time.hour ?? 9, minute: time.minute ?? 0)
                } else if day == nil {
                    item.draft.reminderAt = nil
                }
            }
            if day == nil { item.draft.recurrence = nil }
            item.draft.dueDay = day
            item.changed.subtract([.day, .reminder, .repeats])
        }
    }
}

/// Where the drafts will be, while AI reads.
private struct Skeleton: View {
    @State private var dim = false
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array([0.46, 0.28, 0.62, 0.54].enumerated()), id: \.offset) { index, width in
                GeometryReader { proxy in
                    Capsule()
                        .fill(journal.ink.opacity(index == 0 ? 0.12 : 0.07))
                        .frame(width: proxy.size.width * width)
                }
                .frame(height: index == 0 ? 11 : 8)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(journal.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(journal.ink.opacity(0.08)))
        .opacity(dim ? 0.45 : 1)
        .animation(.easeInOut(duration: 0.8).repeatForever(), value: dim)
        .onAppear { dim = true }
        .accessibilityHidden(true)
    }
}

private extension View {
    /// AI's tint on what its last change touched.
    func marked(_ isOn: Bool) -> some View {
        modifier(Marked(isOn: isOn))
    }
}

private struct Marked: ViewModifier {
    let isOn: Bool
    @Environment(\.journal) private var journal

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 3)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(isOn ? journal.inkBlue.opacity(0.16) : .clear))
    }
}
