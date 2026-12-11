#if DEBUG
import AppKit
import TodoCore

@MainActor
final class SelfTest {
    let model: AppModel
    let quickAdd: QuickAddController
    let output: URL
    private(set) lazy var ui = Driver(model: model, snapshots: output) { [unowned self] in check($0, $1) }
    private var failures = 0

    var store: TodoStore { model.store }

    nonisolated static var isRequested: Bool { CommandLine.arguments.contains("--self-test") }

    /// A background app is napped and its timers stretched, which the pauses between steps cannot take.
    private static var awake: NSObjectProtocol?

    static func runIfRequested(model: AppModel, quickAdd: QuickAddController) {
        guard let output = CommandLine.argument(after: "--self-test") else { return }
        setlinebuf(stdout)
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Self-test")
        let test = SelfTest(model: model, quickAdd: quickAdd, output: URL(fileURLWithPath: output, isDirectory: true))
        Task {
            await test.run()
            print("SELFTEST finished, failures=\(test.failures)")
            exit(Int32(test.failures))
        }
    }

    private init(model: AppModel, quickAdd: QuickAddController, output: URL) {
        self.model = model
        self.quickAdd = quickAdd
        self.output = output
    }

    private var scenarios: KeyValuePairs<String, () async -> Void> {
        [
            "adding": addingTasks,
            "completing": completingAndStarring,
            "detail": detailPane,
            "navigation": navigation,
            "undo": undoAndRedo,
            "deleting": deletingWithUndo,
            "drafting": draftingWithAI,
            "recap": recap,
            "memories": memories,
            "new-list": newList,
            "groups": groupRows,
            "list-card": listCard,
            "list-drag": listDrag,
            "stack-group": stackGroup,
            "task-drop": taskDrop,
            "menus": rightClickMenus,
            "search": search,
            "suggestions": suggestions,
            "keyboard": keyboard,
            "quick-add": quickAddPanel,
            "sidebar-search": sidebarClearsSearch,
            "persistence": persistence,
            "appearance": appearance,
            "sticker-grid": stickerGrid,
        ]
    }

    private func run() async {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        while model.mainWindow == nil { await ui.pause(0.02) }
        await ui.pause(1.5)
        store.settings.confirmBeforeDeleting = false
        store.settings.playCompletionSound = false
        let seeded = (store.state, store.settings)

        let frontmost = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        check("the window is up unseen and the app stays behind \(frontmost)", ui.window.isVisible && ui.window.alphaValue == 0 && !NSApp.isActive)
        check("no two menu items share a shortcut \(ui.sharedShortcuts)", ui.sharedShortcuts.isEmpty)

        let only = CommandLine.argument(after: "--only").map { Set($0.split(separator: ",").map(String.init)) }
        for name in (only ?? []).subtracting(scenarios.map(\.key)).sorted() {
            check("\(name) is a scenario: \(scenarios.map(\.key).joined(separator: ", "))", false)
        }
        for (name, scenario) in scenarios where only?.contains(name) ?? true {
            print("SCENARIO \(name)")
            await reset(to: seeded)
            await scenario()
        }
    }

    private func reset(to seeded: (state: TodoState, settings: AppSettings)) async {
        if let sheet = ui.window.attachedSheet { ui.window.endSheet(sheet) }
        quickAdd.close()
        model.showMemories = false
        model.showSuggestions = false
        model.showSidebar = true
        model.search = ""
        model.editing = nil
        model.drafting = nil
        model.selection = .myDay
        model.selectedTasks = []
        store.mutate(recordUndo: false) { $0 = seeded.state }
        store.settings = seeded.settings
        model.dismissToast()
        ui.window.setContentSize(NSSize(width: 1180, height: 760))
        ui.window.makeFirstResponder(nil)
        await ui.pause(0.4)
    }

    func check(_ name: String, _ condition: Bool) {
        print("\(condition ? "PASS" : "FAIL") \(name)")
        if !condition { failures += 1 }
    }

    func list(titled title: String) -> TaskList? {
        store.state.lists.values.first { $0.title == title }
    }

    func task(titled title: String) -> TodoTask? {
        let named = store.state.tasks.values.filter { $0.title == title }
        return named.first { !$0.isCompleted } ?? named.first
    }
}

extension Stage {
    /// A window of an app that is not active still comes up right behind the frontmost one, over all the
    /// others. So each window is made clear, and lets the pointer through, as soon as it is on screen;
    /// the driver hands its events to the window itself, so they still arrive.
    static let behind: Stage = {
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: nil) { note in
            guard let window = note.object as? NSWindow, window.alphaValue != 0 else { return }
            window.alphaValue = 0
            window.ignoresMouseEvents = true
        }
        return Stage(policy: .accessory) { $0?.orderBack(nil) }
    }()
}
#endif
