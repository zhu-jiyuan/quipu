import AppKit
import Observation
import SwiftUI
import TodoCore

/// View state that sits on top of the document: what is selected, searched and focused.
@Observable
final class AppModel {
    let store: TodoStore
    let dataDirectory: URL

    var selection: Container = .myDay {
        didSet { if selection != oldValue { selectedTasks = [] ; search = "" } }
    }
    var selectedTasks: Set<ID> = []
    var search = ""
    var showSuggestions = false
    var showSidebar = true
    var showRecap = false
    var stayInFront = false

    /// Bumped by menu commands. Views watch these to move keyboard focus.
    var focusAddTask = 0
    var focusSearch = 0

    var renamingList: ID?
    /// The group whose card for its name, colour and icon is open.
    var editingGroup: ID?
    var makingGroup = false
    /// Set while the new-list card is open in the sidebar; holds the group the list will go into.
    var newListGroup: ID??

    /// Tasks just ticked off: they look done but stay where they are for a moment, so the tick can be
    /// seen and a mistaken click taken back with another.
    private(set) var completing: Set<ID> = []
    /// A task the task pane should scroll to, such as one just added.
    var revealTask: ID?
    /// The note at the bottom of the window after a deletion, with a way to take it back.
    private(set) var toast: Toast?

    struct Toast: Identifiable {
        let id = UUID()
        let message: String
        /// The document right after the change. Once it moves on, Undo would undo something else.
        let state: TodoState
    }

    /// Updated on day change, so everything date-derived re-renders at midnight.
    private(set) var currentDay: Day

    init(store: TodoStore, dataDirectory: URL) {
        self.store = store
        self.dataDirectory = dataDirectory
        self.currentDay = store.today
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refreshDay()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshDay()
        }
        cleanOrphanedAttachments()
    }

    private func refreshDay() { currentDay = store.today }

    var queries: Queries {
        _ = currentDay
        return store.queries
    }

    /// Clicking a sidebar row always shows that list, even if it is already selected behind a search.
    func open(_ container: Container) {
        selection = container
        search = ""
    }

    var isSearching: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The detail pane follows a single selection.
    var detailTask: TodoTask? {
        guard selectedTasks.count == 1, let id = selectedTasks.first else { return nil }
        return store.state.tasks[id]
    }

    // MARK: Actions that need UI around them

    func title(of container: Container) -> String {
        switch container {
        case .myDay: return L("My Day")
        case .important: return L("Important")
        case .planned: return L("Planned")
        case .all: return L("All")
        case .completed: return L("Completed")
        case .list(let id): return store.state.lists[id].map(displayTitle) ?? ""
        }
    }

    func displayTitle(_ list: TaskList) -> String {
        list.isInbox ? L("Tasks") : list.title
    }

    /// Opens the new-list card, where the list gets its name and sticker.
    func newList(group: ID? = nil) {
        showSidebar = true
        newListGroup = .some(group)
    }

    func createList(title: String, sticker: Sticker) {
        guard case .some(let group) = newListGroup else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let id = store.createList(title: trimmed, group: group, sticker: sticker)
        newListGroup = nil
        selection = .list(id)
    }

    func newGroup() {
        makingGroup = true
    }

    func toggleCompleted(_ ids: [ID]) {
        let completes = ids.compactMap { store.state.tasks[$0] }.contains { !$0.isCompleted }
        completing.subtract(ids)
        store.toggleCompleted(ids)
        if completes { playCompletionSound() }
    }

    /// A click on a task's circle: ticks it now and moves it to the completed ones a moment later.
    func tickOff(_ id: ID) {
        guard let task = store.state.tasks[id] else { return }
        if completing.remove(id) != nil { return }
        guard !task.isCompleted else { return store.toggleCompleted([id]) }
        completing.insert(id)
        playCompletionSound()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.completing.remove(id) != nil, self.store.state.tasks[id]?.isCompleted == false else { return }
            self.store.toggleCompleted([id])
        }
    }

    func looksCompleted(_ task: TodoTask) -> Bool {
        task.isCompleted || completing.contains(task.id)
    }

    private func playCompletionSound() {
        if store.settings.playCompletionSound { NSSound(named: "Glass")?.play() }
    }

    func showToast(_ message: String) {
        let toast = Toast(message: message, state: store.state)
        self.toast = toast
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.toast?.id == toast.id { self?.toast = nil }
        }
    }

    func dismissToast() { toast = nil }

    /// Called on every document change: a toast's Undo only makes sense until something else changes.
    func documentChanged() {
        if let toast, toast.state != store.state { self.toast = nil }
    }

    func undoFromToast() {
        toast = nil
        store.undo()
    }

    /// `ids` default to the current selection, which is what menu commands act on.
    func deleteTasks(_ ids: [ID]? = nil) {
        let ids = ids ?? Array(selectedTasks)
        guard !ids.isEmpty else { return }
        let message: String
        if ids.count == 1, let task = store.state.tasks[ids[0]] {
            message = L("“%@” will be permanently deleted.", task.title)
        } else {
            message = L("%d tasks will be permanently deleted.", ids.count)
        }
        let done = ids.count == 1 ? L("Deleted “%@”", store.state.tasks[ids[0]]?.title ?? "") : L("Deleted %d tasks", ids.count)
        confirm(message, action: ids.count == 1 ? L("Delete task") : L("Delete %d tasks", ids.count)) {
            self.selectedTasks.subtract(ids)
            self.store.deleteTasks(ids)
            self.showToast(done)
        }
    }

    func deleteList(_ id: ID) {
        guard let list = store.state.lists[id], !list.isInbox else { return }
        confirm(L("“%@” and all its tasks will be permanently deleted.", list.title), action: L("Delete list")) {
            if self.selection == .list(id) { self.selection = .myDay }
            self.store.deleteList(id)
            self.showToast(L("Deleted “%@”", list.title))
        }
    }

    private func confirm(_ message: String, action: String, perform: @escaping () -> Void) {
        guard store.settings.confirmBeforeDeleting else { return perform() }
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = .warning
        let delete = alert.addButton(withTitle: action)
        delete.hasDestructiveAction = true
        alert.addButton(withTitle: L("Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { perform() }
    }

    func createListFromSelection() {
        let ids = Array(selectedTasks)
        guard !ids.isEmpty else { return }
        let title = ids.count == 1 ? (store.state.tasks[ids[0]]?.title ?? L("Untitled list")) : L("Untitled list")
        if let id = store.createList(fromTasks: ids, title: title) {
            selection = .list(id)
        }
    }

    // MARK: Undo routing

    /// ⌘Z belongs to the text being edited while it has something to undo, and to the document otherwise.
    func undo() {
        if let manager = textUndoManager, manager.canUndo { manager.undo() } else { store.undo() }
    }

    func redo() {
        if let manager = textUndoManager, manager.canRedo { manager.redo() } else { store.redo() }
    }

    private var textUndoManager: UndoManager? {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager
    }

    /// ⌘⌫ deletes tasks, except inside a text field, where it keeps its usual meaning.
    func deleteCommand() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            text.deleteToBeginningOfLine(nil)
        } else {
            deleteTasks()
        }
    }

    // MARK: Attachments

    func attachmentURL(_ attachment: Attachment) -> URL {
        attachmentsRoot.appendingPathComponent(attachment.id).appendingPathComponent(attachment.name)
    }

    private var attachmentsRoot: URL { dataDirectory.appendingPathComponent("attachments") }

    func attach(_ urls: [URL], to taskID: ID) {
        for url in urls {
            let id = newID()
            let folder = attachmentsRoot.appendingPathComponent(id)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let destination = folder.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: destination)
                let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                store.addAttachment(Attachment(id: id, taskID: taskID, name: url.lastPathComponent, size: Int64(size)))
            } catch {
                try? FileManager.default.removeItem(at: folder)
                store.lastError = error.localizedDescription
            }
        }
    }

    /// Files outlive their rows so that undo can restore a deleted attachment; this reclaims them
    /// at the next launch, once the undo history is gone.
    private func cleanOrphanedAttachments() {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: attachmentsRoot.path)) ?? []
        for folder in folders where store.state.attachments[folder] == nil {
            try? FileManager.default.removeItem(at: attachmentsRoot.appendingPathComponent(folder))
        }
    }

    // MARK: AI drafting

    /// How a request reaches the AI service. The self-test swaps in canned answers.
    var aiTransport: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }

    /// The key from settings, else `OPENAI_API_KEY`, so a development run needs no typing.
    var openAIKey: String {
        let key = store.settings.openAIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.isEmpty else { return key }
        return (ProcessInfo.processInfo.environment["OPENAI_API_KEY"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var openAIModel: String {
        store.settings.openAIModel.isEmpty ? OpenAIDrafter.defaultModel : store.settings.openAIModel
    }

    var canDraftWithAI: Bool { !openAIKey.isEmpty }

    private func ask(
        instructions: String, input: [[String: String]], schema: (name: String, value: [String: Any]), timeout: TimeInterval = 60
    ) async throws -> Data {
        func send(reasoning: Bool) async throws -> Data {
            let request = try OpenAIDrafter.request(
                instructions: instructions, input: input, schema: schema,
                key: openAIKey, model: openAIModel, reasoning: reasoning, timeout: timeout
            )
            let (data, response) = try await aiTransport(request)
            return try OpenAIDrafter.answer(from: data, response: response)
        }
        do {
            return try await send(reasoning: true)
        } catch let failure as OpenAIDrafter.Failure where failure.param == "reasoning.effort" {
            // Models that do not reason refuse the setting.
            return try await send(reasoning: false)
        }
    }

    /// Reads `text` into drafts, or with `revising`, asks for a change to drafts read from it: they go
    /// back as the model's own earlier answer, followed by the change.
    func draftTasks(from text: String, revising: (drafts: [TaskDraft], change: String)? = nil) async throws -> DraftingPrompt.Reply {
        let lists = store.state.lists.values
            .map { (name: displayTitle($0), id: $0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let prompt = DraftingPrompt(now: store.now(), calendar: store.calendar, lists: lists)
        var input = [["role": "user", "content": text]]
        if let revising {
            input += [["role": "assistant", "content": prompt.answer(revising.drafts)], ["role": "user", "content": revising.change]]
        }
        return try prompt.reply(fromJSON: try await ask(instructions: prompt.instructions, input: input, schema: ("tasks", prompt.schema)))
    }

    /// A recap's words, kept for each set of tasks, so going back to a period asks nothing again.
    @ObservationIgnored private var recapWritings: [String: RecapPrompt.Writing] = [:]

    func writeRecap(_ prompt: RecapPrompt) async throws -> RecapPrompt.Writing {
        let input = prompt.input
        if let writing = recapWritings[input] { return writing }
        // A year of tasks with their notes is a long read.
        let answer = try await ask(instructions: prompt.instructions, input: [["role": "user", "content": input]], schema: ("recap", prompt.schema), timeout: 300)
        let writing = try prompt.writing(fromJSON: answer)
        recapWritings[input] = writing
        return writing
    }

    func openAIModels() async throws -> [String] {
        let (data, response) = try await aiTransport(OpenAIDrafter.modelsRequest(key: openAIKey))
        return try OpenAIDrafter.models(from: data, response: response)
    }

    // MARK: AppSettings file

    private var settingsURL: URL { dataDirectory.appendingPathComponent("settings.json") }

    func saveSettings() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(store.settings).write(to: settingsURL, options: .atomic)
        } catch {
            store.lastError = error.localizedDescription
        }
    }

    static func loadSettings(from directory: URL) -> AppSettings {
        let url = directory.appendingPathComponent("settings.json")
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return settings
    }

    // MARK: Window

    var mainWindow: NSWindow? {
        NSApp.windows.first { $0.canBecomeMain && !($0 is NSPanel) }
    }

    func toggleStayInFront() {
        stayInFront.toggle()
        mainWindow?.level = stayInFront ? .floating : .normal
    }

    func setMinified(_ minified: Bool) {
        showSidebar = !minified
        guard let window = mainWindow else { return }
        var frame = window.frame
        let size = minified ? NSSize(width: 420, height: 640) : NSSize(width: 1100, height: 720)
        frame.origin.y += frame.height - size.height
        frame.size = size
        window.setFrame(frame, display: true, animate: true)
    }

    func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Print

    func printCurrentList() {
        let lines = queries.sections(for: selection)
            .flatMap(\.tasks)
            .map { ($0.isCompleted ? "☑︎ " : "☐ ") + $0.title }
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 680))
        view.string = ([title(of: selection), ""] + lines).joined(separator: "\n")
        view.font = .systemFont(ofSize: 13)
        NSPrintOperation(view: view).run()
    }
}
