import AppKit
import Observation
import SwiftUI
import TodoCore

@Observable
final class AppModel {
    let store: TodoStore
    let drafter: Drafter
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
    var showSidebar = true {
        didSet { if showSidebar != oldValue { panes.showSidebar(showSidebar, at: contentWidth, beside: rightPane) } }
    }
    var panes = PaneLayout()
    @ObservationIgnored private var contentWidth: CGFloat = 0
    @ObservationIgnored private var windowResizes = 0
    @ObservationIgnored private var shiftedLeft: CGFloat = 0
    var showMemories = false
    var shownMemory: Memory?
    var stayInFront = false {
        didSet { mainWindow?.level = stayInFront ? .floating : .normal }
    }

    var focusAddTask = 0
    var wantsSearch = false

    var editing: SidebarItem? {
        didSet { if editing != made { made = nil } }
    }
    private(set) var made: SidebarItem?
    private(set) var restyling: [ID] = []
    private(set) var picked: Set<SidebarItem> = []
    @ObservationIgnored private var pickedFrom: SidebarItem?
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
        self.drafter = Drafter(store: store, cloud: cloud)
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

    var showsSuggestions: Bool {
        showSuggestions && selection == .myDay && !isSearching
    }

    var rightPane: RightPane? {
        if detailTask != nil { return .detail }
        return showsSuggestions ? .suggestions : nil
    }

    var sidebarDocked: Bool {
        showSidebar && !panes.sidebarFolded
    }

    func contentResized(from old: CGFloat, to new: CGFloat) {
        contentWidth = new
        guard windowResizes == 0 else { return }
        shiftedLeft = 0
        if panes.closesRight(resizingFrom: old, to: new, right: rightPane, sidebar: showSidebar) {
            selectedTasks = []
            showSuggestions = false
        }
    }

    func rightPaneChanged(from old: RightPane?, to new: RightPane?) {
        let width: CGFloat?
        if let new {
            width = panes.widthShowing(new, replacing: old, at: contentWidth, sidebar: showSidebar)
        } else {
            width = panes.widthClosingRight(at: contentWidth, sidebar: showSidebar)
        }
        if let width { resizeWindow(toContentWidth: width) }
    }

    func toggleSidebar() {
        if sidebarDocked {
            showSidebar = false
        } else if showSidebar {
            panes.drawerOpen.toggle()
        } else {
            showSidebar = true
        }
    }

    func revealSidebar() {
        if !showSidebar {
            showSidebar = true
        } else if panes.sidebarFolded {
            panes.drawerOpen = true
        }
    }

    func find() {
        if !sidebarDocked { panes.drawerOpen = true }
        wantsSearch = true
    }

    func title(of container: Container) -> String {
        if case .list(let id) = container { return store.state.lists[id]?.displayTitle ?? "" }
        return SmartList.of(container)?.title ?? ""
    }

    func newList(group: ID? = nil) {
        revealSidebar()
        if let group { store.setGroupExpanded(group, true) }
        let id = store.createList(title: L("Untitled list"), group: group)
        open(.list(id))
        made = .list(id)
        editing = .list(id)
    }

    func newGroup() {
        revealSidebar()
        let id = store.createGroup(name: L("Untitled group"))
        made = .group(id)
        editing = .group(id)
    }

    func edit(_ item: SidebarItem) {
        revealSidebar()
        restyling = []
        editing = item
    }

    func restyle(_ ids: [ID], at anchor: ID) {
        revealSidebar()
        restyling = ids
        editing = .list(anchor)
    }

    func discardMade() {
        switch made {
        case .list(let id):
            if selection == .list(id) { selection = .myDay }
            store.deleteLists([id])
        case .group(let id):
            store.ungroup([id])
        case nil:
            break
        }
        editing = nil
    }

    func click(_ item: SidebarItem?, otherwise plain: () -> Void) {
        let keys = NSApp.currentEvent?.modifierFlags.intersection([.command, .shift]) ?? []
        guard let item, !keys.isEmpty else {
            picked = []
            pickedFrom = item
            return plain()
        }
        let kin = shown.filter { Self.isGroup($0) == Self.isGroup(item) }
        var base = picked.filter { Self.isGroup($0) == Self.isGroup(item) }
        if base.isEmpty, case .list(let id) = selection, kin.contains(.list(id)) { base = [.list(id)] }
        if keys.contains(.shift), let from = pickedFrom, let start = kin.firstIndex(of: from), let end = kin.firstIndex(of: item) {
            picked = Set(kin[min(start, end)...max(start, end)])
            return
        }
        picked = base.symmetricDifference([item])
        pickedFrom = item
    }

    func pick(_ items: [SidebarItem], adding kept: Set<SidebarItem>) {
        let lists = items.filter { !Self.isGroup($0) }
        let chosen = lists.isEmpty ? items : lists
        let picks = kept.filter { item in chosen.first.map { Self.isGroup($0) == Self.isGroup(item) } ?? true }.union(chosen)
        if picks != picked { picked = picks }
        if let first = chosen.first { pickedFrom = first }
    }

    func clearPicked() {
        picked = []
    }

    func lists(for id: ID) -> [ID] {
        guard picked.count > 1, picked.contains(.list(id)) else { return [id] }
        return queries.sidebarOrderedLists().map(\.id).filter { picked.contains(.list($0)) }
    }

    func groups(for id: ID) -> [ID] {
        guard picked.count > 1, picked.contains(.group(id)) else { return [id] }
        return store.state.sortedGroups.map(\.id).filter { picked.contains(.group($0)) }
    }

    private var shown: [SidebarItem] {
        store.state.sidebarItems.flatMap { item -> [SidebarItem] in
            guard case .group(let id) = item, store.state.groups[id]?.isExpanded == true else { return [item] }
            return [item] + store.state.lists(inGroup: id).map { .list($0.id) }
        }
    }

    private static func isGroup(_ item: SidebarItem) -> Bool {
        if case .group = item { return true }
        return false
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
        panes.drawerOpen = false
        switch (drop, dragged) {
        case (.ontoList(let container), .tasks(let ids)):
            let done = queries.count(.completed)
            store.put(ids, into: container)
            if queries.count(.completed) > done { playCompletionSound() }
        case (.intoGroup(let group), .lists(let ids)):
            store.moveLists(ids, toGroup: group)
        case (.intoGroup(nil), .groups(let ids)):
            store.moveGroups(ids)
        case (.insert(let group, let index), .lists(let ids)):
            store.moveLists(ids, toGroup: group, at: index)
        case (.insert(nil, let index), .groups(let ids)):
            store.moveGroups(ids, at: index)
        case (.stack(let target), .lists(let ids)):
            if let group = store.stackLists(ids, onto: target, groupName: L("Untitled group")) { edit(.group(group)) }
        default:
            break
        }
    }

    func groupLists(_ ids: [ID]) {
        if let group = store.groupLists(ids, name: L("Untitled group")) { edit(.group(group)) }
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
        let stays = picked.filter { item in
            switch item {
            case .list(let id): store.state.lists[id]?.isArchived == false
            case .group(let id): store.state.groups[id] != nil
            }
        }
        if stays != picked { picked = stays }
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

    func archiveLists(_ ids: [ID]) {
        let lists = ids.compactMap { store.state.lists[$0] }.filter { !$0.isInbox }
        guard let first = lists.first else { return }
        if lists.contains(where: { selection == .list($0.id) }) { selection = .myDay }
        store.archiveLists(lists.map(\.id))
        showToast(lists.count == 1 ? L("Put “%@” away in Memories", first.title) : L("Put %d lists away in Memories", lists.count))
    }

    func deleteLists(_ ids: [ID]) {
        let lists = ids.compactMap { store.state.lists[$0] }.filter { !$0.isInbox }
        guard let first = lists.first else { return }
        let one = lists.count == 1
        let message = one
            ? L("“%@” and all its tasks will be permanently deleted.", first.title)
            : L("%d lists and all their tasks will be permanently deleted.", lists.count)
        confirm(message, action: one ? L("Delete list") : L("Delete %d lists", lists.count)) {
            if lists.contains(where: { self.selection == .list($0.id) }) { self.selection = .myDay }
            self.store.deleteLists(lists.map(\.id))
            self.showToast(one ? L("Deleted “%@”", first.title) : L("Deleted %d lists", lists.count))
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
        if !minified { showSidebar = true }
        guard let window = mainWindow else { return }
        var frame = window.frame
        let size = minified ? NSSize(width: 420, height: 640) : NSSize(width: 1100, height: 720)
        frame.origin.y += frame.height - size.height
        frame.size = size
        window.setFrame(frame, display: true, animate: true)
    }

    private func resizeWindow(toContentWidth width: CGFloat) {
        guard let window = mainWindow, !window.styleMask.contains(.fullScreen) else { return }
        var frame = window.frame
        frame.size.width += width - contentWidth
        frame.origin.x += shiftedLeft
        shiftedLeft = 0
        if let screen = window.screen?.visibleFrame, frame.maxX > screen.maxX {
            shiftedLeft = max(0, min(frame.maxX - screen.maxX, frame.minX - screen.minX))
            frame.origin.x -= shiftedLeft
        }
        windowResizes += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.38
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
            window.animator().setFrame(frame, display: true)
        } completionHandler: { [weak self] in
            self?.windowResizes -= 1
        }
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
