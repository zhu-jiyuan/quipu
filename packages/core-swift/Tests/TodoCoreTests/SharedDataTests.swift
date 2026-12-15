import Foundation
import Testing
@testable import TodoCore

@Suite final class SharedDatabaseTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let space = "5b1a0000-0000-4000-8000-0000000000aa"

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private var path: String { directory.appendingPathComponent("todo.sqlite").path }

    private func open() throws -> TodoStore { try TodoStore(database: Database(path: path)) }

    @Test func whatAnotherProgramWroteShowsOnRefresh() throws {
        let (app, cli) = (try open(), try open())
        let id = cli.addTask(title: "From the command line", to: .myDay)!
        #expect(app.state.tasks[id] == nil)
        app.refreshIfChangedElsewhere()
        #expect(app.state.tasks[id]?.title == "From the command line")
        #expect(app.state == cli.state)
    }

    @Test func itsOwnWritesAreNotTakenForAnotherProgramsAndKeepTheirUndo() throws {
        let app = try open()
        let id = app.addTask(title: "Mine", to: .myDay)!
        app.refreshIfChangedElsewhere()
        app.undo()
        #expect(app.state.tasks[id] == nil)
    }

    @Test func aChangeMadeOnDataThatChangedElsewhereIsMadeOnTopOfIt() throws {
        let (app, cli) = (try open(), try open())
        let id = app.addTask(title: "Call", to: .myDay)!
        cli.refreshIfChangedElsewhere()
        app.toggleImportant([id])
        cli.setTitle("Call home", task: id)
        #expect(cli.state.tasks[id]?.isImportant == true)
        app.refreshIfChangedElsewhere()
        #expect(app.state.tasks[id]?.title == "Call home")
        #expect(app.state.tasks[id]?.isImportant == true)
        #expect(try Database(path: path).load().state == app.state)
    }

    @Test func undoAfterAnotherProgramWroteUndoesNothing() throws {
        let (app, cli) = (try open(), try open())
        let mine = app.addTask(title: "Mine", to: .myDay)!
        let theirs = cli.addTask(title: "Theirs", to: .myDay)!
        app.undo()
        #expect(app.state.tasks[mine] != nil)
        #expect(app.state.tasks[theirs] != nil)
        #expect(app.state == cli.state)
    }

    @Test func aCopyLinkedToTheSameAccountRecordsWhatItOwesForTheOneThatSyncs() throws {
        let app = try open()
        app.link(inbox: space)
        let cli = try open()
        cli.link(inbox: space)
        let id = cli.addTask(title: "From the command line", to: .myDay)!
        app.refreshIfChangedElsewhere()
        #expect(app.ledger?.marks[id] == .whole)
        #expect(app.syncRequest()?.changes.contains { $0.op == .put && $0.id == id } == true)
    }

    @Test func twoProgramsWritingAtOnceBothLand() throws {
        let stores = [try open(), try open()]
        DispatchQueue.concurrentPerform(iterations: 2) { index in
            for n in 0..<40 { stores[index].addTask(title: "\(index)-\(n)", to: .myDay) }
        }
        #expect(stores.allSatisfy { $0.lastError == nil })
        #expect(try Database(path: path).load().state.tasks.count == 80)
    }
}

@Suite struct AccountTests {
    @Test func theSessionIsKeptForItsOwnerOnlyAndReadBack() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let account = Account(login: "ada", space: "5b1a0000-0000-4000-8000-0000000000aa", token: "secret")
        let file = Account.file(in: directory)

        #expect(Account(file: file) == nil)
        #expect(account.write(to: file))
        #expect(Account(file: file) == account)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    }
}
