import AppKit
import PDFKit
import SwiftUI
import TodoCore

#if DEBUG

/// End-to-end test that runs inside a debug build: `Quipu --self-test OUTDIR --data-dir EMPTYDIR`.
///
/// It posts real mouse and key events to the app's own window and finds controls through `testID`, so it
/// exercises hit testing, focus and menus without needing any system permission. Screenshots go to
/// OUTDIR, one line per check goes to stdout, and the exit code is the number of failed checks.
/// `--only recap,lists` runs just those scenarios. Each starts from the seeded data on My Day, so one
/// run alone checks the same as it does in the full run.
@MainActor
final class SelfTest {
    private let model: AppModel
    private let output: URL
    private let quickAdd: QuickAddController
    private var failures = 0
    private var store: TodoStore { model.store }
    private var window: NSWindow { model.mainWindow! }

    init(model: AppModel, output: URL, quickAdd: QuickAddController) {
        self.model = model
        self.output = output
        self.quickAdd = quickAdd
    }

    static func runIfRequested(model: AppModel, quickAdd: QuickAddController) {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--self-test"), index + 1 < arguments.count else { return }
        let output = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        let test = SelfTest(model: model, output: output, quickAdd: quickAdd)
        Task { @MainActor in
            await test.run()
            print("SELFTEST finished, failures=\(test.failures)")
            fflush(stdout)
            exit(Int32(test.failures))
        }
    }

    // MARK: Scenario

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
            "lists": lists,
            "search": search,
            "suggestions": suggestions,
            "keyboard": keyboard,
            "quick-add": quickAddPanel,
            "sidebar-search": sidebarClearsSearch,
            "persistence": persistence,
            "appearance": appearance,
        ]
    }

    private func run() async {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        await pause(1.5)
        store.settings.confirmBeforeDeleting = false
        store.settings.playCompletionSound = false
        let seeded = store.state
        let settings = store.settings
        window.setContentSize(NSSize(width: 1180, height: 760))
        await pause()
        // List clicks and menu state depend on this, so a failure here explains the failures after it.
        let frontmost = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        check("app is active with a key window (frontmost: \(frontmost))", NSApp.isActive && window.isKeyWindow)
        check("starts on My Day", text("pane-title") == L("My Day"))
        shortcutsAreUnique()

        let arguments = CommandLine.arguments
        let only = arguments.firstIndex(of: "--only").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            .map { Set($0.split(separator: ",").map(String.init)) }
        for name in (only ?? []).subtracting(scenarios.map(\.key)).sorted() {
            check("\(name) is a scenario: \(scenarios.map(\.key).joined(separator: ", "))", false)
        }
        for (name, scenario) in scenarios where only?.contains(name) ?? true {
            print("SCENARIO \(name)")
            await reset(to: seeded, settings)
            await scenario()
        }
    }

    private func reset(to state: TodoState, _ settings: AppSettings) async {
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        quickAdd.close()
        model.showRecap = false
        model.showSuggestions = false
        model.showSidebar = true
        model.search = ""
        model.renamingList = nil
        model.editingGroup = nil
        model.makingGroup = false
        model.newListGroup = nil
        model.selection = .myDay
        model.selectedTasks = []
        store.mutate(recordUndo: false) { $0 = state }
        store.settings = settings
        model.dismissToast()
        window.setContentSize(NSSize(width: 1180, height: 760))
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        await pause(0.4)
    }

    private func addingTasks() async {
        await click("add-task-field")
        await type("Buy milk")
        await pressReturn()
        let milk = task(titled: "Buy milk")
        check("typed task is created", milk != nil)
        check("task added in My Day joins My Day", milk?.committedDay == store.today)
        check("add field clears after submit", text("add-task-field")?.isEmpty ?? false)

        check("plain text shows no date chips", !exists("add-task-chips"))
        await type("周五下午3点交报告 #work")
        check("a recognised date shows as a chip while typing", exists("add-task-chips"))
        await pressReturn()
        let report = task(titled: "交报告")
        check("Chinese date is parsed from the title", report?.reminderAt != nil && report?.dueDay != nil)
        check("#tag becomes a category", report?.categories == ["work"])

        await type("Read Friday notes")
        check("a recognised day shows as a chip", exists("chip-day"))
        await snapshot("01a-chips")
        await click("chip-day")
        check("the chip's ✕ takes the date back", !exists("add-task-chips"))
        await click("add-task-field")
        await pressReturn()
        let notes = task(titled: "Read Friday notes")
        check("a date taken back stays in the title", notes != nil && notes?.dueDay == nil)
        if let notes { store.deleteTasks([notes.id]) }

        await type("Water plants every 3 days")
        await pressReturn()
        check("recurrence is parsed from the title", task(titled: "Water plants")?.recurrence == Recurrence(unit: .day, interval: 3))
        await snapshot("01-my-day")
    }

    private func deletingWithUndo() async {
        await click("add-task-field")
        await type("Throwaway")
        await pressReturn()
        guard let id = task(titled: "Throwaway")?.id else { return check("task to delete exists", false) }
        model.deleteTasks([id])
        await pause(0.4)
        check("deleting shows a toast", exists("toast"))
        await snapshot("11-toast")
        await click("toast-undo")
        check("the toast's Undo brings the task back", store.state.tasks[id] != nil)
        await pause(0.4)
        check("the toast goes away after Undo", !exists("toast"))
        model.deleteTasks([id])
        await pause(0.4)
        await click("add-task-field")
        await type("Another")
        await pressReturn()
        await pause(0.4)
        check("a later change takes the toast away", !exists("toast"))
        if let other = task(titled: "Another")?.id { store.deleteTasks([other]) }
    }

    private func draftingWithAI() async {
        await click("sidebar-myDay")
        let transport = model.aiTransport
        var sent: [URLRequest] = []
        var failNext = false
        let tomorrow = store.today.adding(days: 1, calendar: store.calendar).description
        func reply(_ answer: [String: Any]) -> Data {
            let text = String(data: try! JSONSerialization.data(withJSONObject: answer), encoding: .utf8)!
            return try! JSONSerialization.data(withJSONObject: [
                "output": [["type": "message", "content": [["type": "output_text", "text": text]]]],
            ])
        }
        let reading = reply(["summary": "", "tasks": [
            ["title": "去超市买东西", "due": tomorrow, "remind": NSNull(), "repeat": NSNull(), "list": NSNull(),
             "steps": ["牛奶", "鸡蛋"], "important": false, "tags": [], "note": ""],
            ["title": "和设计组开会", "due": tomorrow, "remind": tomorrow + "T15:00", "repeat": NSNull(), "list": "Work",
             "steps": [], "important": false, "tags": [], "note": ""],
            ["title": "交水电费", "due": NSNull(), "remind": NSNull(), "repeat": ["unit": "month", "interval": 1, "weekdays": []],
             "list": NSNull(), "steps": [], "important": true, "tags": [], "note": ""],
        ]])
        let merged = reply(["summary": "合成了一个任务", "tasks": [
            ["title": "明天的安排", "due": tomorrow, "remind": NSNull(), "repeat": NSNull(), "list": NSNull(),
             "steps": ["买牛奶", "开会"], "important": false, "tags": [], "note": ""],
        ]])
        let catalog = try! JSONSerialization.data(withJSONObject: ["data": [
            ["id": "gpt-4o-mini", "created": 1], ["id": "gpt-6-luna", "created": 3], ["id": "gpt-6-luna-2026-09-22", "created": 3],
            ["id": "gpt-realtime", "created": 4], ["id": "o3", "created": 2], ["id": "text-embedding-3-small", "created": 2],
            ["id": "whisper-1", "created": 2], ["id": "gpt-image-2", "created": 5],
        ]])
        // Like the API, gpt-4o-mini refuses the reasoning setting.
        let refusal = try! JSONSerialization.data(withJSONObject: ["error": [
            "message": "Unsupported parameter: 'reasoning.effort' is not supported with this model.",
            "param": "reasoning.effort", "code": "unsupported_parameter",
        ]])
        let busy = try! JSONSerialization.data(withJSONObject: ["error": ["message": "The server is busy."]])
        func input(_ request: URLRequest) -> [[String: String]] {
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            return body?["input"] as? [[String: String]] ?? []
        }
        model.aiTransport = { request in
            let body = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let answer: (Data, Int)
            if request.url?.lastPathComponent == "models" {
                answer = (catalog, 200)
            } else {
                sent.append(request)
                let messages = input(request)
                if body.contains("gpt-4o-mini") && body.contains("reasoning") {
                    answer = (refusal, 400)
                } else if failNext {
                    failNext = false
                    answer = (busy, 503)
                } else if messages.count == 3, messages[2]["content"] == L("Make it one task") {
                    try await Task.sleep(for: .milliseconds(300))
                    answer = (merged, 200)
                } else if messages.count == 3 {
                    // Any other change: one more step on the first draft, as it was sent.
                    var drafts = try JSONSerialization.jsonObject(with: Data(messages[1]["content"]!.utf8)) as! [String: Any]
                    var tasks = drafts["tasks"] as! [[String: Any]]
                    tasks[0]["steps"] = (tasks[0]["steps"] as! [String]) + ["打印清单"]
                    drafts["tasks"] = tasks
                    drafts["summary"] = "加了一步"
                    answer = (reply(drafts), 200)
                } else {
                    try await Task.sleep(for: .milliseconds(300))
                    answer = (reading, 200)
                }
            }
            return (answer.0, HTTPURLResponse(url: request.url!, statusCode: answer.1, httpVersion: nil, headerFields: nil)!)
        }
        defer {
            model.aiTransport = transport
            store.settings.openAIKey = ""
            store.settings.openAIModel = ""
        }

        await click("add-task-field")
        await type("明天去超市买牛奶和鸡蛋，周五下午3点和设计组开会，每月交水电费")
        check("without a key there is no AI button", !exists("add-task-ai"))
        store.settings.openAIKey = "test-key"
        await pause()
        check("with a key the AI button shows", exists("add-task-ai"))
        check("the default model is used until another is chosen", model.openAIModel == OpenAIDrafter.defaultModel)
        let listed = try? await model.openAIModels()
        check("the model list keeps text models, newest first", listed == ["gpt-6-luna", "o3", "gpt-4o-mini"])
        store.settings.openAIModel = "gpt-4o-mini"
        await pressReturn([.command])
        check("⌘↩ asks AI and shows the card", exists("task-drafts"))
        check("the card holds a place for the drafts while AI reads", exists("task-drafts-cancel"))
        await pause(0.6)
        let bodies = sent.map { $0.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? "" }
        check("the request carries the text, the key and the chosen model",
              bodies.last?.contains("交水电费") == true && bodies.last?.contains("gpt-4o-mini") == true
                  && sent.last?.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
        check("a model that does not reason is asked again without the setting",
              bodies.count == 2 && bodies[0].contains("reasoning") && !bodies[1].contains("reasoning"))
        check("the card lists every draft", exists("draft-remove-2"))
        await snapshot("12-ai-drafts")

        await click("draft-title-0")
        selectAllInField()
        await type("去超市")
        check("a draft's title is edited in place", text("draft-title-0") == "去超市")
        await click("draft-step-0-1")
        await pressReturn()
        check("Return in a step starts the next one", exists("draft-step-0-2") && text("draft-step-0-2")?.isEmpty == true)
        await type("黄油")
        check("the new step takes the typing", text("draft-step-0-2") == "黄油")
        await pressReturn()
        await pressReturn()
        await pause(0.3)
        check("Return in an empty step ends the steps", !exists("draft-step-0-3") && text("draft-step-0-2") == "黄油")
        await click("draft-remove-2")
        await pause(0.3)
        check("a draft can be dropped", !exists("draft-remove-2"))

        let asked = sent.count
        await click("draft-suggestion-0")
        await pause(0.6)
        let change = sent.last.map(input) ?? []
        check("a suggestion asks AI for that change",
              sent.count > asked && change.count == 3 && change[2]["content"] == L("Make it one task"))
        check("the drafts go with the change as edited",
              change.count == 3 && change[1]["content"]?.contains("黄油") == true && change[1]["content"]?.contains("交水电费") == false)
        check("AI's change shows what it did", text("task-drafts-summary") == "合成了一个任务" && exists("draft-new-0"))
        await snapshot("12b-ai-change")
        await click("task-drafts-undo")
        check("the change can be taken back, with the edits made before it",
              exists("draft-remove-1") && text("draft-title-0") == "去超市" && text("draft-step-0-2") == "黄油")
        await click("draft-suggestion-0")
        await pressEscape()
        await pause(0.6)
        check("Escape stops a change and keeps the drafts", exists("draft-remove-1") && !exists("task-drafts-summary"))

        failNext = true
        await click("draft-change")
        await type("再加一步：打印清单")
        await pressReturn()
        await pause(0.3)
        check("a failed request says so and keeps the drafts", exists("task-drafts-retry") && exists("draft-remove-1"))
        await click("task-drafts-retry")
        await pause(0.3)
        check("Try again sends the change again", text("task-drafts-summary") == "加了一步")
        check("the step AI added is there", text("draft-step-0-3") == "打印清单")
        check("a change that went through leaves the box empty", text("draft-change")?.isEmpty == true)

        await click("add-task-field")
        await type("，还有")
        check("changing the text keeps the card and says the drafts are older", exists("task-drafts") && exists("task-drafts-stale"))

        let before = store.state.tasks.count
        await click("task-drafts-add")
        let shop = task(titled: "去超市")
        let meeting = task(titled: "和设计组开会")
        check("adding creates what is left, as edited", store.state.tasks.count == before + 2 && shop != nil && meeting != nil)
        check("drafts keep their steps, time and list",
              shop.map { store.state.steps(of: $0.id).map(\.title) } == ["牛奶", "鸡蛋", "黄油", "打印清单"] && meeting?.reminderAt != nil
                  && meeting.map { store.state.lists[$0.listID]?.title } == "Work")
        check("drafts added in My Day join it", shop?.committedDay == store.today)
        await pause(0.3)
        check("the card closes, the field empties and a toast offers Undo",
              !exists("task-drafts") && (text("add-task-field")?.isEmpty ?? false) && exists("toast"))
        window.makeFirstResponder(nil)
        await pause()
        await menuKey("z")
        check("one undo takes every draft back", store.state.tasks.count == before)

        await click("add-task-field")
        await type("再来一次")
        await click("add-task-ai")
        await pressEscape()
        await pause(0.6)
        check("Escape while the text is read closes the card", !exists("task-drafts"))
        await click("add-task-ai")
        await pause(0.6)
        await click("add-task-field")
        await pressEscape()
        await pause(0.3)
        check("Escape closes the card", !exists("task-drafts"))
        selectAllInField()
        (window.firstResponder as? NSTextView)?.deleteBackward(nil)
        await pause()
    }

    private func recap() async {
        let today = store.today
        func total(_ period: RecapPeriod) -> String {
            "\(model.queries.recap(from: period.start(today: today, calendar: store.calendar), through: today).tasks.count)"
        }
        // Something done today with steps and a note, for the words to draw on.
        guard let notable = store.addTask(title: "Move house", to: .myDay) else { return check("a task to recap", false) }
        _ = store.addStep(title: "Pack boxes", task: notable)
        store.setNote("37 boxes, I counted", task: notable)
        store.toggleCompleted([notable])

        let transport = model.aiTransport
        var asked: [String] = []
        let voices = Dictionary(uniqueKeysWithValues: RecapPrompt.Tone.allCases.map { tone -> (String, Any) in
            (tone.rawValue, ["titles": ["\(tone.rawValue) A", "\(tone.rawValue) B"], "comments": ["\(tone.rawValue) note"], "captions": ["\(tone.rawValue) caption"]])
        })
        let words = String(data: try! JSONSerialization.data(withJSONObject: [
            "voices": voices, "picks": [["n": 1, "reason": "37 boxes"]], "keywords": ["moving"],
        ]), encoding: .utf8)!
        let envelope = try! JSONSerialization.data(withJSONObject: ["output": [["type": "message", "content": [["type": "output_text", "text": words]]]]])
        model.aiTransport = { request in
            asked.append(request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? "")
            return (envelope, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        store.settings.openAIKey = "test-key"
        defer {
            model.aiTransport = transport
            store.settings.openAIKey = ""
            store.deleteTasks([notable])
        }

        await click("sidebar-recap")
        await pause(0.5)
        guard let sheet = window.attachedSheet else { return check("the recap opens as a sheet", false) }
        check("the recap opens on this week", exists("recap-sheet") && text("recap-total") == total(.week))
        await pause(1.5)
        check("its words are asked for with every task in full, steps and notes too",
              asked.count == 1 && asked[0].contains("\"name\":\"recap\"") && asked[0].contains("37 boxes, I counted") && asked[0].contains("Pack boxes"))
        check("the title and note are the ones written for the period", text("recap-title") == "proud A" && text("recap-comment") == "proud note")
        await click("recap-tone-wry", in: sheet)
        check("another tone changes the words without asking again", text("recap-title") == "wry A" && text("recap-comment") == "wry note" && asked.count == 1)
        await click("recap-again", in: sheet)
        check("Another gives the next title", text("recap-title") == "wry B")
        await click("recap-today", in: sheet)
        await pause(0.4)
        check("Today counts what was done today", text("recap-total") == total(.today) && asked.count == 2)
        await click("recap-year", in: sheet)
        await pause(0.4)
        check("This year counts the whole year", text("recap-total") == total(.year))
        await click("recap-week", in: sheet)
        await pause(0.4)
        check("going back to a period asks nothing again", asked.count == 3)
        await pause(3)
        await snapshot("13-recap", of: sheet)

        let count = store.state.tasks.count
        let ids = store.addTasks((1...90).map { TaskDraft(title: "Done thing \($0)") }, to: .myDay)
        store.toggleCompleted(ids)
        let year = model.queries.recap(from: RecapPeriod.year.start(today: today, calendar: store.calendar), through: today)
        let content = RecapContent(model: model, recap: year, period: .year, writing: nil, tone: .proud, variant: 0)
        let data = ReceiptPrinter.pdf(content, journal: .standard, paper: CGSize(width: 595, height: 842))
        try? data.write(to: output.appendingPathComponent("13-recap.pdf"))
        check("the printed receipt lists everything, over as many pages as it takes", (PDFDocument(data: data)?.pageCount ?? 0) >= 4)
        let renderer = ImageRenderer(content: PosterView(content: content).journal(.standard))
        renderer.scale = 3
        let picture = renderer.cgImage
        check("the picture to share is 1080 × 1440", picture?.width == 1080 && picture?.height == 1440)
        if let picture { try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("13-recap-picture.png")) }
        store.undo()
        store.undo()
        check("the receipt's test tasks are gone again", store.state.tasks.count == count)

        await click("recap-close", in: sheet)
        await pause(0.4)
        check("Close puts the recap away", window.attachedSheet == nil)
    }

    private func completingAndStarring() async {
        store.addTask(title: "Buy milk", to: .myDay)
        await pause(0.6)
        await click("complete-Buy milk")
        check("a ticked task waits a moment before it moves", task(titled: "Buy milk")?.isCompleted == false)
        await pause(0.6)
        check("clicking the circle completes the task", task(titled: "Buy milk")?.isCompleted == true)
        check("clicking the circle does not select the row", model.selectedTasks.isEmpty)
        await click("complete-Buy milk")
        check("clicking again reopens it", task(titled: "Buy milk")?.isCompleted == false)
        await click("complete-Buy milk")
        await click("complete-Buy milk")
        await pause(0.6)
        check("a second click during the moment takes the tick back", task(titled: "Buy milk")?.isCompleted == false)
        await click("star-Buy milk")
        check("clicking the star marks it important", task(titled: "Buy milk")?.isImportant == true)
    }

    private func detailPane() async {
        store.addTask(title: "Buy milk", to: .myDay)
        await pause(0.6)
        await click("task-title-Buy milk")
        check("clicking a row opens the detail pane", exists("detail-pane"))
        guard let id = task(titled: "Buy milk")?.id else { return }

        await click("add-step-field")
        await type("Oat milk")
        await pressReturn()
        await type("Whole milk")
        await pressReturn()
        check("Return adds a step and keeps focus for the next", store.state.steps(of: id).map(\.title) == ["Oat milk", "Whole milk"])

        await click("step-complete-Oat milk")
        check("step can be completed", store.state.steps(of: id).first?.isCompleted == true)

        await click("detail-note")
        await type("From the corner shop")
        check("note saves while typing", store.state.tasks[id]?.note == "From the corner shop")

        await click("detail-myday-remove")
        check("detail pane removes from My Day", store.state.tasks[id]?.committedDay == nil)
        // The row left My Day, so the selection stays but its row is gone. Bring it back through the model.
        store.toggleMyDay([id])
        model.selectedTasks = [id]
        await pause()

        store.setDueDay(store.today, tasks: [id])
        store.setRecurrence(.weekly, task: id)
        await pause()
        check("due date shows in the pane", text("detail-due") != nil || exists("detail-due"))
        await snapshot("02-detail")

        await click("detail-title")
        selectAllInField()
        await type("Buy oat milk")
        await pressReturn()
        check("title edit commits on Return", store.state.tasks[id]?.title == "Buy oat milk")

        await click("detail-hide")
        check("hide button closes the detail pane", !exists("detail-pane"))
    }

    private func navigation() async {
        await click("sidebar-planned")
        check("sidebar selects Planned", model.selection == .planned && text("pane-title") == L("Planned"))
        check("Planned shows a Today section", exists("section-\(L("Today"))"))
        await snapshot("03-planned")

        await click("sidebar-all")
        check("sidebar selects All", model.selection == .all)
        await snapshot("04-all")

        await click("sidebar-important")
        check("sidebar selects Important", model.selection == .important)
        await type("")
        await click("add-task-field")
        await type("Starred from here")
        await pressReturn()
        check("task added in Important is starred", task(titled: "Starred from here")?.isImportant == true)
        await snapshot("05-important")
    }

    private func undoAndRedo() async {
        await click("add-task-field")
        await type("Undo me")
        await pressReturn()
        let count = store.state.tasks.count
        // Focus sits in an emptied text field, whose own undo must not swallow document undo for ever.
        window.makeFirstResponder(nil)
        await pause()
        await menuKey("z")
        check("⌘Z undoes the last add", store.state.tasks.count == count - 1)
        await menuKey("z", [.command, .shift])
        check("⌘⇧Z redoes it", store.state.tasks.count == count)
    }

    private func lists() async {
        await click("new-list")
        check("New list opens the sticker card", exists("new-list-name"))
        await type("Reading")
        await snapshot("06a-new-list")
        await pressReturn()
        let list = store.state.lists.values.first { $0.title == "Reading" }
        check("new list takes the typed name", list != nil)
        check("new list card closes", !exists("new-list-name"))
        check("new list is selected", list.map { model.selection == .list($0.id) } ?? false)
        await snapshot("06b-empty-list")

        await click("add-task-field")
        await type("Read a novel")
        await pressReturn()
        check("task lands in the selected list", task(titled: "Read a novel")?.listID == list?.id)

        await click("complete-Read a novel")
        // The tick waits 0.6 s, then the rows take 0.3 s to move: click the header only once it has settled.
        await pause(1.0)
        check("completed section appears", exists("section-\(L("Completed"))"))
        await click("section-\(L("Completed"))")
        await pause(0.4)
        check("completed section collapses", !exists("task-title-Read a novel"))
        await click("section-\(L("Completed"))")
        await pause(0.4)
        check("completed section expands", exists("task-title-Read a novel"))
        await snapshot("06-list")

        await click("new-group")
        await pause(0.4)
        guard let card = popover else { return check("New group opens its card", false) }
        await type("Hobbies", in: card)
        await click("group-icon-leaf", in: card)
        await click("group-colour-sage", in: card)
        await snapshot("06c-new-group", of: card)
        await click("group-primary", in: card)
        await pause(0.4)
        let made = store.state.groups.values.first { $0.name == "Hobbies" }
        check("the new group's card makes it as picked", made?.icon == .leaf && made?.color == .sage)
        check("and closes", popover == nil)
        check("an empty group shows a spot to drag lists to", exists("group-empty-Hobbies"))
        await snapshot("06f-empty-group")
        guard let group = made?.id, let reading = list?.id else { return }
        store.moveList(reading, toGroup: group)
        store.createList(title: "Poems", group: group, sticker: Sticker(.cloud, .blue))
        store.addTask(title: "Read poems", to: .list(reading))
        await pause(0.4)

        await click("group-Hobbies")
        await pause(0.5)
        check("a click anywhere on a group's row folds it", store.state.groups[group]?.isExpanded == false)
        check("a folded group counts what is left in its lists", text("group-left-Hobbies") == "1")
        await snapshot("06e-folded-group")
        await click("group-Hobbies")
        await pause(0.5)
        check("and another unfolds it", store.state.groups[group]?.isExpanded == true)

        // What the pencil under the pointer and the context menu do.
        model.editingGroup = group
        await pause(0.4)
        guard let editor = popover else { return check("the group's card opens", false) }
        await click("group-icon-book", in: editor)
        await click("group-colour-pink", in: editor)
        check("a pick shows at once", store.state.groups[group].map { $0.icon == .book && $0.color == .pink } == true)
        await snapshot("06d-group-card")
        await click("group-secondary", in: editor)
        await pause(0.4)
        check("Revert puts the group back as it was", store.state.groups[group].map { $0.icon == .leaf && $0.color == .sage } == true)
        check("and closes the card", popover == nil)
    }

    /// A popover open over the window, such as a group's card.
    private var popover: NSWindow? {
        NSApp.windows.first { $0.isVisible && String(describing: Swift.type(of: $0)).contains("Popover") }
    }

    private func search() async {
        store.addTask(title: "Read a novel", to: .all)
        await menuKey("f")
        await type("novel")
        check("search finds across lists", exists("task-title-Read a novel"))
        await snapshot("07-search")
        model.search = ""
        await pause()
        check("clearing search restores the list", exists("pane-title"))
    }

    private func suggestions() async {
        await click("sidebar-myDay")
        check("no row selected on My Day", model.selectedTasks.isEmpty)
        await click("toggle-suggestions")
        check("suggestions pane opens", exists("suggestions-pane"))
        await snapshot("08-suggestions")
        guard let suggestion = model.queries.suggestions().first?.tasks.first else {
            check("demo data offers a suggestion", false)
            return
        }
        await click("suggest-add-\(suggestion.title)")
        check("+ moves the suggestion into My Day", store.state.tasks[suggestion.id]?.committedDay == store.today)
        await click("toggle-suggestions")
        check("suggestions pane closes", !exists("suggestions-pane"))
    }

    private func keyboard() async {
        if let milk = store.addTask(title: "Buy oat milk", to: .myDay) {
            store.setDueDay(store.today, tasks: [milk])
            store.setRecurrence(.weekly, task: milk)
        }
        await pause(0.6)
        await click("task-title-Buy oat milk")
        guard let id = task(titled: "Buy oat milk")?.id else {
            check("task to drive by keyboard exists", false)
            return
        }
        let wasImportant = store.state.tasks[id]?.isImportant ?? false
        await menuKey("i", [.command, .shift])
        check("⌘⇧I toggles importance", store.state.tasks[id]?.isImportant == !wasImportant)
        await menuKey("d")
        check("⌘D toggles completion", store.state.tasks[id]?.isCompleted == true)
        check("completing a repeating task spawns the next", store.state.tasks.values.contains {
            $0.title == "Buy oat milk" && !$0.isCompleted && $0.id != id
        })
        await menuKey("n")
        await type("From menu")
        await pressReturn()
        check("⌘N focuses the add field", task(titled: "From menu") != nil)
    }

    private func quickAddPanel() async {
        quickAdd.show()
        await pause(0.5)
        check("quick add panel opens", quickAdd.isVisible)
        guard let panel = quickAdd.panelWindow, let editor = panel.firstResponder as? NSTextView else {
            check("quick add field has focus", false)
            quickAdd.close()
            return
        }
        editor.insertText("Quick thought", replacementRange: editor.selectedRange())
        await pause()
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        await pause()
        check("Return files the task in the inbox", task(titled: "Quick thought")?.listID == store.state.inbox?.id)
        check("quick add panel closes", !quickAdd.isVisible)
    }

    private func sidebarClearsSearch() async {
        window.makeKeyAndOrderFront(nil)
        await pause()
        model.search = "milk"
        await pause()
        await click("sidebar-\(model.selection.smartKey ?? "myDay")")
        check("clicking the current list ends a search", !model.isSearching)
    }

    private func persistence() async {
        // Reads the file through a second connection, so this proves it reached disk.
        let path = model.dataDirectory.appendingPathComponent("todo.sqlite").path
        let onDisk = try? Database(path: path).load()
        check("database on disk matches memory", onDisk == store.state)
    }

    private func appearance() async {
        let config = model.dataDirectory.appendingPathComponent("config")
        let night = model.dataDirectory.appendingPathComponent("themes/Night")
        try? """
            background = #1e1e2e
            foreground = #cdd6f4
            selection-background = #313244
            sticker-border = #45475a
            paper = dot
            paper-line-color = #45475a
            stickers = true
            """.write(to: night, atomically: true, encoding: .utf8)
        try? "theme = Night\n".write(to: config, atomically: true, encoding: .utf8)
        await pause(1.8)
        check("saving the config switches to a dark theme file", NSApp.appearance?.name == .darkAqua)
        await snapshot("09-theme-night")
        try? "theme = Journal\n".write(to: config, atomically: true, encoding: .utf8)
        await pause(1.8)
        check("and back to Journal", NSApp.appearance?.name == .aqua)
        await click("sidebar-all")
        model.setMinified(true)
        await pause(0.8)
        check("minified view hides the sidebar", !exists("new-list"))
        await snapshot("10-minified")
        model.setMinified(false)
        await pause(0.8)
    }

    // MARK: Reading the app

    private func task(titled title: String) -> TodoTask? {
        store.state.tasks.values
            .filter { $0.title == title && !$0.isCompleted }
            .first ?? store.state.tasks.values.first { $0.title == title }
    }

    private func check(_ name: String, _ condition: Bool) {
        print("\(condition ? "PASS" : "FAIL") \(name)")
        fflush(stdout)
        if !condition { failures += 1 }
    }

    private func exists(_ identifier: String) -> Bool { TestRegistry.visible(identifier) != nil }

    private func text(_ identifier: String) -> String? { TestRegistry.visible(identifier)?.value }

    // MARK: Driving the app

    private func pause(_ seconds: Double = 0.25) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// Clicks the centre of an element with real mouse events, so that hit testing decides what happens.
    private func click(_ identifier: String, in target: NSWindow? = nil) async {
        let window = target ?? self.window
        guard let frame = TestRegistry.visible(identifier)?.frame else {
            check("element exists: \(identifier)", false)
            return
        }
        // SwiftUI's global space is the whole window's with its origin at the top left; AppKit's starts at
        // the bottom left. A popover's content sits inset in its window, so go by the window, not the content.
        let point = NSPoint(x: frame.midX, y: window.frame.height - frame.midY)
        let hit = window.contentView?.superview?.hitTest(point).map { String(describing: Swift.type(of: $0)) } ?? "nil"
        // A click on a window that is not key only brings it forward, so say when another app took the focus.
        let away = NSApp.isActive ? "" : " (not key: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?") is in front)"
        print("click \(identifier) at \(point) hit \(hit)\(away)")
        window.makeKeyAndOrderFront(nil)
        // NSTableView handles mouse-down in a tracking loop that pulls the mouse-up from the event
        // queue, so the up has to be queued before the down is delivered.
        NSApp.postEvent(mouseEvent(.leftMouseUp, at: point, in: window), atStart: false)
        NSApp.sendEvent(mouseEvent(.leftMouseDown, at: point, in: window))
        await pause()
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: type == .leftMouseDown ? 1 : 0
        )!
    }

    /// Goes through the focused text view's input path, which is where real keystrokes end up.
    private func type(_ text: String, in target: NSWindow? = nil) async {
        guard !text.isEmpty else { return }
        if let editor = (target ?? window).firstResponder as? NSTextView {
            editor.insertText(text, replacementRange: editor.selectedRange())
        } else {
            check("a text field has focus to type \"\(text)\"", false)
        }
        await pause()
    }

    private func selectAllInField() {
        (window.firstResponder as? NSTextView)?.selectAll(nil)
    }

    private func pressReturn(_ modifiers: NSEvent.ModifierFlags = []) async {
        await press("\r", keyCode: 36, modifiers)
    }

    private func pressEscape() async {
        await press("\u{1b}", keyCode: 53)
    }

    private func press(_ characters: String, keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async {
        let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
        NSApp.sendEvent(event)
        await pause()
    }

    /// Every item in the main menu that has a shortcut.
    private func shortcutItems() -> [NSMenuItem] {
        func walk(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { item -> [NSMenuItem] in
                (item.keyEquivalent.isEmpty ? [] : [item]) + (item.submenu.map(walk) ?? [])
            }
        }
        return NSApp.mainMenu.map(walk) ?? []
    }

    private static let relevantModifiers: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

    /// Finds the item bound to a shortcut and fires it. Synthetic key events do not match menu items the
    /// way hardware events do (a synthetic ⌘⇧Z can land on Undo), so this checks the binding directly.
    private func menuKey(_ key: String, _ modifiers: NSEvent.ModifierFlags = [.command]) async {
        let match = shortcutItems().first {
            $0.keyEquivalent.lowercased() == key
                && $0.keyEquivalentModifierMask.intersection(Self.relevantModifiers) == modifiers
        }
        let name = "\(modifiers.contains(.shift) ? "⌘⇧" : "⌘")\(key.uppercased())"
        guard let match, let menu = match.menu, let index = Optional(menu.index(of: match)) else {
            check("menu has shortcut \(name)", false)
            return
        }
        // AppKit validates a menu before it acts on a shortcut; do the same before reading the state.
        menu.update()
        await pause(0.1)
        check("\(name) is \"\(match.title)\" and enabled", match.isEnabled)
        menu.performActionForItem(at: index)
        await pause()
    }

    /// Two items with one shortcut means one of them silently never fires.
    private func shortcutsAreUnique() {
        let keys = shortcutItems().map {
            "\($0.keyEquivalentModifierMask.intersection(Self.relevantModifiers).rawValue)-\($0.keyEquivalent.lowercased())"
        }
        let duplicates = Dictionary(grouping: keys, by: { $0 }).filter { $0.value.count > 1 }.keys
        print("shortcuts: " + shortcutItems().map { "\($0.keyEquivalent)=\($0.title)" }.joined(separator: ", "))
        check("no two menu items share a shortcut (\(duplicates.sorted()))", duplicates.isEmpty)
    }

    private func snapshot(_ name: String, of target: NSWindow? = nil) async {
        await pause(0.3)
        let window = target ?? self.window
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            check("snapshot \(name)", false)
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            check("snapshot \(name)", false)
            return
        }
        try? png.write(to: output.appendingPathComponent("\(name).png"))
    }
}

/// Where each `testID`-tagged control is. Entries outlive their view: geometry callbacks only fire on a
/// change, so a control that comes back to the same spot would otherwise never be known again.
enum TestRegistry {
    struct Entry {
        var frame: CGRect = .zero
        var value: String?
        var isVisible = true
    }
    @MainActor static var entries: [String: Entry] = [:]

    @MainActor static func visible(_ id: String) -> Entry? {
        entries[id].flatMap { $0.isVisible ? $0 : nil }
    }
}
#endif

extension View {
    /// Names a control for accessibility and, in debug builds, for the self-test to find and click.
    func testID(_ id: String, value: String? = nil) -> some View {
        #if DEBUG
        return accessibilityIdentifier(id)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                TestRegistry.entries[id, default: .init()].frame = frame
            }
            .onAppear {
                TestRegistry.entries[id, default: .init()].isVisible = true
                TestRegistry.entries[id]?.value = value
            }
            .onChange(of: value) { _, newValue in TestRegistry.entries[id]?.value = newValue }
            .onDisappear { TestRegistry.entries[id]?.isVisible = false }
        #else
        return accessibilityIdentifier(id)
        #endif
    }
}
