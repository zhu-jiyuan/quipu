#if DEBUG
import AppKit
import CryptoKit
import PDFKit
import SwiftUI
import TodoCore

private func reply(_ answer: [String: Any]) -> Data {
    let text = String(data: try! JSONSerialization.data(withJSONObject: answer), encoding: .utf8)!
    return try! JSONSerialization.data(withJSONObject: ["output": [["type": "message", "content": [["type": "output_text", "text": text]]]]])
}

extension SelfTest {
    func addingTasks() async {
        await ui.click("add-task-field")
        await ui.type("Buy milk")
        await ui.pressReturn()
        let milk = task(titled: "Buy milk")
        check("typed task is created", milk != nil)
        check("task added in My Day joins My Day", milk?.committedDay == store.today)
        check("add field clears after submit", ui.text("add-task-field")?.isEmpty ?? false)

        check("plain text shows no date chips", !ui.exists("add-task-chips"))
        await ui.type("周五下午3点交报告 #work")
        check("a recognised date shows as a chip while typing", ui.exists("add-task-chips"))
        await ui.pressReturn()
        let report = task(titled: "交报告")
        check("Chinese date is parsed from the title", report?.reminderAt != nil && report?.dueDay != nil)
        check("#tag becomes a category", report?.categories == ["work"])

        await ui.type("Read Friday notes")
        check("a recognised day shows as a chip", ui.exists("chip-day"))
        await ui.snapshot("01a-chips")
        await ui.click("chip-day")
        check("the chip's ✕ takes the date back", !ui.exists("add-task-chips"))
        await ui.click("add-task-field")
        await ui.pressReturn()
        let notes = task(titled: "Read Friday notes")
        check("a date taken back stays in the title", notes != nil && notes?.dueDay == nil)
        if let notes { store.deleteTasks([notes.id]) }

        await ui.type("Water plants every 3 days")
        await ui.pressReturn()
        check("recurrence is parsed from the title", task(titled: "Water plants")?.recurrence == Recurrence(unit: .day, interval: 3))
        await ui.snapshot("01-my-day")
    }

    func deletingWithUndo() async {
        await ui.click("add-task-field")
        await ui.type("Throwaway")
        await ui.pressReturn()
        guard let id = task(titled: "Throwaway")?.id else { return check("task to delete exists", false) }
        model.deleteTasks([id])
        await ui.pause(0.4)
        check("deleting shows a toast", ui.exists("toast"))
        await ui.snapshot("11-toast")
        await ui.click("toast-undo")
        check("the toast's Undo brings the task back", store.state.tasks[id] != nil)
        await ui.pause(0.4)
        check("the toast goes away after Undo", !ui.exists("toast"))
        model.deleteTasks([id])
        await ui.pause(0.4)
        await ui.click("add-task-field")
        await ui.type("Another")
        await ui.pressReturn()
        await ui.pause(0.4)
        check("a later change takes the toast away", !ui.exists("toast"))
    }

    func draftingWithAI() async {
        await ui.click("sidebar-myDay")
        var sent: [URLRequest] = []
        var failNext = false
        let tomorrow = store.today.adding(days: 1, calendar: store.calendar).description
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
        let refusal = try! JSONSerialization.data(withJSONObject: ["error": [
            "message": "Unsupported parameter: 'reasoning.effort' is not supported with this model.",
            "param": "reasoning.effort", "code": "unsupported_parameter",
        ]])
        let busy = try! JSONSerialization.data(withJSONObject: ["error": ["message": "The server is busy."]])
        func input(_ request: URLRequest) -> [[String: String]] {
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            return body?["input"] as? [[String: String]] ?? []
        }
        model.drafter.openAI.transport = { request in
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
        await ui.click("add-task-field")
        await ui.type("明天去超市买牛奶和鸡蛋，周五下午3点和设计组开会，每月交水电费")
        check("without a key there is no AI button", !ui.exists("add-task-ai"))
        store.settings.openAIKey = "test-key"
        await ui.pause()
        check("with a key the AI button shows", ui.exists("add-task-ai"))
        check("the default model is used until another is chosen", model.drafter.openAI.model == OpenAI.defaultModel)
        let listed = try? await model.drafter.openAI.models()
        check("the model list keeps text models, newest first", listed == ["gpt-6-luna", "o3", "gpt-4o-mini"])
        store.settings.openAIModel = "gpt-4o-mini"
        await ui.pressReturn([.command])
        check("⌘↩ asks AI and shows the card", ui.exists("task-drafts"))
        check("the card holds a place for the drafts while AI reads", ui.exists("task-drafts-cancel"))
        await ui.pause(0.6)
        let bodies = sent.map { $0.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? "" }
        check("the request carries the text, the key and the chosen model",
              bodies.last?.contains("交水电费") == true && bodies.last?.contains("gpt-4o-mini") == true
                  && sent.last?.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
        check("a model that does not reason is asked again without the setting",
              bodies.count == 2 && bodies[0].contains("reasoning") && !bodies[1].contains("reasoning"))
        check("the card lists every draft", ui.exists("draft-remove-2"))
        await ui.snapshot("12-ai-drafts")

        await ui.click("draft-title-0")
        ui.selectAll()
        await ui.type("去超市")
        check("a draft's title is edited in place", ui.text("draft-title-0") == "去超市")
        await ui.click("draft-step-0-1")
        await ui.pressReturn()
        check("Return in a step starts the next one", ui.exists("draft-step-0-2") && ui.text("draft-step-0-2")?.isEmpty == true)
        await ui.type("黄油")
        check("the new step takes the typing", ui.text("draft-step-0-2") == "黄油")
        await ui.pressReturn()
        await ui.pressReturn()
        await ui.pause(0.3)
        check("Return in an empty step ends the steps", !ui.exists("draft-step-0-3") && ui.text("draft-step-0-2") == "黄油")
        await ui.click("draft-remove-2")
        await ui.pause(0.3)
        check("a draft can be dropped", !ui.exists("draft-remove-2"))

        let asked = sent.count
        await ui.click("draft-suggestion-0")
        await ui.pause(0.6)
        let change = sent.last.map(input) ?? []
        check("a suggestion asks AI for that change",
              sent.count > asked && change.count == 3 && change[2]["content"] == L("Make it one task"))
        check("the drafts go with the change as edited",
              change.count == 3 && change[1]["content"]?.contains("黄油") == true && change[1]["content"]?.contains("交水电费") == false)
        check("AI's change shows what it did", ui.text("task-drafts-summary") == "合成了一个任务" && ui.exists("draft-new-0"))
        await ui.snapshot("12b-ai-change")
        await ui.click("task-drafts-undo")
        check("the change can be taken back, with the edits made before it",
              ui.exists("draft-remove-1") && ui.text("draft-title-0") == "去超市" && ui.text("draft-step-0-2") == "黄油")
        await ui.click("draft-suggestion-0")
        await ui.pressEscape()
        await ui.pause(0.6)
        check("Escape stops a change and keeps the drafts", ui.exists("draft-remove-1") && !ui.exists("task-drafts-summary"))

        failNext = true
        await ui.click("draft-change")
        await ui.type("再加一步：打印清单")
        await ui.pressReturn()
        await ui.pause(0.3)
        check("a failed request says so and keeps the drafts", ui.exists("task-drafts-retry") && ui.exists("draft-remove-1"))
        await ui.click("task-drafts-retry")
        await ui.pause(0.3)
        check("Try again sends the change again", ui.text("task-drafts-summary") == "加了一步")
        check("the step AI added is there", ui.text("draft-step-0-3") == "打印清单")
        check("a change that went through leaves the box empty", ui.text("draft-change")?.isEmpty == true)

        await ui.click("add-task-field")
        await ui.type("，还有")
        check("changing the text keeps the card and says the drafts are older", ui.exists("task-drafts") && ui.exists("task-drafts-stale"))

        let before = store.state.tasks.count
        await ui.click("task-drafts-add")
        let shop = task(titled: "去超市")
        let meeting = task(titled: "和设计组开会")
        check("adding creates what is left, as edited", store.state.tasks.count == before + 2 && shop != nil && meeting != nil)
        check("drafts keep their steps, time and list",
              shop.map { store.state.steps(of: $0.id).map(\.title) } == ["牛奶", "鸡蛋", "黄油", "打印清单"] && meeting?.reminderAt != nil
                  && meeting.map { store.state.lists[$0.listID]?.title } == "Work")
        check("drafts added in My Day join it", shop?.committedDay == store.today)
        await ui.pause(0.3)
        check("the card closes, the field empties and a toast offers Undo",
              !ui.exists("task-drafts") && (ui.text("add-task-field")?.isEmpty ?? false) && ui.exists("toast"))
        ui.window.makeFirstResponder(nil)
        await ui.pause()
        await ui.menuKey("z")
        check("one undo takes every draft back", store.state.tasks.count == before)

        await ui.click("add-task-field")
        await ui.type("再来一次")
        await ui.click("add-task-ai")
        await ui.pressEscape()
        await ui.pause(0.6)
        check("Escape while the text is read closes the card", !ui.exists("task-drafts"))
        await ui.click("add-task-ai")
        await ui.pause(0.6)
        await ui.click("add-task-field")
        await ui.pressEscape()
        await ui.pause(0.3)
        check("Escape closes the card", !ui.exists("task-drafts"))
        ui.selectAll()
        (ui.window.firstResponder as? NSTextView)?.deleteBackward(nil)
        await ui.pause()
    }

    func recap() async {
        let today = store.today
        func total(_ period: RecapPeriod) -> String {
            "\(model.queries.recap(from: period.start(today: today, calendar: store.calendar), through: today).tasks.count)"
        }
        guard let notable = store.addTask(title: "Move house", to: .myDay) else { return check("a task to recap", false) }
        _ = store.addStep(title: "Pack boxes", task: notable)
        store.setNote("37 boxes, I counted", task: notable)
        store.toggleCompleted([notable])

        var asked: [String] = []
        let voices = Dictionary(uniqueKeysWithValues: RecapPrompt.Tone.allCases.map { tone -> (String, Any) in
            (tone.rawValue, ["titles": ["\(tone.rawValue) A", "\(tone.rawValue) B"], "comments": ["\(tone.rawValue) note"], "captions": ["\(tone.rawValue) caption"]])
        })
        let envelope = reply(["voices": voices, "picks": [["n": 1, "reason": "37 boxes"]], "keywords": ["moving"]])
        model.drafter.openAI.transport = { request in
            asked.append(request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? "")
            return (envelope, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        store.settings.openAIKey = "test-key"

        await ui.click("sidebar-recap")
        await ui.pause(0.5)
        guard let sheet = ui.window.attachedSheet else { return check("回忆 opens as a sheet", false) }
        check("回忆 opens on what is kept, with nothing kept yet", ui.exists("memories-sheet") && !ui.exists("recap-sheet"))
        await ui.click("memories-make", in: sheet)
        await ui.pause(0.5)
        check("making a receipt opens on this week", ui.exists("recap-sheet") && ui.text("recap-total") == total(.week))
        await ui.pause(1.5)
        check("its words are asked for with every task in full, steps and notes too",
              asked.count == 1 && asked[0].contains("\"name\":\"recap\"") && asked[0].contains("37 boxes, I counted") && asked[0].contains("Pack boxes"))
        check("the title and note are the ones written for the period", ui.text("recap-title") == "proud A" && ui.text("recap-comment") == "proud note")
        await ui.click("recap-tone-wry", in: sheet)
        check("another tone changes the words without asking again", ui.text("recap-title") == "wry A" && ui.text("recap-comment") == "wry note" && asked.count == 1)
        await ui.click("recap-again", in: sheet)
        check("Another gives the next title", ui.text("recap-title") == "wry B")
        await ui.click("recap-today", in: sheet)
        await ui.pause(0.4)
        check("Today counts what was done today", ui.text("recap-total") == total(.today) && asked.count == 2)
        await ui.click("recap-year", in: sheet)
        await ui.pause(0.4)
        check("This year counts the whole year", ui.text("recap-total") == total(.year))
        await ui.click("recap-week", in: sheet)
        await ui.pause(0.4)
        check("going back to a period asks nothing again", asked.count == 3)
        await ui.pause(3)
        await ui.snapshot("13-recap", of: sheet)

        let count = store.state.tasks.count
        let ids = store.addTasks((1...90).map { TaskDraft(title: "Done thing \($0)") }, to: .myDay)
        store.toggleCompleted(ids)
        let year = model.queries.recap(from: RecapPeriod.year.start(today: today, calendar: store.calendar), through: today)
        let content = RecapContent(store: store, today: today, recap: year, period: .year, writing: nil, tone: .proud, variant: 0)
        let data = ReceiptPrinter.pdf(content, journal: .standard, paper: CGSize(width: 595, height: 842))
        try? data.write(to: output.appendingPathComponent("13-recap.pdf"))
        check("the printed receipt lists everything, over as many pages as it takes", (PDFDocument(data: data)?.pageCount ?? 0) >= 4)
        let picture = PosterView.picture(of: content, journal: .standard)
        check("the picture to share is 1080 × 1440", picture?.width == 1080 && picture?.height == 1440)
        if let picture { try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("13-recap-picture.png")) }
        store.undo()
        store.undo()
        check("the receipt's test tasks are gone again", store.state.tasks.count == count)

        await ui.click("recap-keep", in: sheet)
        await ui.pause(0.5)
        let kept = store.state.keptRecaps.values.first
        let keptTitle = kept.flatMap { try? JSONDecoder().decode(RecapContent.self, from: Data($0.content.utf8)) }?.title
        check("收进回忆 keeps the receipt and goes back to 回忆", store.state.keptRecaps.count == 1 && ui.exists("memories-sheet"))
        check("the kept receipt has its card, as it was printed", keptTitle == "wry A" && ui.exists("memory-wry A"))
        await ui.snapshot("13-memories", of: sheet)
        await ui.click("memories-close", in: sheet)
        await ui.pause(0.4)
        check("Close puts 回忆 away", ui.window.attachedSheet == nil)
    }

    func memories() async {
        let trip = store.createList(title: "Trip")
        store.addTask(title: "Book tickets", to: .list(trip))
        store.addTask(title: "Pack bags", to: .list(trip))
        await ui.pause()
        check("a list's right click offers putting it away", ui.contextMenu("sidebar-list-Trip").contains(L("Put away in Memories")))
        model.open(.list(trip))
        await ui.pause()
        check("an unfinished list offers no putting away", !ui.exists("put-away"))
        store.toggleCompleted(store.state.tasks(inList: trip).map(\.id))
        await ui.pause(0.3)
        check("a finished list offers putting it away in its header", ui.exists("put-away"))
        await ui.click("put-away")
        await ui.pause(0.4)
        check("the list leaves the sidebar and the ui.window goes back to My Day",
              !ui.exists("sidebar-list-Trip") && model.selection == .myDay && store.state.lists[trip]?.isArchived == true)
        check("a note says where it went, with Undo", ui.exists("toast") && model.toast?.message.contains("Trip") == true)

        model.search = "tickets"
        await ui.pause(0.4)
        check("search still finds it, under In Memories", ui.exists("section-\(L("In Memories"))") && ui.exists("memory-hit-Book tickets"))
        await ui.click("memory-hit-Book tickets")
        await ui.pause(0.6)
        guard let sheet = ui.window.attachedSheet else { return check("回忆 opens on the list", false) }
        check("回忆 opens on that list, read-only with a way back", ui.exists("memories-sheet") && ui.exists("memory-Trip") && ui.exists("memory-restore"))
        await ui.snapshot("14-memories-list", of: sheet)
        await ui.click("memory-restore", in: sheet)
        await ui.pause(0.9)
        check("putting it back takes it out of 回忆", store.state.lists[trip]?.isArchived == false && !ui.exists("memory-restore"))
        await ui.click("memories-close", in: sheet)
        await ui.pause(0.4)
        model.search = ""
        await ui.pause(0.3)
        check("the list is in the sidebar again", ui.exists("sidebar-list-Trip"))
    }

    func memoryPocket() async {
        check("with nothing new the pocket carries no number", ui.exists("sidebar-recap") && ui.text("sidebar-recap") == nil)
        store.archiveLists([store.createList(title: "Trip")])
        await ui.pause(0.4)
        check("a list put away since the last look shows as new on the pocket", ui.text("sidebar-recap") == "1")
        await ui.pause(1.2)
        await ui.snapshot("14b-memory-pocket-new")
        await ui.click("sidebar-recap")
        await ui.pause(0.6)
        guard let sheet = ui.window.attachedSheet else { return check("the pocket opens 回忆", false) }
        check("the pocket opens 回忆, and its number goes once seen", ui.exists("memories-sheet") && ui.text("sidebar-recap") == nil)
        store.archiveLists([store.createList(title: "Camping")])
        await ui.click("memories-close", in: sheet)
        await ui.pause(0.4)
        check("what is put away while 回忆 is open is seen too", ui.text("sidebar-recap") == nil)
    }

    func completingAndStarring() async {
        store.addTask(title: "Buy milk", to: .myDay)
        await ui.pause(0.6)
        await ui.click("complete-Buy milk")
        check("a ticked task waits a moment before it moves", task(titled: "Buy milk")?.isCompleted == false)
        await ui.pause(0.6)
        check("clicking the circle completes the task", task(titled: "Buy milk")?.isCompleted == true)
        check("clicking the circle does not select the row", model.selectedTasks.isEmpty)
        await ui.click("complete-Buy milk")
        check("clicking again reopens it", task(titled: "Buy milk")?.isCompleted == false)
        await ui.click("complete-Buy milk")
        await ui.click("complete-Buy milk")
        await ui.pause(0.6)
        check("a second click during the moment takes the tick back", task(titled: "Buy milk")?.isCompleted == false)
        await ui.click("star-Buy milk")
        check("clicking the star marks it important", task(titled: "Buy milk")?.isImportant == true)

        let reading = store.createList(title: "Reading")
        model.open(.list(reading))
        store.addTask(title: "Read a novel", to: .list(reading))
        await ui.pause(0.6)
        await ui.click("complete-Read a novel")
        await ui.pause(1.0)
        check("completed section appears", ui.exists("section-\(L("Completed"))"))
        await ui.click("section-\(L("Completed"))")
        await ui.pause(0.4)
        check("completed section collapses", !ui.exists("task-title-Read a novel"))
        await ui.click("section-\(L("Completed"))")
        await ui.pause(0.4)
        check("completed section expands", ui.exists("task-title-Read a novel"))
    }

    func detailPane() async {
        store.addTask(title: "Buy milk", to: .myDay)
        await ui.pause(0.6)
        await ui.click("task-title-Buy milk")
        check("clicking a row opens the detail pane", ui.exists("detail-pane"))
        guard let id = task(titled: "Buy milk")?.id else { return }

        await ui.click("add-step-field")
        await ui.type("Oat milk")
        await ui.pressReturn()
        await ui.type("Whole milk")
        await ui.pressReturn()
        check("Return adds a step and keeps focus for the next", store.state.steps(of: id).map(\.title) == ["Oat milk", "Whole milk"])

        await ui.click("step-complete-Oat milk")
        check("step can be completed", store.state.steps(of: id).first?.isCompleted == true)

        await ui.click("detail-note")
        await ui.type("From the corner shop")
        check("note saves while typing", store.state.tasks[id]?.note == "From the corner shop")

        await ui.click("detail-myday-remove")
        check("detail pane removes from My Day", store.state.tasks[id]?.committedDay == nil)
        store.toggleMyDay([id])
        model.selectedTasks = [id]
        await ui.pause()

        store.setDueDay(store.today, tasks: [id])
        store.setRecurrence(.weekly, task: id)
        await ui.pause()
        check("due date shows in the pane", ui.text("detail-due") != nil || ui.exists("detail-due"))
        await ui.snapshot("02-detail")

        await ui.click("detail-title")
        ui.selectAll()
        await ui.type("Buy oat milk")
        await ui.pressReturn()
        check("title edit commits on Return", store.state.tasks[id]?.title == "Buy oat milk")

        await ui.click("detail-hide")
        await ui.pause(0.3)
        check("hide button closes the detail pane", !ui.exists("detail-pane"))
    }

    func navigation() async {
        let below = { (upper: String, lower: String) in (self.ui.frame(of: lower)?.minY ?? 0) - (self.ui.frame(of: upper)?.maxY ?? 0) }
        check("the inbox sits with the smart lists, apart from the lists made",
              below("sidebar-all", "sidebar-list-Tasks") < 6 && below("sidebar-list-Tasks", "sidebar-list-Work") > 12)

        await ui.click("sidebar-planned")
        check("sidebar selects Planned", model.selection == .planned && ui.text("pane-title") == L("Planned"))
        check("Planned shows a Today section", ui.exists("section-\(L("Today"))"))
        await ui.snapshot("03-planned")

        await ui.click("sidebar-all")
        check("sidebar selects All", model.selection == .all)
        await ui.snapshot("04-all")

        await ui.click("sidebar-important")
        check("sidebar selects Important", model.selection == .important)
        await ui.click("add-task-field")
        await ui.type("Starred from here")
        await ui.pressReturn()
        check("task added in Important is starred", task(titled: "Starred from here")?.isImportant == true)
        await ui.snapshot("05-important")
    }

    func undoAndRedo() async {
        await ui.click("add-task-field")
        await ui.type("Undo me")
        await ui.pressReturn()
        let count = store.state.tasks.count
        ui.window.makeFirstResponder(nil)
        await ui.pause()
        await ui.menuKey("z")
        check("⌘Z undoes the last add", store.state.tasks.count == count - 1)
        await ui.menuKey("z", [.command, .shift])
        check("⌘⇧Z redoes it", store.state.tasks.count == count)
    }

    func newList() async {
        let next = store.nextSticker
        let bar = ui.frame(of: "new-list"), lowest = ui.frame(of: "sidebar-list-Launch plan"), field = ui.frame(of: "add-task-field")
        check("the next sticker sits at the foot of the sidebar, under every group", (bar?.minY ?? 0) > (lowest?.maxY ?? .infinity))
        check("on the line of the add field", abs((bar?.midY ?? 0) - (field?.midY ?? -9)) < 1)
        await ui.click("new-list")
        await ui.pause(0.4)
        guard case .list(let made)? = store.state.sidebarItems.last, let card = ui.popover else {
            return check("the next sticker makes a list at the foot and opens its card", false)
        }
        check("the next sticker makes an untitled list at the foot, under every group, and opens it",
              store.state.lists[made]?.title == L("Untitled list") && model.selection == .list(made))
        check("with the card Edit… opens, ready to type its name", card.firstResponder is NSTextView && ui.exists("look-done"))
        let shape = Sticker.Shape.allCases.first { $0 != next.shape }!
        await ui.click("look-shape-\(shape.rawValue)", in: card)
        await ui.click("look-name", in: card)
        await ui.type("Reading", in: card)
        check("the list changes as the card does", store.state.lists[made].map { $0.title == "Reading" && $0.sticker.shape == shape } == true)
        await ui.snapshot("06a-new-list", of: card)
        await ui.pressReturn(in: card)
        await ui.pause(0.4)
        check("Return keeps it and closes the card", store.state.lists[made] != nil && ui.popover == nil)
        await ui.type("Read a novel")
        await ui.pressReturn()
        check("and its add field takes the first task", task(titled: "Read a novel")?.listID == made)

        await ui.click("new-list")
        await ui.pause(0.4)
        let discarded = store.state.sidebarItems.last
        if let card = ui.popover { await ui.click("look-revert", in: card) }
        await ui.pause(0.3)
        check("Revert takes the new list away again", discarded.map { !store.state.sidebarItems.contains($0) } ?? false && ui.popover == nil)

        await ui.click("new-list")
        await ui.pause(0.4)
        if let card = ui.popover { await ui.type("Errands", in: card) }
        await ui.click("sidebar-list-Work")
        await ui.pause(0.4)
        let work = list(titled: "Work")?.id
        check("a click elsewhere keeps it as typed", list(titled: "Errands") != nil)
        check("and leaves open what was clicked", work.map { model.selection == .list($0) } ?? false)

        let later = store.createGroup(name: "Later")
        await ui.pause(0.4)
        await ui.click("group-empty-Later")
        await ui.pause(0.4)
        check("an empty group's next sticker makes a list in it, with its card", store.state.lists(inGroup: later).count == 1 && ui.popover != nil)
        if let card = ui.popover {
            await ui.type("Poems", in: card)
            await ui.pressReturn(in: card)
        }
        await ui.pause(0.3)
        check("named on the card", list(titled: "Poems")?.groupID == later)
    }

    func groupRows() async {
        await ui.menuKey("l", [.command, .shift])
        await ui.pause(0.4)
        guard case .group(let group)? = store.state.sidebarItems.last, let made = ui.popover else {
            return check("New group makes a group at the foot and opens its card", false)
        }
        check("New group makes an untitled group at the foot, with its card", store.state.groups[group]?.name == L("Untitled group"))
        await ui.type("Hobbies", in: made)
        await ui.pressReturn(in: made)
        await ui.pause(0.4)
        check("Return keeps it, a plain folder named on the card",
              store.state.groups[group].map { $0.name == "Hobbies" && $0.icon == .folder } == true && ui.popover == nil)
        check("an empty group shows only its next sticker, to make or drag lists to", ui.exists("group-empty-Hobbies"))
        await ui.snapshot("06f-empty-group")

        model.edit(.group(group))
        await ui.pause(0.4)
        guard let card = ui.popover else { return check("Edit… opens the group's card", false) }
        await ui.click("look-icon-leaf", in: card)
        await ui.click("look-colour-sage", in: card)
        await ui.snapshot("06c-group-card", of: card)
        await ui.click("look-done", in: card)
        await ui.pause(0.4)
        check("picks on the card stay after Done", store.state.groups[group].map { $0.icon == .leaf && $0.color == .sage } == true)
        check("and Done closes the card", ui.popover == nil)

        let poems = store.createList(title: "Poems", group: group)
        store.addTask(title: "Read poems", to: .list(poems))
        await ui.pause(0.4)
        await ui.click("group-Hobbies")
        await ui.pause(0.5)
        check("a click anywhere on a group's row folds it", store.state.groups[group]?.isExpanded == false)
        check("a folded group counts what is left in its lists", ui.text("group-left-Hobbies") == "1")
        await ui.snapshot("06e-folded-group")
        func nameX(_ id: String) -> CGFloat { ui.frame(of: id)?.minX ?? -99 }
        check("a folded group's name lines up with an open one's", abs(nameX("group-name-Hobbies") - nameX("group-name-Projects")) < 1)
        await ui.click("group-Hobbies")
        await ui.pause(0.5)
        check("and another click unfolds it", store.state.groups[group]?.isExpanded == true)
        check("a group's name lines up with the names of its lists", abs(nameX("group-name-Hobbies") - nameX("sidebar-title-Poems")) < 1)
    }

    func listCard() async {
        guard let home = list(titled: "Home")?.id else {
            return check("the seeded list Home is there", false)
        }
        model.edit(.list(home))
        await ui.pause(0.4)
        guard let card = ui.popover else { return check("Edit… opens the list's card", false) }
        let before = store.state.lists[home]?.sticker
        await ui.click("look-shape-heart", in: card)
        await ui.click("look-colour-pink", in: card)
        check("a pick shows at once", store.state.lists[home]?.sticker == Sticker(.heart, .pink))
        await ui.snapshot("06d-list-card", of: card)
        await ui.click("look-revert", in: card)
        await ui.pause(0.4)
        check("Revert puts the list back as it was", store.state.lists[home]?.sticker == before)
        check("and closes the card", ui.popover == nil)
    }

    func listDrag() async {
        guard let work = list(titled: "Work")?.id, let home = list(titled: "Home")?.id, let launch = list(titled: "Launch plan")?.id,
              let projects = store.state.groups.values.first(where: { $0.name == "Projects" })?.id
        else { return check("the seeded lists and group are there", false) }

        let before = await ui.drag(.lists([home]), onto: "sidebar-list-Work", offset: -8)
        check("a list dropped on the top half of another goes before it", before && store.state.lists(inGroup: nil).map(\.id) == [home, work])
        let out = await ui.drag(.lists([launch]), onto: "sidebar-list-Work", offset: 8)
        check("on the bottom half it goes after it, out of its group", out && store.state.lists(inGroup: nil).map(\.id) == [home, work, launch])
        let spot = await ui.drag(.lists([work]), onto: "group-empty-Projects")
        check("a list dropped on an empty group's spot goes into it", spot && store.state.lists[work]?.groupID == projects)
        let row = await ui.drag(.lists([home]), onto: "group-Projects")
        check("a list dropped on a group's row goes in at its end", row && store.state.lists(inGroup: projects).map(\.id) == [work, home])

        store.setGroupExpanded(projects, false)
        await ui.pause(0.4)
        let sprung = await ui.drag(.lists([launch]), onto: "group-Projects", hover: 0.9)
        check("a folded group opens under a list that stays over it", store.state.groups[projects]?.isExpanded == true)
        check("and takes it", sprung && store.state.lists[launch]?.groupID == projects)

        let alone = await ui.drag(.lists([home]), onto: "new-list")
        let last = await ui.drag(.lists([work]), onto: "new-list")
        check("a list dropped on the next sticker leaves its group and goes last", alone && last && store.state.lists(inGroup: nil).map(\.id) == [home, work])
        let again = await ui.drag(.lists([home]), onto: "new-list")
        check("one outside any group goes to the foot too", again && store.state.sidebarItems == [.group(projects), .list(work), .list(home)])
        let sunk = await ui.drag(.groups([projects]), onto: "new-list")
        check("and so does a group", sunk && store.state.sidebarItems == [.list(work), .list(home), .group(projects)])
        let raised = await ui.drag(.groups([projects]), onto: "sidebar-list-Home", offset: -8)
        check("a group dragged by its row goes where the line shows, among the lists",
              raised && store.state.sidebarItems == [.list(work), .group(projects), .list(home)])
        let ahead = await ui.drag(.lists([home]), onto: "group-Projects", offset: -10)
        check("a list dropped on a group row's top edge goes before the group",
              ahead && store.state.sidebarItems == [.list(work), .list(home), .group(projects)])
    }

    func stackGroup() async {
        guard let work = list(titled: "Work")?.id, let home = list(titled: "Home")?.id, let launch = list(titled: "Launch plan")?.id,
              let projects = store.state.groups.values.first(where: { $0.name == "Projects" })?.id
        else { return check("the seeded lists and group are there", false) }

        let stacked = await ui.drag(.lists([home]), onto: "sidebar-list-Work")
        await ui.pause(0.5)
        let group = store.state.lists[work]?.groupID
        check("a list dropped on the middle of another makes a group of the two",
              stacked && group != nil && group != projects && store.state.lists[home]?.groupID == group)
        check("the new group takes the place of the list dropped on, which comes first in it",
              group.map { store.state.sidebarItems.first == .group($0) && store.state.lists(inGroup: $0).map(\.id) == [work, home] } ?? false)
        if let card = ui.popover {
            await ui.snapshot("06g-stacked-group", of: card)
            ui.selectAll(in: card)
            await ui.type("Life", in: card)
            await ui.click("look-done", in: card)
            await ui.pause(0.4)
            check("its card opens to name it", group.flatMap { store.state.groups[$0]?.name } == "Life")
        } else {
            check("its card opens to name it", false)
        }

        let joined = await ui.drag(.lists([home]), onto: "sidebar-list-Launch plan")
        check("onto a list in a group it joins that group, after it", joined && store.state.lists(inGroup: projects).map(\.id) == [launch, home])
        let inbox = await ui.drag(.lists([work]), onto: "sidebar-list-Tasks")
        check("the inbox takes no list", !inbox && store.state.lists[work]?.groupID == group)
    }

    func pickingSeveral() async {
        guard let work = list(titled: "Work")?.id, let home = list(titled: "Home")?.id, let launch = list(titled: "Launch plan")?.id,
              let projects = store.state.groups.values.first(where: { $0.name == "Projects" })?.id
        else { return check("the seeded lists and group are there", false) }
        await ui.click("sidebar-list-Work")
        await ui.click("sidebar-list-Home", with: .command)
        check("⌘-click picks a list along with the open one", ui.text("sidebar-list-Work") == "picked" && ui.text("sidebar-list-Home") == "picked")
        await ui.snapshot("19-picked-lists")
        await ui.click("sidebar-list-Work")
        check("a plain click opens a list and lets the others go", model.picked.isEmpty && model.selection == .list(work))
        await ui.click("sidebar-list-Launch plan", with: .shift)
        check("⇧-click picks every list from the one clicked last", model.picked == [.list(work), .list(home), .list(launch)])
        await ui.click("group-Projects", with: .command)
        check("lists and groups are not picked together", model.picked == [.group(projects)])
        await ui.pressEscape()
        check("Escape lets them go", model.picked.isEmpty)

        guard let workRow = ui.frame(of: "sidebar-list-Work"), let homeRow = ui.frame(of: "sidebar-list-Home"),
              let header = ui.frame(of: "group-Projects"), let launchRow = ui.frame(of: "sidebar-list-Launch plan"),
              let bar = ui.frame(of: "new-list")
        else { return check("the rows are on screen", false) }
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: ui.window.frame.height - y) }
        let margin = workRow.minX - 6
        let order = store.state.sidebarItems
        await ui.marquee(from: at(margin, workRow.minY + 4), to: at(workRow.minX + 40, homeRow.maxY - 4))
        check("a frame dragged from the blank margin picks the lists it touches, no key held", model.picked == [.list(work), .list(home)])
        check("and moves nothing", store.state.sidebarItems == order)
        await ui.snapshot("19c-marquee")
        await ui.click(at: at(bar.midX, bar.minY - 20))
        check("a click on blank space lets them go", model.picked.isEmpty)
        await ui.marquee(from: at(margin, homeRow.midY), to: at(homeRow.minX + 40, launchRow.midY))
        check("a frame over lists and a group picks only the lists", model.picked == [.list(home), .list(launch)])
        await ui.marquee(from: at(margin, header.minY + 6), to: at(header.minX + 40, header.maxY - 6))
        check("a frame over a group alone picks the group", model.picked == [.group(projects)])
        await ui.marquee(from: at(margin, workRow.midY), to: at(workRow.minX + 40, workRow.midY + 2))
        await ui.marquee(from: at(margin, launchRow.midY), to: at(launchRow.minX + 40, launchRow.midY + 2), with: .command)
        check("⌘ adds what a frame touches to what is picked", model.picked == [.list(work), .list(launch)])
        await ui.pressEscape()

        await ui.click("sidebar-list-Work")
        await ui.click("sidebar-list-Home", with: .command)
        let menu = ui.contextMenu("sidebar-list-Home")
        check("a picked list's right click acts on all that are picked", menu.contains(L("Delete %d lists", 2)) && menu.contains(L("Edit look…")))
        check("another list's right click acts on it alone", ui.contextMenu("sidebar-list-Launch plan").contains(L("Delete list")))

        let looks = [work, home].map { store.state.lists[$0]?.sticker }
        await ui.choose(L("Edit look…"), inMenuOf: "sidebar-list-Home")
        await ui.pause(0.4)
        if let card = ui.popover {
            check("the card for several has no name to type", !ui.exists("look-name"))
            await ui.click("look-colour-coral", in: card)
            await ui.click("look-shape-cloud", in: card)
            check("a pick on it changes every one", [work, home].allSatisfy { store.state.lists[$0]?.sticker == Sticker(.cloud, .coral) })
            await ui.snapshot("19b-look-of-several", of: card)
            await ui.click("look-revert", in: card)
            await ui.pause(0.4)
        } else {
            check("Edit look… opens one card for them", false)
        }
        check("Revert puts each back as it was", [work, home].map { store.state.lists[$0]?.sticker } == looks && ui.popover == nil)

        let stacked = await ui.drag(.lists(model.lists(for: home)), onto: "sidebar-list-Launch plan")
        await ui.pause(0.5)
        check("dragging a picked list takes the others along, in their order",
              stacked && store.state.lists(inGroup: projects).map(\.id) == [launch, work, home])

        await ui.choose(L("Put away in Memories"), inMenuOf: "sidebar-list-Home")
        await ui.pause(0.4)
        check("they are put away together", [work, home].allSatisfy { store.state.lists[$0]?.isArchived == true } && model.picked.isEmpty)
        await ui.menuKey("z")
        await ui.pause(0.4)
        check("and come back with one undo", [work, home].allSatisfy { store.state.lists[$0]?.isArchived == false })

        await ui.click("sidebar-list-Work")
        await ui.click("sidebar-list-Home", with: .command)
        await ui.choose(L("Delete %d lists", 2), inMenuOf: "sidebar-list-Work")
        await ui.pause(0.4)
        check("they are deleted together", store.state.lists[work] == nil && store.state.lists[home] == nil)
        await ui.menuKey("z")
        await ui.pause(0.4)
        check("and come back with one undo", store.state.lists[work] != nil && store.state.lists[home] != nil)

        let later = store.createGroup(name: "Later")
        store.moveLists([home], toGroup: later)
        await ui.pause(0.4)
        await ui.click("group-Projects", with: .command)
        await ui.click("group-Later", with: .command)
        check("⌘-click picks groups too, and a click on one does not fold it",
              ui.text("group-Projects") == "picked" && ui.text("group-Later") == "picked" && store.state.groups[projects]?.isExpanded == true)
        await ui.choose(L("Ungroup %d groups", 2), inMenuOf: "group-Later")
        await ui.pause(0.4)
        check("ungrouping several leaves each one's lists where it was",
              store.state.groups.isEmpty && Array(store.state.sidebarItems.suffix(3)) == [.list(launch), .list(work), .list(home)])
    }

    func pickingTasks() async {
        guard let work = list(titled: "Work")?.id else { return check("the seeded Work list is there", false) }
        model.open(.list(work))
        await ui.pause(0.5)
        let ids = ["Finish the quarterly report", "Team standup", "Review the design doc", "Send the invoice"].compactMap { task(titled: $0)?.id }
        guard ids.count == 4, let second = ui.frame(of: "task-title-Team standup"), let last = ui.frame(of: "task-title-Send the invoice") else {
            return check("Work's tasks are on screen", false)
        }
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: ui.window.frame.height - y) }
        let blank = at(last.midX, last.maxY + 60)
        let order = store.state.tasks(inList: work).map(\.id)
        await ui.marquee(from: blank, to: at(last.midX + 40, second.midY))
        check("a frame dragged from the blank space under the tasks picks the tasks it touches", model.selectedTasks == Set(ids[1...]))
        check("and moves none of them", store.state.tasks(inList: work).map(\.id) == order)
        await ui.click(at: blank)
        check("a click on blank space lets them go", model.selectedTasks.isEmpty)
        await ui.click("task-title-Finish the quarterly report")
        await ui.marquee(from: blank, to: at(last.midX + 40, last.midY), with: .command)
        check("⌘ adds what a frame touches", model.selectedTasks == [ids[0], ids[3]])
    }

    func taskDrop() async {
        store.addTask(title: "Read a novel", to: .myDay)
        await ui.pause(0.6)
        let novel = task(titled: "Read a novel")?.id
        let starred = await ui.drag("task-title-Read a novel", onto: "sidebar-important")
        check("a task dropped on Important is starred", starred && novel.flatMap { store.state.tasks[$0]?.isImportant } == true)
        let work = list(titled: "Work")?.id
        let moved = await ui.drag("task-title-Read a novel", onto: "sidebar-list-Work")
        check("a task dropped on a list moves there", moved && novel.flatMap { store.state.tasks[$0]?.listID } == work)
        let filed = await ui.drag("task-title-Read a novel", onto: "sidebar-list-Tasks")
        check("and on the inbox, back there", filed && novel.flatMap { store.state.tasks[$0]?.listID } == store.state.inbox?.id)
    }

    func rightClickMenus() async {
        check("a list's right click offers moving it", ui.contextMenu("sidebar-list-Work").contains(L("Move list to...")))
        check("a group's right click offers editing it", ui.contextMenu("group-Projects").contains(L("Edit…")))
        check("a smart list's right click can hide it", ui.contextMenu("sidebar-important").contains(L("Hide from sidebar")))
        check("Tasks' can only hide it, as it is built in too", ui.contextMenu("sidebar-list-Tasks") == [L("Hide from sidebar")])
        store.settings.hiddenSmartLists.insert(Queries.inboxKey)
        await ui.pause(0.3)
        check("and hidden, Tasks leaves the sidebar", !ui.exists("sidebar-list-Tasks"))
        if let bar = ui.frame(of: "new-list") {
            let blank = NSPoint(x: bar.midX, y: ui.window.frame.height - (bar.minY - 20))
            check("the sidebar's blank space offers a new list and group", ui.contextMenu(at: blank).contains(L("New group")))
        }
        if let pane = ui.frame(of: "task-list") {
            let below = NSPoint(x: pane.midX, y: ui.window.frame.height - (pane.maxY - 30))
            check("the task list's blank space offers a new task", ui.contextMenu(at: below).contains(L("New task")))
        }
    }

    func search() async {
        store.addTask(title: "Read a novel", to: .all)
        await ui.menuKey("f")
        await ui.type("novel")
        check("search finds across lists", ui.exists("task-title-Read a novel"))
        await ui.snapshot("07-search")
        model.search = ""
        await ui.pause()
        check("clearing search restores the list", ui.exists("pane-title"))
    }

    func suggestions() async {
        await ui.click("sidebar-myDay")
        check("no row selected on My Day", model.selectedTasks.isEmpty)
        await ui.click("toggle-suggestions")
        check("suggestions pane opens", ui.exists("suggestions-pane"))
        await ui.snapshot("08-suggestions")
        guard let suggestion = model.queries.suggestions().first?.tasks.first else {
            check("demo data offers a suggestion", false)
            return
        }
        await ui.click("suggest-add-\(suggestion.title)")
        check("+ moves the suggestion into My Day", store.state.tasks[suggestion.id]?.committedDay == store.today)
        await ui.click("toggle-suggestions")
        await ui.pause(0.3)
        check("suggestions pane closes", !ui.exists("suggestions-pane"))
    }

    func keyboard() async {
        if let milk = store.addTask(title: "Buy oat milk", to: .myDay) {
            store.setDueDay(store.today, tasks: [milk])
            store.setRecurrence(.weekly, task: milk)
        }
        await ui.pause(0.6)
        await ui.click("task-title-Buy oat milk")
        guard let id = task(titled: "Buy oat milk")?.id else {
            check("task to drive by keyboard exists", false)
            return
        }
        let wasImportant = store.state.tasks[id]?.isImportant ?? false
        await ui.menuKey("i", [.command, .shift])
        check("⌘⇧I toggles importance", store.state.tasks[id]?.isImportant == !wasImportant)
        await ui.menuKey("d")
        check("⌘D toggles completion", store.state.tasks[id]?.isCompleted == true)
        check("completing a repeating task spawns the next", store.state.tasks.values.contains {
            $0.title == "Buy oat milk" && !$0.isCompleted && $0.id != id
        })
        await ui.menuKey("n")
        await ui.type("From menu")
        await ui.pressReturn()
        check("⌘N focuses the add field", task(titled: "From menu") != nil)
    }

    func quickAddPanel() async {
        quickAdd.show()
        await ui.pause(0.5)
        guard let panel = ui.quickAddPanel else { return check("quick add panel opens", false) }
        await ui.type("Quick thought", in: panel)
        await ui.pressReturn(in: panel)
        check("Return files the task in the inbox", task(titled: "Quick thought")?.listID == store.state.inbox?.id)
        check("and closes the panel", ui.quickAddPanel == nil)
    }

    func sidebarClearsSearch() async {
        await ui.pause()
        model.search = "milk"
        await ui.pause()
        await ui.click("sidebar-\(model.selection.smartKey ?? "myDay")")
        check("clicking the current list ends a search", !model.isSearching)
    }

    func persistence() async {
        let path = model.dataDirectory.appendingPathComponent("todo.sqlite").path
        let onDisk = try? Database(path: path).load().state
        check("database on disk matches memory", onDisk == store.state)
    }

    func appearance() async {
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
        await ui.pause(1.8)
        check("saving the config switches to a dark theme file", NSApp.appearance?.name == .darkAqua)
        await ui.snapshot("09-theme-night")
        try? "theme = Journal\n".write(to: config, atomically: true, encoding: .utf8)
        await ui.pause(1.8)
        check("and back to Journal", NSApp.appearance?.name == .aqua)
        await ui.click("sidebar-all")
        model.setMinified(true)
        await ui.pause(0.8)
        check("minified view hides the sidebar", !ui.exists("new-list"))
        await ui.snapshot("10-minified")
    }

    func narrowWindow() async {
        func resize(_ width: CGFloat) async {
            ui.window.setContentSize(NSSize(width: width, height: 760))
            await ui.pause(0.6)
        }
        var sidebarDocked: Bool { ui.exists("sidebar-myDay") && !ui.exists("sidebar-drawer") }
        let title = "Water the plants"
        store.addTask(title: title, to: .myDay)
        store.addTask(title: "Call the bank", to: .myDay)
        await ui.pause(0.6)
        guard let id = task(titled: title)?.id else { return check("the task was added", false) }

        check("the window narrows to one task list: \(ui.window.contentMinSize.width)", ui.window.contentMinSize.width == 360)
        let line = NSPoint(x: model.panes.sidebarWidth + 0.75, y: 380)
        await ui.marquee(from: line, to: NSPoint(x: line.x + 13.4, y: line.y))
        check("dragging the margin line leaves the sidebar on a whole point: \(model.panes.sidebarWidth)", model.panes.sidebarWidth == 283)
        model.panes.sidebarWidth = 270
        await resize(1100)
        await ui.click("task-title-\(title)")
        check("three panes side by side at 1100", sidebarDocked && ui.exists("detail-pane") && !ui.exists("sidebar-fold"))
        await ui.snapshot("narrow-1-three-panes")

        await resize(740)
        check("narrowing folds the sidebar first and keeps the detail", !sidebarDocked && ui.exists("detail-pane") && ui.exists("sidebar-fold"))
        await ui.snapshot("narrow-2-list-and-detail")

        await resize(680)
        check("below list plus detail the detail closes", !ui.exists("detail-pane") && model.selectedTasks.isEmpty)
        check("and the sidebar stays folded while narrowing", !sidebarDocked)

        await resize(740)
        check("widening brings the sidebar back", sidebarDocked && !ui.exists("sidebar-fold"))
        await ui.snapshot("narrow-3-sidebar-and-list")

        await ui.click("task-title-\(title)")
        await ui.pause(0.3)
        check("a task opened where three panes do not fit folds the sidebar", !sidebarDocked && ui.exists("detail-pane") && ui.window.frame.width == 740)
        await ui.click("detail-hide")
        await ui.pause(0.3)
        check("closing it brings the sidebar back", sidebarDocked)

        await resize(560)
        check("at 560 only the task list is left", !sidebarDocked && ui.exists("task-list"))
        await ui.snapshot("narrow-4-one-list")
        await resize(360)
        let done = ui.frame(of: "progress-done")?.height ?? 0
        check("at the narrowest the progress stays on one line: \(done)", done > 0 && done < 20)
        await ui.snapshot("narrow-8-narrowest")
        await resize(560)

        await ui.click("task-title-\(title)")
        await ui.pause(0.4)
        check("a detail that does not fit widens the window to list plus detail: \(ui.window.frame.width)", abs(ui.window.frame.width - 691) < 1)
        if let list = ui.frame(of: "task-list"), let detail = ui.frame(of: "detail-pane") {
            check("the detail sits beside the list, never over it", list.maxX <= detail.minX + 1)
        } else {
            check("the list and the detail both show", false)
        }
        await ui.snapshot("narrow-5-widened-for-detail")
        await ui.click("detail-hide")
        await ui.pause(0.4)
        check("closing the detail gives the width back: \(ui.window.frame.width)", abs(ui.window.frame.width - 560) < 1)
        await ui.click("toggle-suggestions")
        await ui.pause(0.4)
        check("suggestions widen it the same way: \(ui.window.frame.width)", abs(ui.window.frame.width - 661) < 1 && ui.exists("suggestions-pane"))
        await ui.snapshot("narrow-7-suggestions")
        await ui.click("toggle-suggestions")
        await ui.pause(0.4)
        check("and give it back: \(ui.window.frame.width)", abs(ui.window.frame.width - 560) < 1)

        await resize(500)
        await ui.click("sidebar-fold")
        check("the button beside the traffic lights opens the sidebar as a drawer", ui.exists("sidebar-drawer"))
        await ui.snapshot("narrow-6-drawer")
        await ui.click("sidebar-important")
        await ui.pause(0.3)
        check("picking a list closes the drawer", model.selection == .important && !ui.exists("sidebar-drawer"))

        model.open(.myDay)
        await ui.pause()
        _ = await ui.drag(.tasks([id]), onto: "sidebar-fold", hover: 0.9)
        check("holding a dragged task on the button opens the drawer", ui.exists("sidebar-drawer"))
        let moved = await ui.drag(.tasks([id]), onto: "sidebar-list-Work")
        check("the task drops into a list there", moved && store.state.tasks[id]?.listID == list(titled: "Work")?.id)
        await ui.pause(0.6)
        check("and the drawer closes", !ui.exists("sidebar-drawer"))

        await ui.menuKey("f")
        await ui.type("plants")
        check("⌘F opens the drawer with the cursor in search", ui.exists("sidebar-drawer") && model.search == "plants")
        await ui.click(at: NSPoint(x: 420, y: 380))
        await ui.pause(0.3)
        check("a click beside the drawer closes it", !ui.exists("sidebar-drawer"))
        model.search = ""

        await ui.menuCommand(L("Toggle Sidebar"))
        check("Toggle Sidebar opens the drawer while the sidebar is folded", ui.exists("sidebar-drawer"))
        await ui.menuCommand(L("Toggle Sidebar"))
        await ui.pause(0.3)
        check("and closes it", !ui.exists("sidebar-drawer"))

        await resize(1100)
        await ui.menuCommand(L("Toggle Sidebar"))
        await ui.pause(0.3)
        check("a sidebar hidden by hand leaves the button beside the traffic lights", !sidebarDocked && ui.exists("sidebar-fold"))
        await resize(700)
        await ui.click("task-title-\(title)")
        await ui.pause(0.3)
        check("with it hidden, list and detail sit side by side from 690", ui.exists("detail-pane") && ui.window.frame.width == 700)
        await ui.click("sidebar-fold")
        await ui.pause(0.3)
        check("the button shows it again, as a drawer where it does not fit", ui.exists("sidebar-drawer"))
        await ui.pause(0.4)
    }

    func stickerGrid() async {
        let config = model.dataDirectory.appendingPathComponent("config")
        try? "theme = Sticker Grid\n".write(to: config, atomically: true, encoding: .utf8)
        defer { try? "theme = Journal\n".write(to: config, atomically: true, encoding: .utf8) }
        await ui.pause(1.8)
        let tile = ui.frame(of: "sidebar-list-Work")
        check("lists are stickers in slots, smart lists stamps", (tile?.height ?? 0) > 60 && ui.exists("sidebar-myDay") && ui.exists("new-list"))
        let stamp = ui.frame(of: "sidebar-myDay"), inbox = ui.frame(of: "sidebar-list-Tasks")
        check("the inbox is a stamp beside the smart lists, above the lists made",
              abs((stamp?.midY ?? 0) - (inbox?.midY ?? -9)) < 1 && (inbox?.maxY ?? 0) < (tile?.minY ?? 0))
        let stamps = (SmartList.all.map { "sidebar-\($0.container.smartKey ?? "")" } + ["sidebar-list-Tasks"])
            .compactMap { ui.frame(of: $0)?.midX }.sorted()
        let steps = zip(stamps, stamps.dropFirst()).map { $1 - $0 }
        check("the stamps stand evenly apart, whatever their names", stamps.count > 2 && (steps.max() ?? 0) - (steps.min() ?? 9) < 1)
        await ui.snapshot("15-sticker-grid")
        await ui.click("sidebar-list-Work")
        await ui.click("sidebar-list-Home", with: .command)
        check("⌘-click picks tiles as it picks rows", ui.text("sidebar-list-Work") == "picked" && ui.text("sidebar-list-Home") == "picked")
        await ui.pressEscape()
        if let work = ui.frame(of: "sidebar-list-Work"), let home = ui.frame(of: "sidebar-list-Home") {
            let height = ui.window.frame.height
            await ui.marquee(from: NSPoint(x: work.minX - 6, y: height - (work.minY + 6)), to: NSPoint(x: home.midX, y: height - (home.minY + 20)))
            check("a frame dragged from beside the tiles picks the tiles it touches",
                  ui.text("sidebar-list-Work") == "picked" && ui.text("sidebar-list-Home") == "picked")
            await ui.pressEscape()
        }

        await ui.click("new-list")
        await ui.pause(0.4)
        check("the next sticker at the foot makes a list and opens its card", ui.popover != nil)
        if let card = ui.popover {
            await ui.type("Garden", in: card)
            await ui.pressReturn(in: card)
        }
        await ui.pause(0.4)
        let garden = list(titled: "Garden")?.id
        check("named on the card, and open", garden.map { model.selection == .list($0) } ?? false)

        let stacked = await ui.drag(.lists([list(titled: "Home")?.id ?? ""]), onto: "sidebar-list-Work")
        await ui.pause(0.5)
        let group = list(titled: "Work")?.groupID
        check("a sticker dropped on another makes a group of the two", stacked && group != nil && list(titled: "Home")?.groupID == group)
        if let card = ui.popover { await ui.click("look-done", in: card) }
        await ui.pause(0.4)
        await ui.snapshot("15b-sticker-grid-group")
    }

    func updateCheck() async {
        guard let updater = model.updater else { return check("a self-test build has an updater", false) }
        let github = FakeGitHub.shared
        await ui.menuCommand(L("Check for Updates…"))
        await ui.pause(0.4)
        check("with no release yet, a check says so", ui.text("update-failure") == L("GitHub has no release of Quipu yet."))
        let asked = github.asked.last
        check("the check asks GitHub for the latest release and sends nothing else",
              asked?.url?.absoluteString == "https://api.github.com/repos/quipu/self-test/releases/latest" && asked?.httpMethod == "GET"
                  && asked?.httpBody == nil && asked?.allHTTPHeaderFields == ["User-Agent": "Quipu", "Accept": "application/vnd.github+json"])
        github.publish("1.0.0", digest: nil)
        updater.checkNow()
        await ui.pause(0.4)
        check("a check says when this is the latest version", ui.exists("update-latest"))
        updater.dismiss()

        github.publish("1.1.0", notes: "Faster sync.\n**Steps** keep their order.", digest: "sha256:0")
        store.settings.lastUpdateCheck = nil
        store.settings.checkForUpdates = false
        let before = github.asked.count
        updater.checkIfDue()
        await ui.pause(0.4)
        check("with automatic checks off, nothing is asked", github.asked.count == before && updater.notice == nil)
        store.settings.checkForUpdates = true
        updater.checkIfDue()
        await ui.pause(0.5)
        let versions = ui.text("update-versions") ?? ""
        check("the automatic check shows the new version, the running one and the notes",
              versions.contains("1.1.0") && versions.contains("1.0.0") && ui.exists("update-notes") && ui.exists("update-install"))
        guard let notice = ui.window.attachedSheet else { return check("a newer version shows as a sheet", false) }
        await ui.snapshot("16-update", of: notice)
        await ui.click("update-later", in: notice)
        await ui.pause(0.4)
        updater.checkIfDue()
        await ui.pause(0.4)
        check("Not Now puts it away, and the automatic check waits for another day",
              ui.window.attachedSheet == nil && github.asked.count == before + 1 && store.settings.lastUpdateCheck == store.today)
        github.latest = nil

        await ui.menuKey(",")
        await ui.pause(0.8)
        check("Settings can turn the automatic check off", ui.exists("settings-update-check"))
        if let settings = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.contains("Settings") == true }) {
            ui.scroll(settings, toEnd: true)
            await ui.snapshot("16c-update-settings", of: settings)
            settings.close()
        }
    }

    func updateInstall() async {
        guard let updater = model.updater else { return check("a self-test build has an updater", false) }
        let github = FakeGitHub.shared
        let installed = FakeGitHub.installedApp(in: model.dataDirectory)
        let installedVersion = {
            NSDictionary(contentsOf: installed.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        }
        let built = installed.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Release/Quipu.app")
        let zip = built.deletingLastPathComponent().appendingPathComponent("Quipu-1.1.0.zip")
        FakeGitHub.makeBundle(version: "1.1.0", at: built)
        try? FileManager.default.removeItem(at: zip)
        FakeGitHub.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", built.path, zip.path])
        let digest = (try? Data(contentsOf: zip)).map { "sha256:" + SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        github.zip = zip
        func offer(_ version: String, digest: String?) async -> NSWindow? {
            github.publish(version, digest: digest)
            updater.checkNow()
            await ui.pause(0.4)
            return ui.window.attachedSheet
        }

        if let sheet = await offer("1.1.0", digest: "sha256:" + String(repeating: "0", count: 64)) {
            await ui.click("update-install", in: sheet)
            await ui.pause(1.6)
        }
        check("a damaged download is refused, the app left as it was and the release page offered",
              ui.text("update-failure") == L("The download was damaged. Nothing was changed.") && installedVersion() == "1.0.0"
                  && github.relaunched == nil && ui.exists("update-page"))
        if let sheet = await offer("1.2.0", digest: digest) {
            await ui.click("update-install", in: sheet)
            await ui.pause(1.6)
        }
        check("a download that is not the version the release names is refused",
              ui.text("update-failure") == L("The download is not a newer Quipu. Nothing was changed.") && installedVersion() == "1.0.0")
        if let sheet = await offer("1.1.0", digest: digest) {
            await ui.click("update-install", in: sheet)
            updater.dismiss()
            await ui.pause(1.6)
        }
        check("cancelling the download leaves the app as it was", installedVersion() == "1.0.0" && github.relaunched == nil && updater.notice == nil)

        if let sheet = await offer("1.1.0", digest: digest) {
            await ui.click("update-install", in: sheet)
            await ui.pause(0.2)
            check("progress shows while it downloads", ui.exists("update-progress"))
            await ui.snapshot("16b-update-progress", of: sheet)
            await ui.pause(1.6)
        }
        check("the checked download takes the app's place and the app relaunches",
              installedVersion() == "1.1.0" && github.relaunched?.path == installed.path && updater.notice == nil && ui.window.attachedSheet == nil)
        check("what is in its place keeps a valid signature", FakeGitHub.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", installed.path]) == 0)
        check("the sheet is let go before quitting, as SwiftUI would put it back and AppKit then refuse to quit",
              !github.sheetWantedAtRelaunch)

        let folder = installed.deletingLastPathComponent().path
        try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        _ = await offer("1.1.0", digest: digest)
        check("where the app cannot be replaced, the release page is offered instead", ui.exists("update-page") && !ui.exists("update-install"))
        updater.dismiss()
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        github.latest = nil
        github.relaunched = nil
        FakeGitHub.makeBundle(version: "1.0.0", at: installed)
    }

    func commandLine() async {
        let path = model.dataDirectory.appendingPathComponent("todo.sqlite").path
        guard let other = try? TodoStore(database: Database(path: path)),
              let id = other.addTask(title: "Added from the command line", to: .myDay)
        else { return check("another program opens the same data and adds a task", false) }
        await ui.pause(1.6)
        check("a task another program adds shows in the window without a restart", ui.exists("task-title-Added from the command line"))

        store.toggleImportant([id])
        other.setTitle("Renamed from the command line", task: id)
        await ui.pause(1.6)
        let both = store.state.tasks[id]
        check("a change made on data that changed meanwhile keeps the other change too",
              both?.title == "Renamed from the command line" && both?.isImportant == true && other.state.tasks[id] == both)
        check("and the window shows it", ui.exists("task-title-Renamed from the command line"))
        await ui.snapshot("18-command-line")
    }

    func account() async {
        guard let cloud = model.cloud else { return check("a self-test build has an account to sign in to", false) }
        let fake = FakeCloud.shared
        let session = Account.file(in: model.dataDirectory)
        await ui.menuKey(",")
        await ui.pause(0.8)
        guard let settings = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.contains("Settings") == true }) else {
            return check("Settings opens", false)
        }
        ui.scroll(settings, toEnd: false)
        await ui.pause(0.3)

        fake.invited = false
        await ui.click("account-sign-in", in: settings)
        await ui.pause(1.2)
        check("a GitHub account that was not invited is told so and stays signed out",
              ui.text("account-failure") == L("This GitHub account has not been invited.") && cloud.account == nil && store.ledger == nil)
        let page = fake.browsed.last.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        let asked = Dictionary((page?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
        check("the browser goes to the server with an address on this Mac, a state and a challenge, and nothing else",
              page?.host == "sync.self-test" && page?.path == "/auth/github" && Set(asked.keys) == ["redirect_uri", "state", "code_challenge"]
                  && asked["redirect_uri"]?.hasPrefix("http://127.0.0.1:") == true)

        fake.invited = true
        await ui.click("account-sign-in", in: settings)
        await ui.pause(1.2)
        check("signing in shows whose account it is", ui.text("account-login") == "ada")
        let mode = (try? FileManager.default.attributesOfItem(atPath: session.path))?[.posixPermissions] as? Int
        check("the session is kept in the data folder, for this user's eyes only", mode == 0o600)
        check("the inbox becomes the account's and keeps its tasks",
              store.state.inbox?.id == FakeCloud.space && store.state.tasks.values.contains { $0.listID == FakeCloud.space })
        await ui.pause(4)
        let kept = store.state.groups.count + store.state.lists.count + store.state.tasks.count + store.state.steps.count
            + store.state.keptRecaps.count
        check("what was on this Mac is on the server and nothing is owed", fake.rows.count == kept && store.ledger?.marks.isEmpty == true)
        await ui.snapshot("17-account", of: settings)

        let mine = store.addTask(title: "From this Mac", to: .myDay)
        await ui.pause(3)
        check("a task added here reaches the server", mine.map { fake.rows[$0] != nil } ?? false)

        var theirs = TodoTask(listID: FakeCloud.space, title: "From another Mac")
        theirs.committedDay = store.today
        fake.put(theirs)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        await ui.pause(3)
        check("a task added on another Mac shows here", ui.exists("task-title-From another Mac"))

        await ui.click("account-sign-out", in: settings)
        await ui.pause(0.5)
        check("signing out keeps the tasks on this Mac, forgets the session and stops recording changes",
              cloud.account == nil && !FileManager.default.fileExists(atPath: session.path) && store.ledger == nil
                  && task(titled: "From another Mac") != nil)
        settings.close()
    }

    func aiOnAPlan() async {
        guard let cloud = model.cloud else { return check("a self-test build has an account to sign in to", false) }
        let fake = FakeCloud.shared
        let drafts: [String: Any] = ["summary": "", "tasks": ["订机票", "订酒店"].map { title in
            ["title": title, "due": NSNull(), "remind": NSNull(), "repeat": NSNull(), "list": NSNull(),
             "steps": [], "important": false, "tags": [], "note": ""] as [String: Any]
        }]
        fake.aiAnswer = String(data: try! JSONSerialization.data(withJSONObject: drafts), encoding: .utf8)!
        fake.usage = (requests: 12, inputTokens: 30000, outputTokens: 1800)
        var toOpenAI: [URLRequest] = []
        model.drafter.openAI.transport = { request in
            if request.url?.lastPathComponent == "responses" { toOpenAI.append(request) }
            return (reply(drafts), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        func questions() -> [URLRequest] { fake.asked.filter { $0.httpMethod == "POST" && $0.url?.path == "/ai" } }
        func asked(_ method: String) -> [String] {
            fake.asked.filter { $0.httpMethod == method && $0.url?.path.hasPrefix("/ai/") == true }.compactMap(\.url?.path)
        }
        func openSettings() async -> NSWindow? {
            await ui.menuKey(",")
            await ui.pause(0.8)
            let settings = NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.contains("Settings") == true }
            if let settings { ui.scroll(settings, toEnd: false) }
            await ui.pause(0.3)
            return settings
        }

        guard let settings = await openSettings() else { return check("Settings opens", false) }
        await ui.click("account-sign-in", in: settings)
        await ui.pause(3)
        check("signed in without a plan, Settings shows no plan, no usage and no one to answer",
              cloud.account != nil && !ui.exists("account-plan") && !ui.exists("account-usage") && ui.text("ai-answerer") == L("No one"))
        settings.close()
        await ui.click("add-task-field")
        await ui.type("下周去上海出差，订机票和酒店")
        check("signed in without a plan or a key, there is no AI button", !ui.exists("add-task-ai"))

        fake.plan = "pro"
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        await ui.pause(2.5)
        check("once the server says the account has a plan, the AI button shows", cloud.plan == "pro" && ui.exists("add-task-ai"))
        guard let planned = await openSettings() else { return check("Settings opens again", false) }
        let used = L("%d requests, %@ tokens", 12, 31800.formatted(.number.notation(.compactName)))
        check("Settings shows the plan, this month's usage and who answers",
              ui.text("account-plan") == "pro" && ui.text("account-usage") == used && ui.text("ai-answerer") == L("Quipu’s AI, on your plan"))
        await ui.snapshot("19-ai-plan", of: planned)
        planned.close()

        await ui.click("add-task-field")
        await ui.pressReturn([.command])
        await ui.pause(1)
        let question = questions().last
        let body = question?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let schema = body?["schema"] as? [String: Any]
        check("⌘↩ sends the question to the server with the session: instructions, the text and the schema, no model",
              questions().count == 1 && question?.value(forHTTPHeaderField: "Authorization") == "Bearer self-test"
                  && (body?["instructions"] as? String)?.isEmpty == false && schema?["name"] as? String == "tasks" && schema?["schema"] != nil
                  && (body?["input"] as? [[String: String]]) == [["role": "user", "content": "下周去上海出差，订机票和酒店"]]
                  && body?["model"] == nil)
        check("it asks for the answer until it is there, and nothing goes to OpenAI", asked("GET").count == 2 && toOpenAI.isEmpty)
        check("the server's drafts show", ui.text("draft-title-0") == "订机票" && ui.text("draft-title-1") == "订酒店")
        await ui.pause(2.5)
        check("the account syncs soon after an answer, so the usage shown is fresh", cloud.usage?.requests == 13)

        await ui.click("draft-suggestion-0")
        await ui.pressEscape()
        await ui.pause(0.6)
        check("Escape during a question tells the server to stop it",
              questions().count == 2 && asked("DELETE").count == 1 && asked("DELETE").first == asked("GET").last)
        check("and keeps the drafts", ui.exists("draft-title-1"))

        store.settings.openAIKey = "test-key"
        await ui.pause()
        await ui.click("add-task-field")
        await ui.pressReturn([.command])
        await ui.pause(0.6)
        check("with a key the question goes to OpenAI and not to the server",
              toOpenAI.count == 1 && toOpenAI.first?.value(forHTTPHeaderField: "Authorization") == "Bearer test-key" && questions().count == 2)

        await ui.click("add-task-field")
        await ui.pressEscape()
        ui.selectAll()
        (ui.window.firstResponder as? NSTextView)?.deleteBackward(nil)
        fake.plan = nil
        fake.usage = (requests: 0, inputTokens: 0, outputTokens: 0)
        await ui.pause()
    }

    func reopenFromTheDock() async {
        ui.window.performClose(nil)
        await ui.pause(0.6)
        check("the close button closes the window", !ui.window.isVisible)
        await ui.clickDockIcon()
        check("a click on the Dock icon brings it back as it was", ui.window.isVisible && ui.exists("sidebar-list-Work"))

        await ui.menuKey(",")
        await ui.pause(0.8)
        let settings = NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.contains("Settings") == true }
        ui.window.performClose(nil)
        await ui.pause(0.6)
        await ui.clickDockIcon()
        check("even while Settings is still open", settings != nil && ui.window.isVisible)
        settings?.close()

        ui.window.performClose(nil)
        await ui.pause(0.6)
        model.bringToFront()
        await ui.pause(0.6)
        check("and so does Open Quipu in the menu bar", ui.window.isVisible)
    }
}
#endif
