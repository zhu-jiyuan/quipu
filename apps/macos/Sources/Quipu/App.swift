import AppKit
import SwiftUI
import TodoCore

@main
struct QuipuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel
    @State private var services: Services
    @State private var themes: ThemeStore

    final class Services {
        let quickAdd: QuickAddController
        private let reminders: ReminderCenter?
        private let model: AppModel

        init(model: AppModel, themes: ThemeStore) {
            self.model = model
            reminders = ReminderCenter(model: model)
            quickAdd = QuickAddController(model: model, themes: themes, stage: QuipuApp.stage)
        }

        func sync() {
            reminders?.sync()
            let count = model.queries.badgeCount
            NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        }
    }

    static let stage: Stage = {
        #if DEBUG
        if SelfTest.isRequested { return .behind }
        #endif
        return .front
    }()

    init() {
        Updater.waitForTheReplacedProcess()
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
            let store = try TodoStore(database: database, settingsFile: directory.appendingPathComponent("settings.json"))
            if CommandLine.arguments.contains("--seed-demo"), store.state.tasks.isEmpty {
                DemoData.seed(store)
            }
            return AppModel(
                store: store, dataDirectory: directory, stage: stage,
                updater: makeUpdater(store: store, dataDirectory: directory), cloud: makeCloud(store: store, dataDirectory: directory)
            )
        } catch {
            let alert = NSAlert()
            alert.messageText = "Quipu cannot open its data"
            alert.informativeText = "\(directory.path)\n\n\(error)"
            alert.runModal()
            exit(1)
        }
    }

    private static func makeUpdater(store: TodoStore, dataDirectory: URL) -> Updater? {
        #if DEBUG
        if SelfTest.isRequested { return .selfTest(store: store, in: dataDirectory) }
        #endif
        return Updater(installedAt: Bundle.main.bundleURL, store: store, transport: .github, relaunch: Updater.relaunchApp)
    }

    private static func makeCloud(store: TodoStore, dataDirectory: URL) -> Cloud? {
        #if DEBUG
        if SelfTest.isRequested { return .selfTest(store: store, in: dataDirectory) }
        #endif
        guard let server = Cloud.configuredServer else { return nil }
        return Cloud(
            server: server, store: store, file: dataDirectory.appendingPathComponent("account.json"),
            transport: { try await URLSession.shared.data(for: $0) }, browse: { NSWorkspace.shared.open($0) },
            show: { stage.show(nil) }
        )
    }

    private static func dataDirectory() -> URL {
        if let path = CommandLine.argument(after: "--data-dir") { return URL(fileURLWithPath: path, isDirectory: true) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Quipu", isDirectory: true)
    }

    var body: some Scene {
        Window("Quipu", id: "main") {
            ContentView(model: model, services: services)
                .journal(themes.journal)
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

extension CommandLine {
    static func argument(after flag: String) -> String? {
        arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(QuipuApp.stage.policy)
        QuipuApp.stage.show(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
