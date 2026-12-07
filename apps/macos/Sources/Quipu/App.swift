import AppKit
import SwiftUI
import TodoCore

@main
struct QuipuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel
    @State private var services: Services
    @State private var themes: ThemeStore

    /// Long-lived system integrations, kept together so they are created once and stay alive.
    final class Services {
        let reminders: ReminderCenter?
        let quickAdd: QuickAddController

        init(model: AppModel, themes: ThemeStore) {
            reminders = ReminderCenter(model: model)
            quickAdd = QuickAddController(model: model, themes: themes)
        }
    }

    init() {
        let model = Self.makeModel()
        let themes = ThemeStore(dataDirectory: model.dataDirectory)
        _model = State(initialValue: model)
        _themes = State(initialValue: themes)
        _services = State(initialValue: Services(model: model, themes: themes))
    }

    private static func makeModel() -> AppModel {
        let directory = dataDirectory()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let database = try Database(path: directory.appendingPathComponent("todo.sqlite").path)
            let store = try TodoStore(database: database, settings: AppModel.loadSettings(from: directory))
            if CommandLine.arguments.contains("--seed-demo"), store.state.tasks.isEmpty {
                DemoData.seed(store)
            }
            return AppModel(store: store, dataDirectory: directory)
        } catch {
            // Without its database the app has nothing safe to show, and carrying on with an empty
            // one would look like the user's tasks are gone.
            let alert = NSAlert()
            alert.messageText = "Quipu cannot open its data"
            alert.informativeText = "\(directory.path)\n\n\(error)"
            alert.runModal()
            exit(1)
        }
    }

    /// `--data-dir PATH` keeps tests and demos away from real data.
    private static func dataDirectory() -> URL {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--data-dir"), index + 1 < arguments.count {
            return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Quipu", isDirectory: true)
    }

    var body: some Scene {
        Window("Quipu", id: "main") {
            ContentView(model: model, services: services)
                .journal(themes.journal)
                .onAppear(perform: themes.applyAppearance)
                .frame(minWidth: 420, minHeight: 420)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .commands { AppCommands(model: model) }

        Settings {
            SettingsView(model: model, themes: themes)
                .journal(themes.journal)
        }

        MenuBarExtra("Quipu", systemImage: "checkmark.circle", isInserted: Binding(
            get: { model.store.settings.showMenuBarIcon },
            // Writing an unchanged value would still invalidate the scene graph, which re-reads this
            // binding: SwiftUI recurses until the stack overflows.
            set: { if model.store.settings.showMenuBarIcon != $0 { model.store.settings.showMenuBarIcon = $0 } }
        )) {
            Button(L("Quick add…")) { services.quickAdd.show() }
            Button(L("Open Quipu")) { model.bringToFront() }
            Divider()
            Button(L("Quit")) { NSApp.terminate(nil) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a bare binary (`swift run`) the process would otherwise have no Dock icon or menu.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Reminders need the app running, so closing the window leaves it in the Dock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct ContentView: View {
    @Bindable var model: AppModel
    let services: QuipuApp.Services
    @Environment(\.journal) private var journal

    @State private var sidebarWidth: CGFloat = 270
    @State private var detailWidth: CGFloat = 330
    @State private var suggestionsWidth: CGFloat = 300

    private var showingSuggestions: Bool {
        model.showSuggestions && model.selection == .myDay && !model.isSearching
    }

    var body: some View {
        HStack(spacing: 0) {
            if model.showSidebar {
                SidebarView(model: model)
                    .frame(width: sidebarWidth)
                PaneDivider(width: $sidebarWidth, range: 200...420, growsToRight: true)
            }
            TaskPaneView(model: model)
                .frame(minWidth: 320, maxWidth: .infinity)
            if let task = model.detailTask {
                PaneDivider(width: $detailWidth, range: 280...480, growsToRight: false)
                DetailView(model: model, task: task)
                    .id(task.id)
                    .frame(width: detailWidth)
            } else if showingSuggestions {
                PaneDivider(width: $suggestionsWidth, range: 260...460, growsToRight: false)
                SuggestionsView(model: model)
                    .frame(width: suggestionsWidth)
            }
        }
        .ignoresSafeArea()
        .background(PaperBackground())
        .overlay(alignment: .bottom) { errorBanner }
        .overlay(alignment: .bottom) { toast }
        .sheet(isPresented: $model.showRecap) { RecapSheet(model: model).journal(journal) }
        .onChange(of: model.store.settings) { model.saveSettings() }
        .onChange(of: model.store.state) {
            syncSystemServices()
            model.documentChanged()
        }
        .onChange(of: model.store.settings.badge) { syncSystemServices() }
        .onChange(of: model.currentDay) { syncSystemServices() }
        .onAppear {
            syncSystemServices()
            #if DEBUG
            SelfTest.runIfRequested(model: model, quickAdd: services.quickAdd)
            #endif
        }
    }

    private func syncSystemServices() {
        services.reminders?.sync()
        DockBadge.update(model.queries.badgeCount)
        // Drop selection of tasks that no longer exist, such as after undoing their creation.
        let existing = model.selectedTasks.filter { model.store.state.tasks[$0] != nil }
        if existing != model.selectedTasks { model.selectedTasks = existing }
        // A list can disappear the same way.
        if case .list(let id) = model.selection, model.store.state.lists[id] == nil {
            model.selection = .myDay
        }
    }

    private var toast: some View {
        ZStack {
            if let toast = model.toast {
                ToastView(message: toast.message, undo: model.undoFromToast, dismiss: model.dismissToast)
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 78)
        .animation(.snappy(duration: 0.3), value: model.toast?.id)
    }

    @ViewBuilder private var errorBanner: some View {
        if let error = model.store.lastError {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(L("An error stopped that change from being saved: %@", error)).lineLimit(2)
                Button {
                    model.store.lastError = nil
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(.red, in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
            .padding()
        }
    }
}

/// A label stuck at the bottom of the window for a few seconds after a deletion.
private struct ToastView: View {
    let message: String
    let undo: () -> Void
    let dismiss: () -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 14) {
            Text(message).lineLimit(1)
            Button(L("Undo"), action: undo)
                .buttonStyle(PressableStyle())
                .fontWeight(.semibold)
                .foregroundStyle(journal.inkBlue)
                .testID("toast-undo")
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(PressableStyle())
            .foregroundStyle(journal.muted)
            .help(L("Close"))
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        .labelSticker(cornerRadius: 19)
        .testID("toast")
    }
}

/// A dotted line with a wider grab area that resizes the pane next to it.
private struct PaneDivider: View {
    @Binding var width: CGFloat
    let range: ClosedRange<CGFloat>
    let growsToRight: Bool
    @State private var startWidth: CGFloat?
    @Environment(\.journal) private var journal

    var body: some View {
        Rectangle()
            .fill(.clear)
            .frame(width: 1)
            .overlay {
                Path { path in
                    path.move(to: CGPoint(x: 0.5, y: 0))
                    path.addLine(to: CGPoint(x: 0.5, y: 4000))
                }
                .stroke(journal.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }
            .clipped()
            .overlay {
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(coordinateSpace: .global)
                            .onChanged { value in
                                let start = startWidth ?? width
                                startWidth = start
                                let delta = growsToRight ? value.translation.width : -value.translation.width
                                width = min(max(start + delta, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
    }
}

// MARK: Menus

/// Key equivalents follow the original app's main menu.
struct AppCommands: Commands {
    let model: AppModel

    private var store: TodoStore { model.store }
    private var selected: [ID] { Array(model.selectedTasks) }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(L("New Task")) {
                model.bringToFront()
                model.focusAddTask += 1
            }
            .keyboardShortcut("n")
            Button(L("New List")) { model.newList() }
                .keyboardShortcut("l")
            Button(L("New Group")) { model.newGroup() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Divider()
            Button(L("Recap…")) {
                model.bringToFront()
                model.showRecap = true
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .undoRedo) {
            Button(L("Undo")) { model.undo() }.keyboardShortcut("z")
            Button(L("Redo")) { model.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .pasteboard) {
            Button(L("Delete")) { model.deleteCommand() }
                .keyboardShortcut(.delete)
            Divider()
            Button(L("Find")) { model.focusSearch += 1 }
                .keyboardShortcut("f")
        }
        // Not disabled when nothing is selected: SwiftUI does not refresh a Commands body when observed
        // state changes, so `.disabled` here sticks at its first value and the shortcuts would stay dead.
        // Each action reads the selection when it fires, and does nothing if it is empty.
        CommandMenu(L("Task")) {
            Button(L("Toggle Completed")) { model.toggleCompleted(selected) }
                .keyboardShortcut("d")
            Button(L("Toggle Important")) { store.toggleImportant(selected) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button(L("Add to My Day / Remove")) { store.toggleMyDay(selected) }
                .keyboardShortcut("t")
            Divider()
            Button(L("Due today")) { store.setDueDay(model.currentDay, tasks: selected) }
            Button(L("Due tomorrow")) { store.setDueDay(model.currentDay.adding(days: 1), tasks: selected) }
            Button(L("Remove due date")) { store.setDueDay(nil, tasks: selected) }
            Divider()
            Button(L("Create new list from this task")) { model.createListFromSelection() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandMenu(L("List")) {
            Button(L("Rename List")) {
                if case .list(let id) = model.selection, store.state.lists[id]?.isInbox == false {
                    model.renamingList = id
                }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            Button(L("Hide or Show Completed Tasks")) {
                let shown = model.queries.showCompleted(in: model.selection)
                store.setShowCompleted(!shown, for: model.selection)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            Button(L("Print list")) { model.printCurrentList() }
                .keyboardShortcut("p")
        }
        CommandGroup(replacing: .sidebar) {
            Button(L("Toggle Sidebar")) { model.showSidebar.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
        }
        CommandGroup(before: .windowSize) {
            Button(L("Normal View")) { model.setMinified(false) }
                .keyboardShortcut("1")
            Button(L("Minified View")) { model.setMinified(true) }
                .keyboardShortcut("2")
            Button(L("Toggle Suggestions")) {
                model.selection = .myDay
                model.selectedTasks = []
                model.showSuggestions.toggle()
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            Toggle(L("Stay in Front"), isOn: Binding(
                get: { model.stayInFront },
                set: { _ in model.toggleStayInFront() }
            ))
            Divider()
        }
    }
}

extension View {
    /// Puts the look in the environment and sets the base font, ink and accent from it.
    func journal(_ journal: Journal) -> some View {
        environment(\.journal, journal)
            .font(journal.body)
            .foregroundStyle(journal.ink)
            .tint(journal.inkBlue)
    }
}
