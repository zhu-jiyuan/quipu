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
            "memory-pocket": memoryPocket,
            "new-list": newList,
            "groups": groupRows,
            "list-card": listCard,
            "list-drag": listDrag,
            "stack-group": stackGroup,
            "picking": pickingSeveral,
            "task-picking": pickingTasks,
            "task-drop": taskDrop,
            "menus": rightClickMenus,
            "search": search,
            "suggestions": suggestions,
            "keyboard": keyboard,
            "quick-add": quickAddPanel,
            "sidebar-search": sidebarClearsSearch,
            "persistence": persistence,
            "appearance": appearance,
            "narrow-window": narrowWindow,
            "sticker-grid": stickerGrid,
            "update-check": updateCheck,
            "update-install": updateInstall,
            "account": account,
            "ai-plan": aiOnAPlan,
            "command-line": commandLine,
            "reopen": reopenFromTheDock,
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
        model.updater?.dismiss()
        model.cloud?.signOut()
        model.showMemories = false
        model.panes = PaneLayout()
        model.showSuggestions = false
        model.showSidebar = true
        model.search = ""
        model.editing = nil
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

final class FakeGitHub {
    static let shared = FakeGitHub()
    var latest: Data?
    var zip: URL?
    var asked: [URLRequest] = []
    var relaunched: URL?
    var sheetWantedAtRelaunch = false

    static func installedApp(in folder: URL) -> URL {
        folder.appendingPathComponent("update-test/Installed/Quipu.app")
    }

    func publish(_ version: String, notes: String = "", digest: String?) {
        let download = "https://github.com/quipu/self-test/releases/download/v\(version)/Quipu-\(version).zip"
        latest = try! JSONSerialization.data(withJSONObject: [
            "tag_name": "v\(version)", "body": notes, "html_url": "https://github.com/quipu/self-test/releases/tag/v\(version)",
            "assets": [["name": "Quipu-\(version).zip", "browser_download_url": download, "digest": digest.map { $0 as Any } ?? NSNull()]],
        ])
    }

    static func makeBundle(version: String, at app: URL) {
        let files = FileManager.default
        try? files.removeItem(at: app)
        let executable = app.appendingPathComponent("Contents/MacOS/Quipu")
        try? files.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
        let info: NSDictionary = [
            "CFBundleIdentifier": "me.quipu.self-test", "CFBundleExecutable": "Quipu", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": version, "QuipuRepository": "quipu/self-test",
        ]
        try? info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
    }

    @discardableResult static func run(_ tool: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}

extension Updater {
    static func selfTest(store: TodoStore, in folder: URL) -> Updater? {
        let github = FakeGitHub.shared
        let installed = FakeGitHub.installedApp(in: folder)
        FakeGitHub.makeBundle(version: "1.0.0", at: installed)
        let transport = Transport(
            fetch: { request in
                github.asked.append(request)
                let status = github.latest == nil ? 404 : 200
                return (github.latest ?? Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            },
            download: { request, file, progress in
                github.asked.append(request)
                for step in 1...4 {
                    try await Task.sleep(for: .milliseconds(300))
                    progress(Double(step) / 4)
                }
                try FileManager.default.copyItem(at: github.zip!, to: file)
            }
        )
        weak var made: Updater?
        let updater = Updater(installedAt: installed, store: store, transport: transport) { bundle in
            github.relaunched = bundle
            github.sheetWantedAtRelaunch = made?.notice != nil
        }
        made = updater
        return updater
    }
}

final class FakeCloud {
    static let shared = FakeCloud()
    static let space = "5b1a0000-0000-4000-8000-00000000c10d"
    var invited = true
    var browsed: [URL] = []
    var plan: String?
    var usage = (requests: 0, inputTokens: 0, outputTokens: 0)
    var aiAnswer = ""
    private(set) var asked: [URLRequest] = []
    private(set) var rows: [ID: (kind: String, data: [String: Any], seq: Int)] = [:]
    private var gone: [ID: Int] = [:]
    private var seq = 0
    private var questions: [String: Int] = [:]

    func put(_ task: TodoTask) {
        var data = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(task)) as! [String: Any]
        data["id"] = nil
        put(task.id, "task", data)
    }

    private func put(_ id: ID, _ kind: String, _ data: [String: Any]) {
        seq += 1
        gone[id] = nil
        rows[id] = (kind, data, seq)
    }

    @MainActor func answer(_ request: URLRequest) async throws -> (Data, URLResponse) {
        func reply(_ status: Int, _ body: Data = Data()) -> (Data, URLResponse) {
            (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        func reply(_ status: Int, json: [String: Any]) throws -> (Data, URLResponse) {
            reply(status, try JSONSerialization.data(withJSONObject: json))
        }
        asked.append(request)
        let path = request.url?.path ?? ""
        let signedIn = request.value(forHTTPHeaderField: "Authorization") == "Bearer self-test"
        switch (request.httpMethod ?? "", path) {
        case ("POST", "/auth/github"):
            guard invited else { return reply(403) }
            return reply(200, try JSONEncoder().encode(Account(login: "ada", space: Self.space, token: "self-test")))
        case ("POST", "/ai"):
            guard signedIn else { return try reply(401, json: ["error": "unauthorized"]) }
            guard plan != nil else { return try reply(403, json: ["error": "no_plan"]) }
            let id = UUID().uuidString.lowercased()
            questions[id] = 0
            return try reply(202, json: ["id": id])
        case ("GET", _) where path.hasPrefix("/ai/"):
            guard signedIn else { return try reply(401, json: ["error": "unauthorized"]) }
            try await Task.sleep(for: .milliseconds(300))
            let id = String(path.dropFirst("/ai/".count))
            guard let times = questions[id] else { return try reply(404, json: ["error": "not_found"]) }
            questions[id] = times + 1
            guard times > 0 else { return reply(202) }
            usage.requests += 1
            return try reply(200, json: ["text": aiAnswer])
        case ("DELETE", _) where path.hasPrefix("/ai/"):
            questions[String(path.dropFirst("/ai/".count))] = nil
            return reply(204)
        case ("POST", "/sync"):
            guard signedIn else { return reply(401) }
            let asked = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]
            for change in asked["changes"] as? [[String: Any]] ?? [] {
                guard let id = change["id"] as? ID else { continue }
                let data = change["data"] as? [String: Any] ?? [:]
                switch change["op"] as? String {
                case "put":
                    put(id, change["kind"] as? String ?? "", data)
                case "patch":
                    guard var row = rows[id] else { continue }
                    for (field, value) in data { row.data[field] = value is NSNull ? nil : value }
                    put(id, row.kind, row.data)
                default:
                    guard rows.removeValue(forKey: id) != nil else { continue }
                    seq += 1
                    gone[id] = seq
                }
            }
            let since = (asked["cursors"] as? [String: Int])?[Self.space] ?? 0
            let sent = rows.filter { $0.value.seq > since }.sorted { $0.value.seq < $1.value.seq }
                .map { ["id": $0.key, "kind": $0.value.kind, "data": $0.value.data] as [String: Any] }
            let space: [String: Any] = ["rows": sent, "gone": gone.filter { $0.value > since }.map(\.key), "cursor": seq]
            let account: [String: Any] = [
                "plan": plan ?? NSNull(),
                "usage": ["requests": usage.requests, "input_tokens": usage.inputTokens, "output_tokens": usage.outputTokens],
            ]
            return try reply(200, json: ["spaces": [Self.space: space], "account": account])
        default:
            return reply(204)
        }
    }
}

extension Cloud {
    static func selfTest(store: TodoStore, in folder: URL) -> Cloud {
        let fake = FakeCloud.shared
        return Cloud(
            server: URL(string: "https://sync.self-test")!, store: store, file: Account.file(in: folder),
            transport: { request in try await fake.answer(request) },
            browse: { page in
                fake.browsed.append(page)
                let asked = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
                func value(_ name: String) -> String { asked.first { $0.name == name }?.value ?? "" }
                // GitHub's part: it sends the browser back to the address it was given, with a code. URLSession
                // would refuse the plain HTTP that a browser does not.
                let browser = Process()
                browser.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                browser.arguments = ["-s", "-o", "/dev/null", "\(value("redirect_uri"))?code=self-test&state=\(value("state"))"]
                try? browser.run()
            },
            show: {}
        )
    }
}
#endif
