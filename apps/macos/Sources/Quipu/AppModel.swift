import AppKit
import Observation
import SwiftUI
import TodoCore

@Observable
final class AppModel {
    let store: TodoStore
    let drafter: OpenAIDrafter
    let attachments: AttachmentFiles
    let updater: Updater?
    let cloud: Cloud?
    let dataDirectory: URL
    private let stage: Stage

    var selection: Container = .myDay {
        didSet { if selection != oldValue { selectedTasks = [] ; search = "" } }
    }
    var selectedTasks: Set<ID> = []
    var search = ""
    var showSuggestions = false
    var showSidebar = true
    var showMemories = false
    var shownMemory: Memory?
    var stayInFront = false {
        didSet { mainWindow?.level = stayInFront ? .floating : .normal }
    }

    var focusAddTask = 0
    var focusSearch = 0

    var editing: SidebarItem? {
        didSet { if editing != made { made = nil } }
    }
    private(set) var made: SidebarItem?
    @ObservationIgnored private(set) var dragging: Dragged?
    private(set) var sidebarDrop: SidebarDrop?
    @ObservationIgnored private var sidebarDropRow: String?
    @ObservationIgnored var springOpen: Task<Void, Never>?

    private(set) var completing: Set<ID> = []
    var revealTask: ID?
    private(set) var toast: Toast?

    struct Toast: Identifiable {
        let id = UUID()
        let message: String
        let state: TodoState
    }

    private(set) var currentDay: Day

    init(store: TodoStore, dataDirectory: URL, stage: Stage, updater: Updater?, cloud: Cloud?) {
        self.store = store
        self.drafter = OpenAIDrafter(store: store)
        self.attachments = AttachmentFiles(root: dataDirectory.appendingPathComponent("attachments"), store: store)
        self.updater = updater
        self.cloud = cloud
        self.dataDirectory = dataDirectory
        self.stage = stage
        self.currentDay = store.today
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refreshDay()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshDay()
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.store.refreshIfChangedElsewhere()
        }
        attachments.removeOrphans()
    }

    private func refreshDay() { currentDay = store.today }

    var queries: Queries {
        _ = currentDay
        return store.queries
    }

    func open(_ container: Container) {
        selection = container
        search = ""
    }

    var isSearching: Bool {
        !search.isBlank
    }

    var detailTask: TodoTask? {
        guard selectedTasks.count == 1, let id = selectedTasks.first else { return nil }
        return store.state.tasks[id]
    }

    func title(of container: Container) -> String {
        if case .list(let id) = container { return store.state.lists[id]?.displayTitle ?? "" }
        return SmartList.of(container)?.title ?? ""
    }

    func newList(group: ID? = nil) {
        showSidebar = true
        if let group { store.setGroupExpanded(group, true) }
        let id = store.createList(title: L("Untitled list"), group: group)
        open(.list(id))
        made = .list(id)
        editing = .list(id)
    }

    func newGroup() {
        showSidebar = true
        let id = store.createGroup(name: L("Untitled group"))
        made = .group(id)
        editing = .group(id)
    }

    func edit(_ item: SidebarItem) {
        showSidebar = true
        editing = item
    }

    func discardMade() {
        switch made {
        case .list(let id):
            if selection == .list(id) { selection = .myDay }
            store.deleteList(id)
        case .group(let id):
            store.ungroup(id)
        case nil:
            break
        }
        editing = nil
    }

    var editableList: ID? {
        guard case .list(let id) = selection, store.state.lists[id]?.isInbox == false else { return nil }
        return id
    }

    func isEditing(_ item: SidebarItem) -> Binding<Bool> {
        Binding(get: { self.editing == item }, set: { if !$0, self.editing == item { self.editing = nil } })
    }

    func beginDrag(_ dragged: Dragged) -> String {
        dragging = dragged
        return dragged.payload
    }

    func showDrop(_ drop: SidebarDrop?, from row: String) {
        if let drop {
            sidebarDropRow = row
            if sidebarDrop != drop { sidebarDrop = drop }
        } else if sidebarDropRow == row {
            sidebarDropRow = nil
            sidebarDrop = nil
        }
    }

    func drop(_ dragged: Dragged, on drop: SidebarDrop) {
        dragging = nil
        switch (drop, dragged) {
        case (.ontoList(let container), .tasks(let ids)):
            let done = queries.count(.completed)
            store.put(ids, into: container)
            if queries.count(.completed) > done { playCompletionSound() }
        case (.intoGroup(let group), .list(let id)):
            store.moveList(id, toGroup: group)
        case (.intoGroup(nil), .group(let id)):
            store.moveGroup(id)
        case (.insert(let group, let index), .list(let id)):
            store.moveList(id, toGroup: group, at: index)
        case (.insert(nil, let index), .group(let id)):
            store.moveGroup(id, at: index)
        case (.stack(let target), .list(let id)):
            if let group = store.stackList(id, onto: target, groupName: L("Untitled group")) { edit(.group(group)) }
        default:
            break
        }
    }

    func groupAlone(_ id: ID) {
        if let group = store.groupLists([id], name: L("Untitled group")) { edit(.group(group)) }
    }

    func toggleCompleted(_ ids: [ID]) {
        completing.subtract(ids)
        if store.toggleCompleted(ids) { playCompletionSound() }
    }

    func tickOff(_ id: ID) {
        guard let task = store.state.tasks[id] else { return }
        if completing.remove(id) != nil { return }
        guard !task.isCompleted else {
            store.toggleCompleted([id])
            return
        }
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

    func documentChanged() {
        if let toast, toast.state != store.state { self.toast = nil }
        let existing = selectedTasks.filter { store.state.tasks[$0] != nil }
        if existing != selectedTasks { selectedTasks = existing }
        if case .list(let id) = selection, store.state.lists[id] == nil { selection = .myDay }
    }

    func undoFromToast() {
        toast = nil
        store.undo()
    }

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

    func showMemory(_ memory: Memory? = nil) {
        shownMemory = memory
        showMemories = true
    }

    func archiveList(_ id: ID) {
        guard let list = store.state.lists[id], !list.isInbox else { return }
        if selection == .list(id) { selection = .myDay }
        store.archiveList(id)
        showToast(L("Put “%@” away in Memories", list.title))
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

    static let windowID = "main"

    var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == Self.windowID }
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
        stage.show(mainWindow)
    }

    func reopen() {
        if mainWindow?.isVisible != true { bringToFront() }
    }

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
