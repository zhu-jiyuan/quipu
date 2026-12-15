import Foundation
import Testing
@testable import QuipuCommands
@testable import TodoCore

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2
    return calendar
}()

private let monday = utc.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 10))!

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
}

@Suite final class QuipuTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let store: TodoStore

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = try TodoStore(database: Database(path: folder.appendingPathComponent("todo.sqlite").path), now: { monday }, calendar: utc)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private var home: URL { folder.appendingPathComponent("home") }

    @discardableResult
    private func quipu(_ arguments: String..., input: String = "") -> Quipu.Outcome {
        Quipu(home: home, input: { input }, open: { _ in self.store }).run(arguments)
    }

    private func task(_ title: String) -> TodoTask? {
        store.state.tasks.values.first { $0.title == title }
    }

    private func json(_ outcome: Quipu.Outcome) throws -> [[String: Any]] {
        try #require(try JSONSerialization.jsonObject(with: Data(outcome.output.utf8)) as? [[String: Any]])
    }

    @Test func addReadsDatesTimesAndTagsAsTheAppDoes() throws {
        let outcome = quipu("add", "Call", "mom", "tomorrow", "3pm", "#home")
        #expect(outcome.status == 0)
        let added = try #require(task("Call mom"))
        #expect(added.dueDay == Day(year: 2026, month: 11, day: 3))
        #expect(added.reminderAt == at(3, 15))
        #expect(added.categories == ["home"])
        #expect(added.listID == store.state.inbox?.id)
        #expect(outcome.output == "\(added.id.prefix(8))  [ ] Call mom  (Tasks, due 2026-11-03, reminder 2026-11-03 15:00, #home)\n")
    }

    @Test func addTakesItsDetailsExactly() throws {
        quipu("lists", "add", "Home")
        let outcome = quipu(
            "add", "Pay rent", "--due", "2026-11-20", "--remind", "2026-11-20 09:00", "--list", "home", "--my-day", "--important",
            "--note", "Landlord", "--step", "Transfer", "--step", "Keep the receipt"
        )
        #expect(outcome.status == 0)
        let added = try #require(task("Pay rent"))
        #expect(added.dueDay == Day(year: 2026, month: 11, day: 20))
        #expect(added.reminderAt == at(20, 9))
        #expect(store.state.lists[added.listID]?.title == "Home")
        #expect(store.queries.isInMyDay(added))
        #expect(added.isImportant)
        #expect(added.note == "Landlord")
        #expect(store.state.steps(of: added.id).map(\.title) == ["Transfer", "Keep the receipt"])
    }

    @Test func addMakesATaskOfEachLineOfItsInput() throws {
        quipu("lists", "add", "Trip")
        let outcome = quipu("add", "-", "--list", "Trip", "--my-day", input: "Book flights\n\n  Pack  \nVisa by friday\n")
        #expect(outcome.status == 0)
        #expect(outcome.output.split(separator: "\n").count == 3)
        let trip = try #require(store.state.lists.values.first { $0.title == "Trip" })
        let added = store.state.tasks(inList: trip.id)
        #expect(Set(added.map(\.title)) == ["Book flights", "Pack", "Visa"])
        #expect(added.allSatisfy(store.queries.isInMyDay))
        #expect(task("Visa")?.dueDay == Day(year: 2026, month: 11, day: 6))
    }

    @Test func viewsShowWhatIsOpenInThem() throws {
        quipu("add", "Today", "--my-day")
        quipu("add", "Starred", "--important")
        quipu("add", "Dated", "--due", "2026-11-05")
        quipu("add", "Finished")
        quipu("done", task("Finished")!.id)
        func titles(_ arguments: String...) -> Set<String> {
            let output = Quipu(home: home, input: { "" }, open: { _ in self.store }).run(arguments).output
            return Set(output.split(separator: "\n").map { line in
                String(line.dropFirst(14).prefix { $0 != "(" }).trimmed
            })
        }
        #expect(titles("tasks", "my-day") == ["Today"])
        #expect(titles("tasks", "important") == ["Starred"])
        #expect(titles("tasks", "planned") == ["Dated"])
        #expect(titles("tasks") == ["Today", "Starred", "Dated"])
        #expect(titles("tasks", "completed") == ["Finished"])
        #expect(titles("tasks", "--list", "inbox") == ["Today", "Starred", "Dated"])
        #expect(titles("tasks", "--search", "fini") == ["Finished"])
    }

    @Test func jsonGivesFullIdsAndEveryFieldNullWhenEmpty() throws {
        quipu("add", "Water plants every day #home", "--step", "Fill the can")
        let tasks = try json(quipu("tasks", "--json"))
        let first = try #require(tasks.first)
        #expect(first["id"] as? String == task("Water plants")?.id)
        #expect(first["due"] as? String == "2026-11-02")
        #expect(first["reminder"] is NSNull)
        #expect(first["completedAt"] is NSNull)
        #expect((first["repeats"] as? [String: Any])?["unit"] as? String == "day")
        #expect(first["tags"] as? [String] == ["home"])
        #expect((first["list"] as? [String: Any])?["title"] as? String == "Tasks")
        #expect(((first["steps"] as? [[String: Any]])?.first)?["title"] as? String == "Fill the can")
        #expect(first["addedAt"] as? String == "2026-11-02T10:00:00Z")
    }

    @Test func doneTakesIdsFromItsArgumentsOrFromAnotherCommandsOutput() throws {
        quipu("add", "One", "--my-day")
        quipu("add", "Two", "--my-day")
        quipu("add", "Three")
        let one = try #require(task("One"))
        #expect(quipu("done", String(one.id.prefix(6))).status == 0)
        #expect(task("One")?.isCompleted == true)

        #expect(quipu("reopen", one.id).status == 0)
        #expect(task("One")?.isCompleted == false)

        let myDay = quipu("tasks", "my-day").output
        #expect(quipu("done", "-", input: myDay).status == 0)
        #expect(task("One")?.isCompleted == true)
        #expect(task("Two")?.isCompleted == true)
        #expect(task("Three")?.isCompleted == false)
        #expect(quipu("done", "-", input: "").status == 0)
    }

    @Test func aBatchWithAnIdThatNamesNoTaskChangesNothing() throws {
        quipu("add", "Real")
        let real = try #require(task("Real"))
        let outcome = quipu("done", real.id, "ffffffff")
        #expect(outcome.status == 1)
        #expect(outcome.error.contains("no task has an id starting with ffffffff"))
        #expect(task("Real")?.isCompleted == false)
    }

    @Test func anIdThatIsTooShortOrNamesSeveralTasksIsRefused() throws {
        let list = try #require(store.state.inbox?.id)
        store.mutate { state in
            for (id, title) in [("abcd1111-0000-4000-8000-000000000001", "First"), ("abcd2222-0000-4000-8000-000000000002", "Second")] {
                state.tasks[id] = TodoTask(id: id, listID: list, title: title)
            }
        }
        let shared = quipu("done", "abcd")
        #expect(shared.status == 1)
        #expect(shared.error.contains("2 tasks have ids starting with abcd"))
        #expect(quipu("done", "abc").error.contains("too short"))
        #expect(quipu("done", "abcd1").status == 0)
        #expect(task("First")?.isCompleted == true)
        #expect(task("Second")?.isCompleted == false)
    }

    @Test func editChangesWhatItIsToldToAndNoneClears() throws {
        quipu("add", "Report", "--due", "2026-11-04", "--remind", "2026-11-04 09:00")
        quipu("add", "Slides")
        let (report, slides) = (try #require(task("Report")).id, try #require(task("Slides")).id)

        #expect(quipu("edit", report, slides, "--due", "next friday", "--important", "--my-day", "--note", "For Ada").status == 0)
        for id in [report, slides] {
            let edited = try #require(store.state.tasks[id])
            #expect(edited.dueDay == Day(year: 2026, month: 11, day: 13))
            #expect(edited.isImportant)
            #expect(store.queries.isInMyDay(edited))
            #expect(edited.note == "For Ada")
        }

        #expect(quipu("edit", report, "--due", "none", "--remind", "none", "--not-important", "--not-my-day", "--title", "Final report").status == 0)
        let cleared = try #require(store.state.tasks[report])
        #expect(cleared.title == "Final report")
        #expect(cleared.dueDay == nil)
        #expect(cleared.reminderAt == nil)
        #expect(!cleared.isImportant)
        #expect(!store.queries.isInMyDay(cleared))

        #expect(quipu("edit", report, slides, "--title", "Same").status == 2)
        #expect(quipu("edit", report).status == 2)
        #expect(quipu("edit", report, "--important", "--not-important").status == 2)
    }

    @Test func aDayOrTimeThatCannotBeReadChangesNothing() throws {
        quipu("add", "Report")
        let report = try #require(task("Report"))
        let outcome = quipu("edit", report.id, "--due", "someday", "--important")
        #expect(outcome.status == 2)
        #expect(outcome.error.contains("\"someday\" is not a day"))
        #expect(task("Report") == report)
        #expect(quipu("add", "Call", "--remind", "tomorrow").status == 2)
        #expect(quipu("edit", report.id, "--due", "every monday").status == 2)
        #expect(task("Call") == nil)
    }

    @Test func moveAndDelete() throws {
        quipu("lists", "add", "Work")
        quipu("add", "Draft")
        quipu("add", "Old")
        let draft = try #require(task("Draft"))
        #expect(quipu("move", draft.id, "--to", "work").status == 0)
        #expect(store.state.lists[task("Draft")!.listID]?.title == "Work")
        #expect(quipu("move", draft.id, "--to", "Nowhere").error.contains("no list is called Nowhere"))

        let old = try #require(task("Old"))
        let deleted = quipu("delete", old.id)
        #expect(deleted.status == 0)
        #expect(deleted.output.contains("Old"))
        #expect(task("Old") == nil)
    }

    @Test func aRepeatingTaskThatIsDoneGetsItsNext() throws {
        quipu("add", "Water plants every day")
        let first = try #require(task("Water plants"))
        quipu("done", first.id)
        let open = store.state.tasks.values.filter { $0.title == "Water plants" && !$0.isCompleted }
        #expect(open.map(\.dueDay) == [Day(year: 2026, month: 11, day: 3)])
    }

    @Test func listsAreInSidebarOrderWithTheirOpenCounts() throws {
        quipu("lists", "add", "Work")
        quipu("add", "A", "--list", "work")
        quipu("add", "B", "--list", "work")
        let lists = try json(quipu("lists", "--json"))
        #expect(lists.map { $0["title"] as? String } == ["Tasks", "Work"])
        #expect(lists.map { $0["open"] as? Int } == [0, 2])
        #expect(lists.first?["inbox"] as? Bool == true)
    }

    private func list(_ title: String) -> TaskList? {
        store.state.lists.values.first { $0.title == title }
    }

    @Test func listsAndGroupsChangeSeveralAtATime() throws {
        for name in ["A", "B", "C"] { quipu("lists", "add", name) }
        let grouped = quipu("lists", "group", "A", "b", "--name", "Work", "--json")
        #expect(grouped.status == 0)
        let work = try #require(store.state.groups.values.first { $0.name == "Work" })
        #expect(store.state.lists(inGroup: work.id).map(\.title) == ["A", "B"])
        #expect(try json(grouped).first?["name"] as? String == "Work")
        #expect(quipu("lists", "move", "C", "--to", "work").status == 0)
        #expect(store.state.lists(inGroup: work.id).map(\.title) == ["A", "B", "C"])
        #expect(quipu("lists", "edit", "A", "C", "--color", "Pink", "--shape", "star").status == 0)
        #expect(list("A")?.sticker == Sticker(.star, .pink) && list("C")?.sticker == Sticker(.star, .pink))
        #expect(list("B")?.sticker != Sticker(.star, .pink))
        #expect(quipu("lists", "move", "A", "--to", "none").status == 0)
        #expect(list("A")?.groupID == nil)
        #expect(quipu("groups", "edit", "Work", "--name", "Job", "--icon", "LEAF").status == 0)
        #expect(store.state.groups[work.id].map { $0.name == "Job" && $0.icon == .leaf } == true)
        let freed = quipu("groups", "ungroup", "job")
        #expect(freed.status == 0 && freed.output.contains("B") && store.state.groups.isEmpty)
        #expect(quipu("lists", "put-away", "B").status == 0)
        #expect(list("B")?.isArchived == true)
        quipu("add", "In C", "--list", "C")
        #expect(quipu("lists", "delete", "A", "C").status == 0)
        #expect(list("A") == nil && list("C") == nil && task("In C") == nil)
    }

    @Test func aBatchOfListsOrGroupsWithOneThatIsNotThereChangesNothing() {
        quipu("lists", "add", "A")
        quipu("lists", "add", "B")
        let look = list("A")?.sticker
        let missing = quipu("lists", "delete", "A", "Nope")
        #expect(missing.status == 1 && missing.error.contains("no list is called Nope"))
        #expect(list("A") != nil)
        let inbox = quipu("lists", "put-away", "B", "inbox")
        #expect(inbox.status == 1 && inbox.error.contains("built in"))
        #expect(list("B")?.isArchived == false && store.state.inbox?.isArchived == false)
        #expect(quipu("lists", "edit", "A", "Tasks", "--color", "pink").status == 1)
        #expect(quipu("lists", "edit", "A", "--color", "red").error.contains("butter, pink, blue, sage, coral"))
        #expect(quipu("lists", "edit", "A", "B", "--name", "C").status == 2)
        #expect(quipu("lists", "move", "A", "--to", "Nowhere").status == 1)
        #expect(quipu("groups", "ungroup", "Nowhere").status == 1)
        #expect(quipu("lists", "sort").status == 2)
        #expect(list("A")?.sticker == look && store.state.groups.isEmpty)
    }

    @Test func listsAddMakesAListOfEachLineOfItsInputInTheGroupNamed() throws {
        quipu("lists", "add", "Seed")
        quipu("lists", "group", "Seed", "--name", "Trip")
        let outcome = quipu("lists", "add", "-", "--group", "trip", input: "Flights\nHotels\n\n")
        #expect(outcome.status == 0)
        let trip = try #require(store.state.groups.values.first { $0.name == "Trip" })
        #expect(store.state.lists(inGroup: trip.id).map(\.title) == ["Seed", "Flights", "Hotels"])
        let groups = try json(quipu("groups", "--json"))
        #expect((groups.first?["lists"] as? [[String: Any]])?.compactMap { $0["title"] as? String } == ["Seed", "Flights", "Hotels"])
    }

    @Test func mistakesInTheCommandLineAreUsageErrors() {
        #expect(quipu().status == 0)
        #expect(quipu().output.hasPrefix("quipu: your Quipu to-do list"))
        #expect(quipu("--help").output == quipu("help").output)
        #expect(quipu("finish").status == 2)
        #expect(quipu("tasks", "--colour", "red").status == 2)
        #expect(quipu("tasks", "--list").error.contains("--list needs a value"))
        #expect(quipu("done", "--to", "Work").error.contains("quipu done does not take --to"))
        #expect(quipu("done").status == 2)
        #expect(quipu("tasks", "someday").status == 2)
    }

    @Test func theSkillIsPrintedAndInstalledForClaudeCode() throws {
        let printed = quipu("skill").output
        #expect(printed.hasPrefix("---\nname: quipu\ndescription: "))
        #expect(quipu("skill", "install").status == 0)
        let installed = try String(contentsOf: home.appendingPathComponent(".claude/skills/quipu/SKILL.md"), encoding: .utf8)
        #expect(installed == printed)
    }

    @Test func theCommandFindsTheAppItCameInThroughItsLink() throws {
        let app = folder.appendingPathComponent("Quipu.app")
        let helpers = app.appendingPathComponent("Contents/Helpers")
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleName": "Quipu"], format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        let program = helpers.appendingPathComponent("quipu")
        try Data().write(to: program)
        let link = folder.appendingPathComponent("bin/quipu")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: program)

        #expect(TodoStore.standardDirectory(for: Quipu.app(containing: link)).lastPathComponent == "Quipu")
        #expect(TodoStore.standardDirectory(for: Quipu.app(containing: folder.appendingPathComponent("debug/quipu"))).lastPathComponent == "Quipu Dev")
    }

    @Test func aSignedInDataFolderRecordsWhatItOwesTheServer() throws {
        let signedIn = folder.appendingPathComponent("signed-in")
        try FileManager.default.createDirectory(at: signedIn, withIntermediateDirectories: true)
        #expect(Account(login: "ada", space: "5b1a0000-0000-4000-8000-0000000000aa", token: "t").write(to: Account.file(in: signedIn)))
        let linked = try Quipu.openStore(in: signedIn)
        #expect(linked.state.inbox?.id == "5b1a0000-0000-4000-8000-0000000000aa")
        let id = try #require(linked.addTask(title: "From the command line", to: .myDay))
        #expect(try Quipu.openStore(in: signedIn).ledger?.marks[id] == .whole)

        let local = try Quipu.openStore(in: folder.appendingPathComponent("local"))
        local.addTask(title: "Only here", to: .myDay)
        #expect(local.ledger == nil)
    }
}
