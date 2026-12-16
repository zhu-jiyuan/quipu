import Foundation
import Testing
@testable import TodoCore

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2
    return calendar
}()

private let monday = utc.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 10))!
private let space = "5b1a0000-0000-4000-8000-000000000001"

private func november(_ day: Int) -> Day { Day(year: 2026, month: 11, day: day) }

private func unlinked(_ database: Database? = nil) throws -> TodoStore {
    try TodoStore(database: database, now: { monday }, calendar: utc)
}

private func device(_ database: Database? = nil) throws -> TodoStore {
    let store = try unlinked(database)
    store.link(inbox: space)
    return store
}

private func wire<Message: Codable>(_ message: Message) throws -> Message {
    try JSONDecoder().decode(Message.self, from: JSONEncoder().encode(message))
}

private final class FakeServer {
    var account: SyncAnswer.Account?
    private var rows: [ID: (row: SyncRow, seq: Int)] = [:]
    private var gone: [ID: Int] = [:]
    private var seq = 0

    func answer(_ request: SyncRequest) -> SyncAnswer {
        for change in request.changes {
            switch change.op {
            case .put:
                seq += 1
                gone[change.id] = nil
                rows[change.id] = (SyncRow(id: change.id, kind: change.kind!, data: change.data!), seq)
            case .patch:
                guard var row = rows[change.id]?.row else { continue }
                seq += 1
                for (field, value) in change.data! { row.data[field] = value == .null ? nil : value }
                rows[change.id] = (row, seq)
            case .delete:
                guard rows.removeValue(forKey: change.id) != nil else { continue }
                seq += 1
                gone[change.id] = seq
            }
        }
        let since = request.cursors[space] ?? 0
        return SyncAnswer(spaces: [space: SyncAnswer.Space(
            rows: rows.values.filter { $0.seq > since }.sorted { $0.seq < $1.seq }.map(\.row),
            gone: gone.filter { $0.value > since }.map(\.key).sorted(),
            cursor: seq
        )], account: account)
    }

    func exchange(_ stores: TodoStore...) throws {
        for store in stores {
            guard let request = store.syncRequest() else { continue }
            store.merge(try wire(answer(try wire(request))), to: request)
        }
    }

    var state: TodoState {
        var state = TodoState()
        for held in rows.values { state.put(held.row) }
        return state
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func act(_ store: TodoStore, _ random: inout Seeded) {
    let state = store.state
    let lists = state.lists.keys.sorted()
    let made = state.lists.values.filter { !$0.isInbox }.map(\.id).sorted()
    let groups = state.groups.keys.sorted()
    let task = state.tasks.keys.sorted().randomElement(using: &random)
    let step = state.steps.keys.sorted().randomElement(using: &random)
    let label = "\(random.next() % 1000)"
    switch Int.random(in: 0..<24, using: &random) {
    case 0...3:
        store.addTask(title: "Task \(label)", to: .list(lists.randomElement(using: &random)!))
    case 4:
        store.addTasks([TaskDraft(title: "Again \(label)", dueDay: november(2), recurrence: .daily, steps: ["One"])], to: .myDay)
    case 5:
        if let task { store.setTitle("Title \(label)", task: task) }
    case 6:
        if let task { store.setNote("Note \(label)", task: task) }
    case 7:
        if let task { store.toggleImportant([task]) }
    case 8, 9:
        if let task { store.toggleCompleted([task]) }
    case 10:
        let day = Bool.random(using: &random) ? nil : november(Int.random(in: 1...28, using: &random))
        if let task { store.setDueDay(day, tasks: [task]) }
    case 11:
        if let task { store.toggleMyDay([task]) }
    case 12:
        if let task { store.moveTasks([task], toList: lists.randomElement(using: &random)!) }
    case 13, 14:
        if let task { store.deleteTasks([task]) }
    case 15:
        if let task { store.addStep(title: "Step \(label)", task: task) }
    case 16:
        guard let step else { break }
        if Bool.random(using: &random) { store.toggleStep(step) } else { store.deleteStep(step) }
    case 17:
        store.createList(title: "List \(label)", group: Bool.random(using: &random) ? groups.randomElement(using: &random) : nil)
    case 18:
        if let list = made.randomElement(using: &random) { store.deleteLists([list]) }
    case 19:
        if let list = made.randomElement(using: &random) {
            store.moveLists([list], toGroup: groups.randomElement(using: &random), at: 0)
        }
    case 20:
        store.createGroup(name: "Group \(label)")
    case 21:
        if let group = groups.randomElement(using: &random) { store.ungroup([group]) }
    case 22:
        store.undo()
    default:
        store.redo()
    }
}

@Suite struct SyncTests {
    @Test func jsonKeepsBooleansNumbersAndNullApart() throws {
        let text = #"{"a":true,"b":1,"c":0,"d":null,"e":725846400.1234568,"f":[1,"x"],"g":{"h":false}}"#
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        #expect(value == .object([
            "a": .bool(true), "b": .number(1), "c": .number(0), "d": .null, "e": .number(725846400.1234568),
            "f": .array([.number(1), .string("x")]), "g": .object(["h": .bool(false)]),
        ]))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(value), as: UTF8.self) == text)
    }

    @Test func everyKindOfRowSurvivesTheWire() throws {
        let store = try unlinked()
        let group = store.createGroup(name: "G")
        let list = store.createList(title: "L", group: group)
        let id = store.addTask(title: "Standup every weekday 9am #work", to: .list(list))!
        store.setNote("多行\n笔记", task: id)
        store.toggleImportant([id])
        store.toggleMyDay([id])
        store.addStep(title: "步骤", task: id)
        store.toggleCompleted([id])
        store.archiveLists([list])
        store.keepRecap("{}")

        var copy = TodoState()
        var kinds: Set<String> = []
        for rowID in store.state.rowIDs {
            let row = try wire(try #require(store.state.row(rowID)))
            #expect(row.data["id"] == nil)
            kinds.insert(row.kind)
            copy.put(row)
        }
        #expect(kinds == ["group", "list", "task", "step", "recap"])
        #expect(copy == store.state)
    }

    @Test func theWireFormatIsTheOneTheServerReads() throws {
        let request = SyncRequest(cursors: [space: 7], changes: [
            SyncChange(op: .put, id: "a", kind: "step", data: ["title": .string("x")]),
            SyncChange(op: .patch, id: "b", data: ["dueDay": .null]),
            SyncChange(op: .delete, id: "c"),
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let put = #"{"data":{"title":"x"},"id":"a","kind":"step","op":"put"}"#
        let patch = #"{"data":{"dueDay":null},"id":"b","op":"patch"}"#
        let delete = #"{"id":"c","op":"delete"}"#
        #expect(String(decoding: try encoder.encode(request), as: UTF8.self)
            == #"{"changes":[\#(put),\#(patch),\#(delete)],"cursors":{"\#(space)":7}}"#)

        let answer = #"{"spaces":{"\#(space)":{"rows":[{"id":"a","kind":"step","data":{"title":"x"}}],"gone":["c"],"cursor":9}}}"#
        #expect(try JSONDecoder().decode(SyncAnswer.self, from: Data(answer.utf8)) == SyncAnswer(spaces: [
            space: SyncAnswer.Space(rows: [SyncRow(id: "a", kind: "step", data: ["title": .string("x")])], gone: ["c"], cursor: 9),
        ]))
    }

    @Test func anAnswerSaysWhatTheAccountHasAndOneFromAnOlderServerSaysNothing() throws {
        func account(_ json: String) throws -> SyncAnswer.Account? {
            try JSONDecoder().decode(SyncAnswer.self, from: Data(#"{"spaces":{}\#(json)}"#.utf8)).account
        }
        let json = #""usage":{"requests":12,"input_tokens":30000,"output_tokens":1800}"#
        let usage = SyncAnswer.Account.Usage(requests: 12, inputTokens: 30000, outputTokens: 1800)
        #expect(try account(#","account":{"plan":"pro",\#(json)}"#) == SyncAnswer.Account(plan: "pro", usage: usage))
        #expect(try account(#","account":{"plan":null,\#(json)}"#) == SyncAnswer.Account(plan: nil, usage: usage))
        #expect(try account("") == nil)
    }

    @Test func aCharacterTheServerCannotKeepIsLeftOut() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTask(title: "Zero\u{0}width", to: .myDay)!
        a.setCategories(["in\u{0}side"], task: id)
        try server.exchange(a, a, b)
        #expect(b.state.tasks[id]?.title == "Zerowidth")
        #expect(b.state.tasks[id]?.categories == ["inside"])
        #expect(a.state == b.state)
    }

    @Test func aStoreThatIsNotLinkedRecordsNothing() throws {
        let store = try unlinked()
        store.addTask(title: "Call", to: .myDay)
        #expect(store.ledger == nil)
        #expect(store.syncRequest() == nil)
    }

    @Test func aLocalChangeIsOwedFieldByField() throws {
        let server = FakeServer()
        let store = try device()
        let id = store.addTask(title: "Call", to: .myDay)!
        #expect(store.ledger?.marks[id] == .whole)
        try server.exchange(store, store)
        #expect(store.ledger?.marks.isEmpty == true)

        store.setTitle("Call home", task: id)
        store.setDueDay(november(5), tasks: [id])
        #expect(store.ledger?.marks == [id: .fields(["title", "dueDay"])])
        try server.exchange(store)

        store.setDueDay(nil, tasks: [id])
        #expect(store.syncRequest()?.changes == [SyncChange(op: .patch, id: id, data: ["dueDay": .null])])

        store.deleteTasks([id])
        #expect(store.ledger?.marks == [id: .whole])
        #expect(store.syncRequest()?.changes == [SyncChange(op: .delete, id: id)])
    }

    @Test func twoDevicesMergeFieldByFieldAndTheLaterArrivalWinsAField() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTask(title: "Call", to: .myDay)!
        try server.exchange(a, b)
        #expect(b.state.tasks[id]?.title == "Call")

        a.setTitle("Call home", task: id)
        b.toggleImportant([id])
        try server.exchange(a, b, a)
        #expect(a.state == b.state)
        #expect(a.state.tasks[id]?.title == "Call home")
        #expect(a.state.tasks[id]?.isImportant == true)

        a.setNote("From a", task: id)
        b.setNote("From b", task: id)
        try server.exchange(a, b, a)
        #expect(a.state.tasks[id]?.note == "From b")
        #expect(a.state == b.state)
    }

    @Test func aDeleteWinsOverAnEditAndUndoingItBringsTheRowBack() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTask(title: "Call", to: .myDay)!
        try server.exchange(a, b)

        a.deleteTasks([id])
        b.setTitle("Call home", task: id)
        try server.exchange(a, b)
        #expect(b.state.tasks[id] == nil)
        #expect(b.ledger?.marks.isEmpty == true)

        a.undo()
        try server.exchange(a, b)
        #expect(b.state.tasks[id]?.title == "Call")
        #expect(a.state == b.state)
    }

    @Test func signingInOffersWhatTheServerLacksAndTakesWhatItHas() throws {
        let server = FakeServer()
        let a = try unlinked()
        let mine = a.addTask(title: "Mine", to: .myDay)!
        a.link(inbox: space)
        #expect(a.state.inbox?.id == space)
        #expect(a.state.tasks[mine]?.listID == space)
        try server.exchange(a, a)

        let b = try unlinked()
        let packed = b.addTask(title: "Pack", to: .list(b.createList(title: "Trip")))!
        let loose = b.addTask(title: "Loose", to: .myDay)!
        b.link(inbox: space)
        try server.exchange(b, b, a)
        #expect(a.state == b.state)
        #expect(a.state.lists.values.filter(\.isInbox).map(\.id) == [space])
        #expect(Set(a.state.tasks.keys) == [mine, packed, loose])
        #expect(a.state.tasks[loose]?.listID == space)
    }

    @Test func aDeviceLinkedAgainTakesTheServersWordForWhatItKnows() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let kept = a.addTask(title: "Kept", to: .myDay)!
        let dropped = a.addTask(title: "Dropped", to: .myDay)!
        try server.exchange(a, b)

        b.unlink()
        let offline = b.addTask(title: "Offline", to: .myDay)!
        a.setTitle("Kept, renamed", task: kept)
        a.deleteTasks([dropped])
        try server.exchange(a)

        b.link(inbox: space)
        try server.exchange(b, b, a)
        #expect(b.state.tasks[kept]?.title == "Kept, renamed")
        #expect(b.state.tasks[dropped] == nil)
        #expect(a.state.tasks[offline]?.title == "Offline")
        #expect(a.state == b.state)
    }

    @Test func aTaskAddedToAListDeletedElsewhereGoesToTheInbox() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let list = a.createList(title: "Trip")
        try server.exchange(a, b)

        a.deleteLists([list])
        let late = b.addTask(title: "Pack", to: .list(list))!
        try server.exchange(a, b, b, a)
        #expect(b.state.tasks[late]?.listID == space)
        #expect(a.state == b.state)
    }

    @Test func aStepAddedToATaskDeletedElsewhereGoesWithIt() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTask(title: "Call", to: .myDay)!
        try server.exchange(a, b)

        a.deleteTasks([id])
        let step = b.addStep(title: "Dial", task: id)!
        try server.exchange(a, b, b, a)
        #expect(b.state.steps[step] == nil)
        #expect(a.state == b.state)
        #expect(server.state == a.state)
    }

    @Test func aChangeFromElsewhereForgetsUndoAndOnesOwnEchoDoesNot() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTask(title: "Call", to: .myDay)!
        try server.exchange(a)
        a.undo()
        #expect(a.state.tasks[id] == nil)
        a.redo()
        try server.exchange(a)

        b.addTask(title: "Other", to: .myDay)
        try server.exchange(b, a)
        a.undo()
        #expect(a.state.tasks[id] != nil)
    }

    @Test func whatChangesWhileARequestIsOutIsKeptAndSentNext() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTask(title: "Call", to: .myDay)!
        try server.exchange(a, b)

        b.setNote("From b", task: id)
        try server.exchange(b)
        a.setTitle("First", task: id)
        let request = try #require(a.syncRequest())
        let answer = server.answer(request)
        a.setTitle("Second", task: id)
        a.merge(answer, to: request)
        #expect(a.state.tasks[id]?.title == "Second")
        #expect(a.state.tasks[id]?.note == "From b")
        #expect(a.ledger?.marks == [id: .fields(["title"])])

        try server.exchange(a, b)
        #expect(b.state.tasks[id]?.title == "Second")
    }

    @Test func aRequestOrAnAnswerThatWasLostIsSentAgain() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTask(title: "Call", to: .myDay)!
        _ = a.syncRequest()
        _ = server.answer(try #require(a.syncRequest()))
        #expect(a.ledger?.marks[id] == .whole)
        try server.exchange(a, a, b)
        #expect(a.ledger?.marks.isEmpty == true)
        #expect(b.state.tasks[id]?.title == "Call")
    }

    @Test func aRepeatingTaskCompletedOnTwoDevicesLeavesOneNext() throws {
        let server = FakeServer()
        let (a, b) = (try device(), try device())
        let id = a.addTasks([TaskDraft(title: "Water", dueDay: november(2), recurrence: .daily, steps: ["Fill"])], to: .myDay)[0]
        try server.exchange(a, b)

        a.toggleCompleted([id])
        b.toggleCompleted([id])
        try server.exchange(a, b, a)
        #expect(a.state == b.state)
        #expect(a.state.tasks.count == 2)
        #expect(a.state.steps.count == 2)

        a.toggleCompleted([id])
        a.toggleCompleted([id])
        #expect(a.state.tasks.count == 2)
    }

    @Test func randomHistoriesConverge() throws {
        for seed in 0..<40 {
            var random = Seeded(state: UInt64(seed))
            let server = FakeServer()
            let stores = [try device(), try device(), try device()]
            for _ in 0..<Int.random(in: 20...160, using: &random) {
                let store = stores.randomElement(using: &random)!
                guard Int.random(in: 0..<10, using: &random) >= 7, let request = store.syncRequest() else {
                    act(store, &random)
                    continue
                }
                let fate = Int.random(in: 0..<100, using: &random)
                if fate < 8 { continue }
                let answer = try wire(server.answer(try wire(request)))
                for _ in 0..<Int.random(in: 0...2, using: &random) { act(store, &random) }
                if fate >= 16 { store.merge(answer, to: request) }
            }
            for _ in 0..<6 { try server.exchange(stores[0], stores[1], stores[2]) }

            let truth = server.state
            for store in stores {
                let state = store.state
                let (settled, same) = (store.ledger?.marks.isEmpty == true, state == truth)
                #expect(settled && same, "seed \(seed)")
                #expect(state.lists.values.filter(\.isInbox).map(\.id) == [space], "seed \(seed)")
                #expect(state.tasks.values.allSatisfy { state.lists[$0.listID] != nil }, "seed \(seed)")
                #expect(state.steps.values.allSatisfy { state.tasks[$0.taskID] != nil }, "seed \(seed)")
                #expect(state.lists.values.allSatisfy { $0.groupID.map { state.groups[$0] != nil } ?? true }, "seed \(seed)")
            }
        }
    }
}

@Suite final class SyncPersistenceTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func whatIsOwedAndHowFarItGotSurviveAReopen() throws {
        let path = directory.appendingPathComponent("todo.sqlite").path
        let server = FakeServer()
        let id: ID
        do {
            let store = try device(try Database(path: path))
            try server.exchange(store, store)
            id = store.addTask(title: "Call", to: .myDay)!
            _ = store.syncRequest()
        }
        let reopened = try device(try Database(path: path))
        #expect(reopened.state.inbox?.id == space)
        #expect(reopened.ledger?.marks == [id: .whole])
        #expect(reopened.ledger?.cursors[space] == 1)
        try server.exchange(reopened)
        #expect(reopened.ledger?.cursors[space] == 2)
        #expect(server.state == reopened.state)

        reopened.unlink()
        #expect(try Database(path: path).load().ledger == SyncLedger())
    }
}

@Suite @MainActor struct SyncEngineTests {
    private func engine(_ store: TodoStore, _ server: FakeServer, status: Int = 200) -> SyncEngine {
        let engine = SyncEngine(store: store, server: URL(string: "https://sync.example")!, token: "secret")
        engine.transport = { call in
            #expect(call.url?.absoluteString == "https://sync.example/sync")
            #expect(call.httpMethod == "POST")
            #expect(call.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
            let request = try JSONDecoder().decode(SyncRequest.self, from: call.httpBody ?? Data())
            let body = status == 200 ? try JSONEncoder().encode(server.answer(request)) : Data()
            return (body, HTTPURLResponse(url: call.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        return engine
    }

    @Test func itSyncsUntilNothingIsOwed() async throws {
        let server = FakeServer()
        let a = try unlinked()
        let id = a.addTask(title: "Call", to: .myDay)!
        a.link(inbox: space)
        try await engine(a, server).sync()
        #expect(a.ledger?.marks.isEmpty == true)

        let b = try device()
        try await engine(b, server).sync()
        #expect(b.state.tasks[id]?.title == "Call")
        #expect(a.state == b.state)
    }

    @Test func aRefusalIsToldApartAndNothingOwedIsLost() async throws {
        let store = try device()
        let id = store.addTask(title: "Call", to: .myDay)!
        await #expect(throws: SyncEngine.Failure.unauthorized) {
            try await engine(store, FakeServer(), status: 401).sync()
        }
        await #expect(throws: SyncEngine.Failure.status(503)) {
            try await engine(store, FakeServer(), status: 503).sync()
        }
        #expect(store.ledger?.marks[id] == .whole)
    }

    @Test func itTellsWhatTheLatestAnswerSaidAboutTheAccount() async throws {
        let server = FakeServer()
        let sync = engine(try device(), server)
        try await sync.sync()
        #expect(sync.account == nil)

        server.account = SyncAnswer.Account(plan: "pro", usage: .init(requests: 1, inputTokens: 900, outputTokens: 80))
        try await sync.sync()
        #expect(sync.account == server.account)
    }
}

@Suite(.enabled(if: ProcessInfo.processInfo.environment["QUIPU_SYNC_URL"] != nil)) @MainActor
struct SyncEndToEndTests {
    private let server = URL(string: ProcessInfo.processInfo.environment["QUIPU_SYNC_URL"] ?? "http://127.0.0.1")!
    private let tokens = (ProcessInfo.processInfo.environment["QUIPU_SYNC_TOKENS"] ?? "").split(separator: ",").map(String.init)

    private func space(of token: String) async throws -> ID {
        var call = URLRequest(url: server.appendingPathComponent("sync"))
        call.httpMethod = "POST"
        call.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        call.httpBody = Data("{}".utf8)
        let (data, _) = try await URLSession.shared.data(for: call)
        return try #require(try JSONDecoder().decode(SyncAnswer.self, from: data).spaces.keys.first)
    }

    @Test func twoDevicesOfOnePersonConvergeAndAnotherPersonSeesNoneOfIt() async throws {
        try #require(tokens.count == 3)
        let (ada, bob) = (try await space(of: tokens[0]), try await space(of: tokens[2]))
        #expect(ada != bob)
        let stores = try [ada, ada, bob].map { inbox -> TodoStore in
            let store = try unlinked()
            store.link(inbox: inbox)
            return store
        }
        let engines = zip(stores, tokens).map { SyncEngine(store: $0, server: server, token: $1) }

        let odd = stores[0].keepRecap("Zero\u{0}width")
        var random = Seeded(state: 1)
        for _ in 0..<200 {
            let index = Int.random(in: 0..<3, using: &random)
            if Int.random(in: 0..<10, using: &random) < 7 {
                act(stores[index], &random)
            } else {
                try await engines[index].sync()
            }
        }
        for _ in 0..<3 {
            for engine in engines { try await engine.sync() }
        }

        #expect(stores[0].state == stores[1].state)
        #expect(stores[1].state.keptRecaps[odd]?.content == "Zerowidth")
        #expect(stores.allSatisfy { $0.ledger?.marks.isEmpty == true })
        #expect(stores[0].state.tasks.count > 3)
        #expect(stores[0].state.inbox?.id == ada)
        #expect(stores[2].state.inbox?.id == bob)
        #expect(Set(stores[2].state.rowIDs).isDisjoint(with: stores[0].state.rowIDs))
    }

    @Test func theAnswerSaysWhatTheAccountHas() async throws {
        try #require(!tokens.isEmpty)
        let store = try unlinked()
        store.link(inbox: try await space(of: tokens[0]))
        let engine = SyncEngine(store: store, server: server, token: tokens[0])
        try await engine.sync()
        #expect(engine.account == SyncAnswer.Account(plan: nil, usage: .init(requests: 0, inputTokens: 0, outputTokens: 0)))
    }
}
