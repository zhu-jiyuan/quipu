import Foundation
import SQLite3
import Testing
@testable import TodoCore

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2  // Monday
    return calendar
}()

/// Monday 2026-11-02, 10:00 UTC.
private let monday = utc.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 10))!
private let today = Day(year: 2026, month: 11, day: 2)

private func makeStore(_ database: Database? = nil, settings: AppSettings = AppSettings()) throws -> TodoStore {
    try TodoStore(database: database, settings: settings, now: { monday }, calendar: utc)
}

private func parse(_ text: String) -> TaskDraft {
    DateParser(now: monday, calendar: utc).parse(text)
}

@Suite struct DateParserTests {
    @Test func englishWeekdayAndTime() {
        let r = parse("Submit report by Friday 3pm")
        #expect(r.title == "Submit report")
        #expect(r.dueDay == Day(year: 2026, month: 11, day: 6))
        #expect(r.reminderAt == Day(year: 2026, month: 11, day: 6).date(calendar: utc, hour: 15))
    }

    @Test func englishTrailingTimeAndCategory() {
        let r = parse("File expenses at 6pm tomorrow #work")
        #expect(r.title == "File expenses")
        #expect(r.dueDay == Day(year: 2026, month: 11, day: 3))
        #expect(r.reminderAt == Day(year: 2026, month: 11, day: 3).date(calendar: utc, hour: 18))
        #expect(r.categories == ["work"])
    }

    @Test func chineseDayAndPeriod() {
        let r = parse("周五下午3点半交报告")
        #expect(r.title == "交报告")
        #expect(r.dueDay == Day(year: 2026, month: 11, day: 6))
        #expect(r.reminderAt == Day(year: 2026, month: 11, day: 6).date(calendar: utc, hour: 15, minute: 30))
    }

    @Test func chineseRelativeDays() {
        #expect(parse("明天买菜").dueDay == Day(year: 2026, month: 11, day: 3))
        #expect(parse("明天买菜").title == "买菜")
        #expect(parse("后天开会").dueDay == Day(year: 2026, month: 11, day: 4))
        #expect(parse("大后天开会").dueDay == Day(year: 2026, month: 11, day: 5))
        #expect(parse("下周三开会").dueDay == Day(year: 2026, month: 11, day: 11))
        #expect(parse("今晚跑步").reminderAt == today.date(calendar: utc, hour: 20))
        #expect(parse("今晚跑步").title == "跑步")
    }

    @Test func chineseMonthDay() {
        #expect(parse("12月25日 买礼物").dueDay == Day(year: 2026, month: 12, day: 25))
        // Already passed this year, so it means next year.
        #expect(parse("1月3号 体检").dueDay == Day(year: 2027, month: 1, day: 3))
    }

    @Test func recurrence() {
        #expect(parse("Standup every weekday").recurrence == .weekdaysOnly)
        #expect(parse("Standup every weekday").dueDay == today)
        #expect(parse("每周五 写周报").recurrence == Recurrence(unit: .week, weekdays: [6]))
        #expect(parse("每天 吃药").recurrence == .daily)
        #expect(parse("Water plants every 3 days").recurrence == Recurrence(unit: .day, interval: 3))
    }

    @Test func leavesOrdinaryWordsAlone() {
        for text in ["Read today's paper", "Sat with John", "Buy 3 apples", "Marching band", "Call mon ami"] {
            let r = parse(text)
            #expect(r.title == text, "title changed for: \(text)")
            #expect(!r.hasDetails, "false positive for: \(text)")
        }
    }

    @Test func titleOfOnlyDateWordsStaysATitle() {
        let r = parse("tomorrow")
        #expect(r.title == "tomorrow")
        #expect(r.dueDay == nil)
    }

    @Test func timeAlreadyPassedMeansTomorrow() {
        #expect(parse("Call 9am").dueDay == Day(year: 2026, month: 11, day: 3))
        #expect(parse("Call 11am").dueDay == today)
    }

    @Test func impossibleDateIsNotADate() {
        let r = parse("Feb 30 party")
        #expect(r.dueDay == nil)
    }

    @Test func spansPointAtTheWordsThatWereRead() {
        let input = "Submit report by Friday 3pm #work"
        let r = parse(input)
        #expect(r.spans.map(\.text) == ["by Friday", "3pm", "#work"])
        #expect(r.spans.map(\.field) == [.day, .time, .category])
        #expect(r.spans.allSatisfy { (input as NSString).substring(with: $0.range) == $0.text })
        let chinese = "周五下午3点交报告"
        #expect(parse(chinese).spans.map { (chinese as NSString).substring(with: $0.range) } == ["周五", "下午3点"])
    }

    @Test func ignoredPhrasesStayInTheTitle() {
        let r = DateParser(now: monday, calendar: utc).parse("读《周五》这本书", ignoring: ["周五"])
        #expect(r.title == "读《周五》这本书")
        #expect(r.dueDay == nil)
        #expect(r.spans.isEmpty)
        let partly = DateParser(now: monday, calendar: utc).parse("Read Friday notes at 9pm", ignoring: ["Friday"])
        #expect(partly.title == "Read Friday notes")
        #expect(partly.reminderAt == today.date(calendar: utc, hour: 21))
    }

    @Test func moreWaysToSayADay() {
        #expect(parse("交报告 12/25").dueDay == Day(year: 2026, month: 12, day: 25))
        #expect(parse("交报告 12/25").title == "交报告")
        #expect(parse("25号交房租").dueDay == Day(year: 2026, month: 11, day: 25))
        #expect(parse("1号交房租").dueDay == Day(year: 2026, month: 12, day: 1))
        #expect(parse("Pay rent on the 1st").dueDay == Day(year: 2026, month: 12, day: 1))
        #expect(parse("周末去爬山").dueDay == Day(year: 2026, month: 11, day: 7))
        #expect(parse("下周末去爬山").dueDay == Day(year: 2026, month: 11, day: 14))
        #expect(parse("Hike this weekend").dueDay == Day(year: 2026, month: 11, day: 7))
        #expect(parse("Report end of month").dueDay == Day(year: 2026, month: 11, day: 30))
        #expect(parse("下个月体检").dueDay == Day(year: 2026, month: 12, day: 1))
        #expect(parse("下个月5号体检").dueDay == Day(year: 2026, month: 12, day: 5))
    }

    @Test func beforeWordsGoWithTheDate() {
        #expect(parse("月底前交报告").title == "交报告")
        #expect(parse("下周三之前把报告交给老王").title == "把报告交给老王")
    }
}

@Suite struct DraftingPromptTests {
    let home = newID()
    var prompt: DraftingPrompt { DraftingPrompt(now: monday, calendar: utc, lists: [("Tasks", newID()), ("Home", home)]) }

    @Test func instructionsCarryTodayAndTheLists() {
        #expect(prompt.instructions.contains("It is 10:00 on Monday 2026-11-02."))
        #expect(prompt.instructions.contains("This week: Mon 2026-11-02 (today), Tue 2026-11-03,"))
        #expect(prompt.instructions.contains("Next week: Mon 2026-11-09,"))
        #expect(prompt.instructions.contains("The week after: Mon 2026-11-16, Tue 2026-11-17, Wed 2026-11-18, Thu 2026-11-19, Fri 2026-11-20, Sat 2026-11-21, Sun 2026-11-22."))
        #expect(prompt.instructions.contains("Their lists: Tasks, Home."))
        let item = (prompt.schema["properties"] as! [String: Any])["tasks"] as! [String: Any]
        let list = ((item["items"] as! [String: Any])["properties"] as! [String: Any])["list"] as! [String: Any]
        #expect((list["enum"] as! [Any]).count == 3)
        #expect(JSONSerialization.isValidJSONObject(prompt.schema))
    }

    @Test func answersBecomeDrafts() throws {
        let answer = #"""
            {"tasks": [
              {"title": " 交水电费 ", "due": null, "remind": null,
               "repeat": {"unit": "week", "interval": 2, "weekdays": ["sun"]},
               "list": "Home", "steps": [], "important": false, "tags": ["#bills"], "note": ""},
              {"title": "Standup", "due": null, "remind": "2026-11-03T10:00", "repeat": null,
               "list": "Nope", "steps": ["Notes", " "], "important": true, "tags": [], "note": " Room 4 "},
              {"title": "  ", "due": "2026-11-05", "remind": null, "repeat": null,
               "list": null, "steps": [], "important": false, "tags": [], "note": ""},
              {"title": "Odd", "due": "2026-02-30", "remind": null,
               "repeat": {"unit": "fortnight", "interval": 1, "weekdays": []},
               "list": null, "steps": [], "important": false, "tags": [], "note": ""}
            ], "summary": " Moved it to Tuesday. "}
            """#
        let reply = try prompt.reply(fromJSON: Data(answer.utf8))
        #expect(reply.summary == "Moved it to Tuesday.")
        let drafts = reply.drafts
        #expect(drafts.map(\.title) == ["交水电费", "Standup", "Odd"])
        #expect(drafts[0].recurrence == Recurrence(unit: .week, interval: 2, weekdays: [1]))
        #expect(drafts[0].dueDay == today)
        #expect(drafts[0].listID == home)
        #expect(drafts[0].categories == ["bills"])
        #expect(drafts[1].reminderAt == Day(year: 2026, month: 11, day: 3).date(calendar: utc, hour: 10))
        #expect(drafts[1].dueDay == Day(year: 2026, month: 11, day: 3))
        #expect(drafts[1].listID == nil)
        #expect(drafts[1].steps == ["Notes"])
        #expect(drafts[1].isImportant && drafts[1].note == "Room 4")
        #expect(drafts[2].dueDay == nil && drafts[2].recurrence == nil)
    }

    /// Asking for a change sends the drafts back as the model's own answer; nothing may shift on the way.
    @Test func draftsReadBackAsWritten() throws {
        let drafts = [
            TaskDraft(title: "准备评审", dueDay: Day(year: 2026, month: 11, day: 9),
                      reminderAt: Day(year: 2026, month: 11, day: 8).date(calendar: utc, hour: 20, minute: 30),
                      steps: ["做 PPT", "约会议室"], listID: home, note: "讲第三季度"),
            TaskDraft(title: "Water plants", dueDay: today, recurrence: Recurrence(unit: .week, interval: 2, weekdays: [2, 6]),
                      categories: ["home"], isImportant: true),
        ]
        let reply = try prompt.reply(fromJSON: Data(prompt.answer(drafts).utf8))
        #expect(reply == DraftingPrompt.Reply(drafts: drafts, summary: ""))
    }
}

@Suite struct RecapTests {
    @Test func periodsRunFromTheirFirstDay() {
        let wednesday = Day(year: 2026, month: 11, day: 4)
        #expect(RecapPeriod.today.start(today: wednesday, calendar: utc) == wednesday)
        #expect(RecapPeriod.week.start(today: wednesday, calendar: utc) == today)
        #expect(RecapPeriod.week.start(today: today, calendar: utc) == today)
        #expect(RecapPeriod.month.start(today: wednesday, calendar: utc) == Day(year: 2026, month: 11, day: 1))
        #expect(RecapPeriod.year.start(today: wednesday, calendar: utc) == Day(year: 2026, month: 1, day: 1))
    }

    @Test func countsWhatWasDoneInThePeriod() throws {
        let store = try makeStore()
        let home = store.createList(title: "Home")
        let inbox = store.state.inbox!.id
        var completions: [ID: Date] = [:]
        func add(_ title: String, to list: ID, doneAt day: Int?, hour: Int = 9) -> ID {
            let id = store.addTask(title: title, to: .list(list))!
            if let day { completions[id] = utc.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }
            return id
        }
        let shop = add("Shop", to: home, doneAt: 3, hour: 18)
        _ = add("Rent", to: inbox, doneAt: 3, hour: 8)
        _ = add("Bins", to: home, doneAt: 5)
        _ = add("Too early", to: home, doneAt: 1)
        _ = add("Too late", to: home, doneAt: 9)
        _ = add("Open", to: home, doneAt: nil)
        let milk = store.addStep(title: "Milk", task: shop)!
        _ = store.addStep(title: "Eggs", task: shop)
        store.toggleStep(milk)
        store.toggleImportant([shop])
        var state = store.state
        for (id, date) in completions { state.tasks[id]?.completedAt = date }

        let recap = Queries(state: state, settings: AppSettings(), today: today, calendar: utc)
            .recap(from: Day(year: 2026, month: 11, day: 2), through: Day(year: 2026, month: 11, day: 8))
        #expect(recap.tasks.map(\.title) == ["Rent", "Shop", "Bins"])
        #expect(recap.lists == [Recap.ListCount(listID: home, count: 2), Recap.ListCount(listID: inbox, count: 1)])
        #expect(recap.important == 1 && recap.steps == 1)
        #expect(recap.activeDays == 2)
        #expect(recap.busiestDay == Day(year: 2026, month: 11, day: 3) && recap.busiestCount == 2)
        #expect(recap.byHour[18] == 1 && recap.byHour[8] == 1 && recap.byHour[9] == 1)
        #expect(recap.earliest.map { utc.component(.hour, from: $0) } == 8 && recap.latest.map { utc.component(.hour, from: $0) } == 18)
    }

    @Test func comparesWithTheStretchBefore() {
        let start = Day(year: 2026, month: 11, day: 2), end = Day(year: 2026, month: 11, day: 4)
        #expect(RecapPeriod.comparison(for: .week, start: start, end: end, calendar: utc) == (Day(year: 2026, month: 10, day: 30), Day(year: 2026, month: 11, day: 1)))
        #expect(RecapPeriod.comparison(for: nil, start: start, end: end, calendar: utc).start == Day(year: 2026, month: 10, day: 30))
        #expect(RecapPeriod.comparison(for: .month, start: Day(year: 2026, month: 3, day: 1), end: Day(year: 2026, month: 3, day: 31), calendar: utc)
            == (Day(year: 2026, month: 2, day: 1), Day(year: 2026, month: 2, day: 28)))
        #expect(RecapPeriod.comparison(for: .year, start: Day(year: 2026, month: 1, day: 1), end: end, calendar: utc).end == Day(year: 2025, month: 11, day: 4))
    }

    @Test func streaksCountDaysInARow() throws {
        let store = try makeStore()
        let list = store.createList(title: "Home")
        for index in 0..<5 { _ = store.addTask(title: "Task \(index)", to: .list(list)) }
        var state = store.state
        // Done on Oct 30, 31, Nov 1, 2 and 4; nothing yet on Nov 5.
        let ids = state.tasks.values.sorted { $0.title < $1.title }.map(\.id)
        for (id, day) in zip(ids, [(10, 30), (10, 31), (11, 1), (11, 2), (11, 4)]) {
            state.tasks[id]?.completedAt = utc.date(from: DateComponents(year: 2026, month: day.0, day: day.1, hour: 12))!
        }
        let queries = Queries(state: state, settings: AppSettings(), today: today, calendar: utc)
        let upToTuesday = queries.recap(from: Day(year: 2026, month: 11, day: 2), through: Day(year: 2026, month: 11, day: 3),
                                        comparedWith: (Day(year: 2026, month: 10, day: 31), Day(year: 2026, month: 11, day: 1)))
        #expect(upToTuesday.streak == 4 && upToTuesday.longestStreak == 1 && upToTuesday.previousCount == 2)
        let upToThursday = queries.recap(from: Day(year: 2026, month: 10, day: 26), through: Day(year: 2026, month: 11, day: 5))
        #expect(upToThursday.streak == 1 && upToThursday.longestStreak == 4)
    }

    @Test func promptCarriesEveryTaskInFull() throws {
        let store = try makeStore()
        let home = store.createList(title: "Home")
        let id = store.addTask(title: "Move house", to: .list(home))!
        _ = store.addStep(title: "Pack boxes", task: id)
        store.setNote("37 boxes, I counted", task: id)
        var state = store.state
        state.tasks[id]?.completedAt = utc.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 21, minute: 5))!
        state.tasks[id]?.createdAt = utc.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 9))!
        let recap = Queries(state: state, settings: AppSettings(), today: today, calendar: utc)
            .recap(from: today, through: Day(year: 2026, month: 11, day: 8))
        let prompt = RecapPrompt(recap: recap, state: state, calendar: utc, language: "English", periodName: "This week", listNames: [home: "Home"])
        let input = try JSONSerialization.jsonObject(with: Data(prompt.input.utf8)) as! [String: Any]
        let task = (input["tasks"] as! [[String: Any]])[0]
        #expect(task["title"] as? String == "Move house" && task["list"] as? String == "Home")
        #expect(task["note"] as? String == "37 boxes, I counted" && task["waited_days"] as? Int == 20)
        #expect(task["done"] as? String == "2026-11-03 Tue 21:05")
        #expect((task["steps"] as? [[String: Any]])?.first?["title"] as? String == "Pack boxes")
        #expect(JSONSerialization.isValidJSONObject(prompt.schema))

        let answer = #"""
            {"voices": {"proud": {"titles": [" Box master "], "comments": ["37 boxes."], "captions": ["Moved."]},
                        "humble": {"titles": [], "comments": [], "captions": []}, "poetic": {"titles": [], "comments": [], "captions": []},
                        "wry": {"titles": [], "comments": [""], "captions": []}},
             "picks": [{"n": 1, "reason": "37 boxes"}, {"n": 9, "reason": "none"}, {"n": 1, "reason": "twice"}],
             "keywords": ["#moving", "boxes"]}
            """#
        let writing = try prompt.writing(fromJSON: Data(answer.utf8))
        #expect(writing.voices[.proud]?.titles == ["Box master"] && writing.voices[.wry]?.comments == [])
        #expect(writing.picks == [RecapPrompt.Pick(taskID: id, reason: "37 boxes")])
        #expect(writing.keywords == ["moving", "boxes"])
    }
}

@Suite struct RecurrenceTests {
    @Test func monthlyClampsToMonthEnd() {
        let next = Recurrence.monthly.next(after: Day(year: 2027, month: 1, day: 31), calendar: utc)
        #expect(next == Day(year: 2027, month: 2, day: 28))
    }

    @Test func weekdaysSkipTheWeekend() {
        let friday = Day(year: 2026, month: 11, day: 6)
        #expect(Recurrence.weekdaysOnly.next(after: friday, calendar: utc) == Day(year: 2026, month: 11, day: 9))
    }

    @Test func everyOtherWeekOnOneWeekday() {
        let rule = Recurrence(unit: .week, interval: 2, weekdays: [2])  // Mondays
        #expect(rule.next(after: today, calendar: utc) == Day(year: 2026, month: 11, day: 16))
    }

    @Test func severalWeekdaysInOneWeek() {
        let rule = Recurrence(unit: .week, weekdays: [2, 4])  // Mon, Wed
        #expect(rule.next(after: today, calendar: utc) == Day(year: 2026, month: 11, day: 4))
    }
}

@Suite struct StoreTests {
    @Test func draftsAddInOrderAsOneStep() throws {
        let store = try makeStore()
        let list = store.createList(title: "Home")
        let ids = store.addTasks([
            TaskDraft(title: "Shop", steps: ["Milk", "Eggs"]),
            TaskDraft(title: "Call mum", note: "8pm"),
            TaskDraft(title: "Elsewhere", listID: store.state.inbox!.id, isImportant: true),
        ], to: .list(list))
        #expect(ids.map { store.state.tasks[$0]!.title } == ["Shop", "Call mum", "Elsewhere"])
        #expect(store.queries.sections(for: .list(list)).flatMap(\.tasks).map(\.title) == ["Shop", "Call mum"])
        #expect(store.state.steps(of: ids[0]).map(\.title) == ["Milk", "Eggs"])
        #expect(store.state.tasks[ids[1]]?.note == "8pm")
        #expect(store.state.tasks[ids[2]]?.listID == store.state.inbox!.id)
        #expect(store.state.tasks[ids[2]]?.isImportant == true)
        store.undo()
        #expect(store.state.tasks.isEmpty)
    }

    @Test func containerShapesTheNewTask() throws {
        let store = try makeStore()
        let day = store.addTask(title: "a", to: .myDay)!
        let star = store.addTask(title: "b", to: .important)!
        let plan = store.addTask(title: "c", to: .planned)!
        #expect(store.state.tasks[day]?.committedDay == today)
        #expect(store.state.tasks[star]?.isImportant == true)
        #expect(store.state.tasks[plan]?.dueDay == today)
        #expect(Set(store.state.tasks.values.map(\.listID)) == [store.state.inbox!.id])
        #expect(store.addTask(title: "d", to: .completed) == nil)
        #expect(store.addTask(title: "   ", to: .all) == nil)
    }

    @Test func myDayEndsWithTheDay() throws {
        var now = monday
        let store = try TodoStore(now: { now }, calendar: utc)
        let id = store.addTask(title: "a", to: .myDay)!
        #expect(store.queries.count(.myDay) == 1)
        now = utc.date(byAdding: .day, value: 1, to: monday)!
        #expect(store.queries.count(.myDay) == 0)
        let yesterday = store.queries.suggestions().first { $0.kind == .yesterday }
        #expect(yesterday?.tasks.map(\.id) == [id])
    }

    @Test func removingFromMyDayStopsAutoPopulateForToday() throws {
        var settings = AppSettings()
        settings.autoPopulateMyDay = true
        let store = try makeStore(settings: settings)
        let id = store.addTask(title: "a", to: .planned)!
        #expect(store.queries.count(.myDay) == 1)
        store.toggleMyDay([id])
        #expect(store.queries.count(.myDay) == 0)
        #expect(store.queries.suggestions().allSatisfy { !$0.tasks.map(\.id).contains(id) })
    }

    @Test func completingARepeatingTaskSpawnsTheNext() throws {
        let store = try makeStore()
        let id = store.addTask(title: "Standup every weekday 9am", to: .all)!
        store.addStep(title: "notes", task: id)
        store.toggleStep(store.state.steps(of: id)[0].id)
        store.toggleCompleted([id])

        #expect(store.state.tasks[id]?.isCompleted == true)
        let next = try #require(store.state.tasks.values.first { !$0.isCompleted })
        #expect(next.id != id)
        #expect(next.recurrence == .weekdaysOnly)
        #expect(next.dueDay == Day(year: 2026, month: 11, day: 4))
        #expect(next.reminderAt == Day(year: 2026, month: 11, day: 4).date(calendar: utc, hour: 9))
        #expect(store.state.steps(of: next.id).map(\.isCompleted) == [false])
        #expect(store.state.steps(of: id).map(\.isCompleted) == [true])

        store.undo()
        #expect(store.state.tasks.count == 1)
        #expect(store.state.tasks[id]?.isCompleted == false)
    }

    @Test func mixedSelectionCompletesTogetherWithoutRespawning() throws {
        let store = try makeStore()
        let plain = store.addTask(title: "plain", to: .all)!
        let rep = store.addTask(title: "rep every day", to: .all)!
        store.toggleCompleted([rep])
        #expect(store.state.tasks.count == 3)
        store.toggleCompleted([plain, rep])  // rep is already done: must not spawn again
        #expect(store.state.tasks.count == 3)
        #expect(store.state.tasks[plain]?.isCompleted == true)
    }

    @Test func undoRedoCoversDeleteListWithChildren() throws {
        let store = try makeStore()
        let list = store.createList(title: "Work")
        let task = store.addTask(title: "t", to: .list(list))!
        store.addStep(title: "s", task: task)
        store.deleteList(list)
        #expect(store.state.lists[list] == nil && store.state.tasks.isEmpty && store.state.steps.isEmpty)
        store.undo()
        #expect(store.state.tasks[task] != nil && store.state.steps.count == 1)
        store.redo()
        #expect(store.state.tasks.isEmpty)
    }

    @Test func noteTypingIsOneUndoStep() throws {
        let store = try makeStore()
        let id = store.addTask(title: "t", to: .all)!
        for text in ["h", "he", "hel"] { store.setNote(text, task: id) }
        store.undo()
        #expect(store.state.tasks[id]?.note == "")
        #expect(store.state.tasks[id] != nil)
    }

    @Test func inboxCannotBeDeletedOrRenamed() throws {
        let store = try makeStore()
        let inbox = store.state.inbox!.id
        store.deleteList(inbox)
        store.renameList(inbox, to: "x")
        #expect(store.state.lists[inbox]?.title == "Tasks")
    }

    @Test func uniqueTitlesAndUngroupKeepsLists() throws {
        let store = try makeStore()
        let a = store.createList(title: "Untitled list")
        let b = store.createList(title: "Untitled list")
        #expect(store.state.lists[b]?.title == "Untitled list (1)")
        let group = store.createGroup(name: "G")
        store.moveList(a, toGroup: group)
        store.ungroup(group)
        #expect(store.state.groups.isEmpty)
        #expect(store.state.lists[a]?.groupID == nil)
    }

    @Test func groupsTakeTurnsThroughColoursAndKeepTheirLook() throws {
        let store = try makeStore()
        let colors = [store.createGroup(name: "A"), store.createGroup(name: "B")].map { store.state.groups[$0]!.color }
        #expect(colors == Array(Sticker.Color.allCases.prefix(2)))
        let group = store.createGroup(name: "C")
        #expect(store.state.groups[group]?.icon == .folder)
        let before = store.state
        store.setGroupLook(group, color: .sage, icon: .leaf)
        store.setGroupLook(group, color: .pink, icon: .leaf)
        store.setGroupLook(group, color: .pink, icon: .book)
        #expect(store.state.groups[group]?.color == .pink && store.state.groups[group]?.icon == .book)
        store.undo()
        #expect(store.state == before)
    }

    @Test func reorderPlacesRowsBetweenNeighbours() throws {
        var settings = AppSettings()
        settings.addNewTasksOnTop = false
        let store = try makeStore(settings: settings)
        let list = store.createList(title: "L")
        let ids = ["a", "b", "c", "d"].map { store.addTask(title: $0, to: .list(list))! }
        func order() -> [String] {
            store.queries.sections(for: .list(list))[0].tasks.map(\.title)
        }
        #expect(order() == ["a", "b", "c", "d"])
        store.reorderTasks(visible: ids, moving: [3], to: 1, in: .list(list))
        #expect(order() == ["a", "d", "b", "c"])
        store.reorderTasks(visible: store.queries.sections(for: .list(list))[0].tasks.map(\.id), moving: [0], to: 4, in: .list(list))
        #expect(order() == ["d", "b", "c", "a"])
        store.reorderTasks(visible: store.queries.sections(for: .list(list))[0].tasks.map(\.id), moving: [1, 2], to: 0, in: .list(list))
        #expect(order() == ["b", "c", "d", "a"])
    }

    @Test func promoteStepMovesItToTheList() throws {
        let store = try makeStore()
        let id = store.addTask(title: "t", to: .all)!
        let step = store.addStep(title: "child", task: id)!
        let promoted = store.promoteStep(step)!
        #expect(store.state.steps.isEmpty)
        #expect(store.state.tasks[promoted]?.title == "child")
        #expect(store.state.tasks[promoted]?.listID == store.state.tasks[id]?.listID)
    }
}

@Suite struct QueryTests {
    @Test func sortKeepsMissingDueDatesLastBothWays() throws {
        let store = try makeStore()
        let list = store.createList(title: "L")
        let none = store.addTask(title: "none", to: .list(list))!
        let later = store.addTask(title: "later", to: .list(list))!
        let soon = store.addTask(title: "soon", to: .list(list))!
        store.setDueDay(today.adding(days: 9, calendar: utc), tasks: [later])
        store.setDueDay(today.adding(days: 1, calendar: utc), tasks: [soon])
        store.setSort(SortOrder(type: .dueDate, ascending: true), for: .list(list))
        #expect(store.queries.sections(for: .list(list))[0].tasks.map(\.id) == [soon, later, none])
        store.setSort(SortOrder(type: .dueDate, ascending: false), for: .list(list))
        #expect(store.queries.sections(for: .list(list))[0].tasks.map(\.id) == [later, soon, none])
    }

    @Test func plannedBuckets() throws {
        let store = try makeStore()
        let offsets: [(Int, SectionKind)] = [(-2, .earlier), (0, .today), (1, .tomorrow), (3, .thisWeek), (30, .later)]
        for (offset, _) in offsets {
            let id = store.addTask(title: "\(offset)", to: .all)!
            store.setDueDay(today.adding(days: offset, calendar: utc), tasks: [id])
        }
        let sections = store.queries.sections(for: .planned)
        #expect(sections.map(\.kind) == offsets.map(\.1))
        store.settings.plannedFilter = .overdue
        #expect(store.queries.sections(for: .planned).map(\.kind) == [.earlier])
    }

    @Test func reminderAloneCountsAsPlanned() throws {
        let store = try makeStore()
        let id = store.addTask(title: "t", to: .all)!
        store.setReminder(today.adding(days: 1, calendar: utc).date(calendar: utc, hour: 9), task: id)
        #expect(store.queries.sections(for: .planned).map(\.kind) == [.tomorrow])
    }

    @Test func allGroupsByListInSidebarOrderAndExcludesCompleted() throws {
        let store = try makeStore()
        let first = store.createList(title: "First")
        let second = store.createList(title: "Second")
        store.addTask(title: "b", to: .list(second))
        let done = store.addTask(title: "a", to: .list(first))!
        store.addTask(title: "inbox", to: .all)
        store.toggleCompleted([done])
        #expect(store.queries.sections(for: .all).map(\.kind) == [.list(store.state.inbox!.id), .list(second)])
        #expect(store.queries.sections(for: .completed).map(\.kind) == [.list(first)])
    }

    @Test func searchReportsWhichFieldMatched() throws {
        let store = try makeStore()
        let title = store.addTask(title: "Café run", to: .all)!
        let step = store.addTask(title: "x", to: .all)!
        store.addStep(title: "cafe beans", task: step)
        let note = store.addTask(title: "y", to: .all)!
        store.setNote("meet at the CAFE", task: note)
        let category = store.addTask(title: "z #cafe", to: .all)!
        let sections = store.queries.search("cafe")
        #expect(sections.map(\.kind) == [.hitTasks, .hitSteps, .hitNotes, .hitCategories])
        #expect(sections.map { $0.tasks[0].id } == [title, step, note, category])
        #expect(store.queries.search("  ").isEmpty)
    }

    @Test func suggestionsDoNotRepeatATask() throws {
        let store = try makeStore()
        let ids = (0..<4).map { store.addTask(title: "t\($0)", to: .all)! }
        store.setDueDay(today, tasks: [ids[0]])
        store.setDueDay(today.adding(days: -3, calendar: utc), tasks: [ids[1]])
        store.setDueDay(today.adding(days: 2, calendar: utc), tasks: [ids[2]])
        store.toggleMyDay([ids[3]])
        let sections = store.queries.suggestions()
        #expect(sections.map(\.kind) == [.today, .earlier, .upcoming])
        let shown = sections.flatMap { $0.tasks.map(\.id) }
        #expect(Set(shown).count == shown.count)
        #expect(!shown.contains(ids[3]))
    }

    @Test func badgeModes() throws {
        var settings = AppSettings()
        settings.badge = .dueAndOverdue
        let store = try makeStore(settings: settings)
        let due = store.addTask(title: "a", to: .all)!
        store.setDueDay(today.adding(days: -1, calendar: utc), tasks: [due])
        store.addTask(title: "b", to: .myDay)
        #expect(store.queries.badgeCount == 1)
        store.settings.badge = .myDay
        #expect(store.queries.badgeCount == 1)
        store.settings.badge = .never
        #expect(store.queries.badgeCount == 0)
    }

    @Test func smartListVisibility() throws {
        var settings = AppSettings()
        settings.hideEmptySmartLists = true
        let store = try makeStore(settings: settings)
        #expect(!store.queries.isVisible(.important))
        #expect(store.queries.isVisible(.myDay))
        store.addTask(title: "x", to: .important)
        #expect(store.queries.isVisible(.important))
        #expect(!store.queries.isVisible(.completed))
    }
}

/// A class so that `deinit` can remove each test's database, which `TMPDIR` would otherwise keep.
@Suite final class PersistenceTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func tempDatabasePath() -> String {
        directory.appendingPathComponent("todo.sqlite").path
    }

    @Test func everyFieldSurvivesAReopen() throws {
        let path = tempDatabasePath()
        var expected: TodoState
        do {
            let store = try makeStore(try Database(path: path))
            let group = store.createGroup(name: "G")
            let list = store.createList(title: "L", group: group)
            let id = store.addTask(title: "Standup every weekday 9am #work", to: .list(list))!
            store.setNote("多行\n笔记", task: id)
            store.toggleImportant([id])
            store.toggleMyDay([id])
            store.addStep(title: "步骤", task: id)
            store.addAttachment(Attachment(taskID: id, name: "a.pdf", size: 12, addedAt: monday))
            store.setSort(SortOrder(type: .alphabetical, ascending: false), for: .list(list))
            store.setSticker(Sticker(.heart, .pink), list: list)
            store.setGroupLook(group, color: .sage, icon: .leaf)
            expected = store.state
        }
        let reopened = try makeStore(try Database(path: path))
        #expect(reopened.state == expected)
    }

    @Test func updatingAParentKeepsItsChildren() throws {
        let path = tempDatabasePath()
        do {
            let store = try makeStore(try Database(path: path))
            let list = store.createList(title: "L")
            let id = store.addTask(title: "t", to: .list(list))!
            store.addStep(title: "s", task: id)
            store.renameList(list, to: "L2")
            store.setTitle("t2", task: id)
        }
        let reopened = try makeStore(try Database(path: path))
        #expect(reopened.state.tasks.count == 1)
        #expect(reopened.state.steps.count == 1)
    }

    @Test func undoOfADeleteIsWrittenThrough() throws {
        let path = tempDatabasePath()
        let store = try makeStore(try Database(path: path))
        let list = store.createList(title: "L")
        let id = store.addTask(title: "t", to: .list(list))!
        store.addStep(title: "s", task: id)
        store.deleteList(list)
        #expect(try Database(path: path).load().tasks.isEmpty)
        store.undo()
        let loaded = try Database(path: path).load()
        #expect(loaded.tasks[id] != nil)
        #expect(loaded.steps.count == 1)
    }

    @Test func listsFromTheFirstSchemaGetStickers() throws {
        let path = tempDatabasePath()
        var handle: OpaquePointer?
        sqlite3_open(path, &handle)
        sqlite3_exec(handle, """
            CREATE TABLE list_groups (id TEXT PRIMARY KEY, name TEXT NOT NULL, position REAL NOT NULL,
                is_expanded INTEGER NOT NULL);
            CREATE TABLE lists (id TEXT PRIMARY KEY, title TEXT NOT NULL,
                group_id TEXT REFERENCES list_groups(id) ON DELETE SET NULL, position REAL NOT NULL,
                is_inbox INTEGER NOT NULL, theme TEXT NOT NULL, sort_type TEXT NOT NULL,
                sort_ascending INTEGER NOT NULL, show_completed INTEGER NOT NULL, created_at REAL NOT NULL);
            CREATE TABLE tasks (id TEXT PRIMARY KEY, list_id TEXT NOT NULL REFERENCES lists(id) ON DELETE CASCADE,
                title TEXT NOT NULL, note TEXT NOT NULL, is_important INTEGER NOT NULL, completed_at REAL,
                due_day TEXT, reminder_at REAL, recurrence TEXT, committed_day TEXT, committed_order REAL NOT NULL,
                postponed_day TEXT, categories TEXT NOT NULL, position REAL NOT NULL, created_at REAL NOT NULL);
            CREATE TABLE steps (id TEXT PRIMARY KEY, task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
                title TEXT NOT NULL, is_completed INTEGER NOT NULL, position REAL NOT NULL);
            CREATE TABLE attachments (id TEXT PRIMARY KEY,
                task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE, name TEXT NOT NULL,
                size INTEGER NOT NULL, added_at REAL NOT NULL);
            INSERT INTO list_groups VALUES ('g', 'Projects', 0, 1);
            INSERT INTO lists VALUES ('inbox', 'Tasks', NULL, 0, 1, 'blue', 'manual', 1, 1, 0);
            INSERT INTO lists VALUES ('work', 'Work', NULL, 1, 0, 'teal', 'manual', 1, 1, 0);
            INSERT INTO tasks VALUES ('t', 'work', 'Keep me', '', 0, NULL, NULL, NULL, NULL, NULL, 0, NULL,
                '[]', 0, 0);
            PRAGMA user_version = 1;
            """, nil, nil, nil)
        sqlite3_close(handle)

        let state = try Database(path: path).load()
        #expect(state.lists["inbox"]?.sticker == Sticker(.square, .blue))
        #expect(state.lists["work"]?.sticker == Sticker(.circle, .blue))
        #expect(state.tasks["t"]?.title == "Keep me")
        #expect(state.groups["g"]?.color == .blue && state.groups["g"]?.icon == .folder)
    }

    @Test func settingsFromAnOlderVersionKeepDefaults() throws {
        let data = Data(#"{"playCompletionSound": false, "somethingRemoved": 1}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(settings.playCompletionSound == false)
        #expect(settings.addNewTasksOnTop == true)
        #expect(settings.hiddenSmartLists == ["completed"])
    }
}

@Suite struct ThemeFileTests {
    @Test func ghosttyThemeKeepsItsColoursOnPlainPaper() {
        let (theme, issues) = Theme.parse("""
            # Solarized-ish
            palette = 1=#dc322f
            background = fdf6e3
            foreground = "#657b83"
            cursor-text = #fdf6e3
            """)
        #expect(issues.isEmpty)
        #expect(theme.background == 0xFDF6E3)
        #expect(theme.foreground == 0x657B83)
        #expect(theme.color(.coral) == 0xDC322F)
        #expect(theme.color(.sage) == Theme().color(.sage))
        #expect(theme.paper == .plain)
        #expect(theme.stickers == false)
    }

    @Test func badLinesAreSkippedWithTheirLineNumbers() {
        let (theme, issues) = Theme.parse("""
            background = #f4f2ec
            cursor-color = #2f4f9
            paper = squares
            palette = 300=#ffffff
            just words
            stickers = yes
            paper-size = 16
            """)
        #expect(issues.map(\.line) == [2, 3, 4, 5, 6])
        #expect(issues[0].problem == .invalidColor)
        #expect(issues[1].problem == .invalidChoice(["grid", "dot", "ruled", "plain"]))
        #expect(issues[2].problem == .invalidPalette)
        #expect(issues[3].problem == .notKeyValue)
        #expect(issues[4].problem == .invalidBool)
        #expect(theme.cursorColor == Theme().cursorColor)
        #expect(theme.paperSize == 16)
    }

    @Test func builtInThemesParseCleanly() {
        for builtIn in BuiltInTheme.all {
            #expect(Theme.parse(builtIn.text).1.isEmpty, "\(builtIn.name)")
        }
        let journal = Theme.parse(BuiltInTheme.journal.text).0
        #expect(journal.paper == .grid)
        #expect(journal.stickers)
        #expect(!journal.isDark)
        #expect(journal.accent == journal.cursorColor)
    }

    @Test func accentReadsOnDarkPaperWithoutACursorColour() {
        let theme = Theme.parse("background = #1e1e2e\nforeground = #cdd6f4").0
        #expect(theme.cursorColor.contrast(with: theme.background) < 4.5)
        #expect(theme.accent.contrast(with: theme.background) >= 4.5)
        #expect(theme.accent != theme.foreground)
    }

    @Test func darkBackgroundIsDark() {
        #expect(Theme.parse("background = #1e1e2e").0.isDark)
    }

    @Test func configReadsThemesAndFontLists() {
        let (config, issues) = AppearanceConfig.parse("""
            theme = light:Journal,dark:My Night
            font-family = JetBrains Mono
            font-family = PingFang SC
            title-font-family = Gaegu
            font-size = 14
            """)
        #expect(issues.isEmpty)
        #expect(config.themeName(dark: false) == "Journal")
        #expect(config.themeName(dark: true) == "My Night")
        #expect(config.fontFamilies == ["JetBrains Mono", "PingFang SC"])
        #expect(config.titleFontFamilies == ["Gaegu"])
        #expect(config.fontSize == 14)
        #expect(AppearanceConfig.parse("theme = Notebook Paper").0.themeName(dark: true) == "Notebook Paper")
        #expect(AppearanceConfig.parse("font-family = A\nfont-family =").0.fontFamilies.isEmpty)
        #expect(AppearanceConfig.parse("theme = light:").1.first?.problem == .invalidTheme)
    }

    @Test func settingTheThemeKeepsTheRestOfTheFile() {
        let text = "# mine\nfont-size = 15\ntheme = Journal\n"
        #expect(AppearanceConfig.setting(theme: "Notebook Paper", dark: false, in: text)
            == "# mine\nfont-size = 15\ntheme = Notebook Paper\n")
        #expect(AppearanceConfig.setting(theme: "Journal", dark: false, in: "font-size = 15\n")
            == "font-size = 15\ntheme = Journal\n")
        #expect(AppearanceConfig.setting(theme: "Night", dark: true, in: "theme = light:Journal,dark:Old\n")
            == "theme = light:Journal,dark:Night\n")
    }

    @Test func listsTakeStickerColoursInTurn() throws {
        let store = try makeStore()
        let a = store.createList(title: "A")
        let b = store.createList(title: "B")
        let c = store.createList(title: "C", sticker: Sticker(.star, .coral))
        #expect(store.state.inbox?.sticker == Sticker(.square, .blue))
        #expect(store.state.lists[a]?.sticker.color != store.state.lists[b]?.sticker.color)
        #expect(store.state.lists[c]?.sticker == Sticker(.star, .coral))
        store.setSticker(Sticker(.cloud, .sage), list: a)
        #expect(store.state.lists[a]?.sticker == Sticker(.cloud, .sage))
        store.undo()
        #expect(store.state.lists[a]?.sticker.shape == .circle)
    }
}
