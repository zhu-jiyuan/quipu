import Foundation
import SQLite3

public struct DatabaseError: Error, CustomStringConvertible {
    public let description: String
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class Database {
    private var handle: OpaquePointer?
    // SQLite changes a connection's data_version only for what other connections commit.
    private var seenVersion = 0

    static let migrations: [String] = [
        """
        CREATE TABLE list_groups (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            position REAL NOT NULL,
            is_expanded INTEGER NOT NULL
        );
        CREATE TABLE lists (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            group_id TEXT REFERENCES list_groups(id) ON DELETE SET NULL,
            position REAL NOT NULL,
            is_inbox INTEGER NOT NULL,
            theme TEXT NOT NULL,
            sort_type TEXT NOT NULL,
            sort_ascending INTEGER NOT NULL,
            show_completed INTEGER NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE TABLE tasks (
            id TEXT PRIMARY KEY,
            list_id TEXT NOT NULL REFERENCES lists(id) ON DELETE CASCADE,
            title TEXT NOT NULL,
            note TEXT NOT NULL,
            is_important INTEGER NOT NULL,
            completed_at REAL,
            due_day TEXT,
            reminder_at REAL,
            recurrence TEXT,
            committed_day TEXT,
            committed_order REAL NOT NULL,
            postponed_day TEXT,
            categories TEXT NOT NULL,
            position REAL NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE INDEX tasks_list ON tasks(list_id);
        CREATE TABLE steps (
            id TEXT PRIMARY KEY,
            task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
            title TEXT NOT NULL,
            is_completed INTEGER NOT NULL,
            position REAL NOT NULL
        );
        CREATE INDEX steps_task ON steps(task_id);
        CREATE TABLE attachments (
            id TEXT PRIMARY KEY,
            task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
            name TEXT NOT NULL,
            size INTEGER NOT NULL,
            added_at REAL NOT NULL
        );
        CREATE INDEX attachments_task ON attachments(task_id);
        """,
        """
        ALTER TABLE lists ADD COLUMN sticker_shape TEXT NOT NULL DEFAULT 'circle';
        ALTER TABLE lists ADD COLUMN sticker_color TEXT NOT NULL DEFAULT 'blue';
        ALTER TABLE lists DROP COLUMN theme;
        UPDATE lists SET sticker_shape = 'square' WHERE is_inbox = 1;
        """,
        """
        ALTER TABLE list_groups ADD COLUMN color TEXT NOT NULL DEFAULT 'blue';
        ALTER TABLE list_groups ADD COLUMN icon TEXT NOT NULL DEFAULT 'folder';
        """,
        """
        ALTER TABLE lists ADD COLUMN archived_at REAL;
        CREATE TABLE kept_recaps (
            id TEXT PRIMARY KEY,
            kept_at REAL NOT NULL,
            content TEXT NOT NULL
        );
        """,
        """
        CREATE TABLE sync_marks (id TEXT PRIMARY KEY, fields TEXT);
        CREATE TABLE sync_cursors (id TEXT PRIMARY KEY, seq INTEGER NOT NULL);
        """,
    ]

    public init(path: String) throws {
        guard sqlite3_open(path, &handle) == SQLITE_OK else {
            throw DatabaseError(description: "Cannot open database at \(path)")
        }
        sqlite3_busy_timeout(handle, 5000)
        try exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA foreign_keys=ON;")
        try migrate()
        seenVersion = try dataVersion()
    }

    var isChangedElsewhere: Bool {
        (try? dataVersion()).map { $0 != seenVersion } ?? false
    }

    private func dataVersion() throws -> Int {
        var version = 0
        try query("PRAGMA data_version") { version = $0.int(0) }
        return version
    }

    deinit { sqlite3_close(handle) }

    private var lastError: String { String(cString: sqlite3_errmsg(handle)) }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw DatabaseError(description: "\(lastError) in: \(sql.prefix(120))")
        }
    }

    private func migrate() throws {
        var version = 0
        try query("PRAGMA user_version") { version = $0.int(0) }
        guard version <= Self.migrations.count else {
            throw DatabaseError(description: "Database version \(version) is newer than this app supports")
        }
        for index in version..<Self.migrations.count {
            try transaction {
                try exec(Self.migrations[index])
                try exec("PRAGMA user_version = \(index + 1)")
            }
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            try body()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    private struct Row {
        let statement: OpaquePointer
        func string(_ i: Int32) -> String { String(cString: sqlite3_column_text(statement, i)) }
        func optionalString(_ i: Int32) -> String? {
            sqlite3_column_type(statement, i) == SQLITE_NULL ? nil : string(i)
        }
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(statement, i)) }
        func bool(_ i: Int32) -> Bool { sqlite3_column_int64(statement, i) != 0 }
        func double(_ i: Int32) -> Double { sqlite3_column_double(statement, i) }
        func date(_ i: Int32) -> Date { Date(timeIntervalSinceReferenceDate: double(i)) }
        func optionalDate(_ i: Int32) -> Date? {
            sqlite3_column_type(statement, i) == SQLITE_NULL ? nil : date(i)
        }
        func day(_ i: Int32) -> Day? { optionalString(i).flatMap(Day.init(string:)) }
    }

    private enum Value {
        case text(String?)
        case real(Double?)
        case int(Int64)

        static func bool(_ value: Bool) -> Value { .int(value ? 1 : 0) }
        static func date(_ value: Date?) -> Value { .real(value?.timeIntervalSinceReferenceDate) }
        static func day(_ value: Day?) -> Value { .text(value?.description) }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw DatabaseError(description: "\(lastError) in: \(sql)")
        }
        return statement
    }

    private func query(_ sql: String, _ each: (Row) throws -> Void) throws {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try each(Row(statement: statement))
            case SQLITE_DONE: return
            default: throw DatabaseError(description: "\(lastError) in: \(sql)")
            }
        }
    }

    private func run(_ sql: String, _ values: [Value]) throws {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .text(let text?): sqlite3_bind_text(statement, index, text, -1, SQLITE_TRANSIENT)
            case .real(let real?): sqlite3_bind_double(statement, index, real)
            case .int(let int): sqlite3_bind_int64(statement, index, int)
            case .text(nil), .real(nil): sqlite3_bind_null(statement, index)
            }
        }
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw DatabaseError(description: "\(lastError) in: \(sql)")
        }
    }

    public typealias Snapshot = (state: TodoState, ledger: SyncLedger)
    typealias Change = (from: TodoState, to: TodoState, ledger: (from: SyncLedger?, to: SyncLedger?))

    public func load() throws -> Snapshot {
        try exec("BEGIN")
        defer { try? exec("COMMIT") }
        return try loadSnapshot()
    }

    private func loadSnapshot() throws -> Snapshot {
        let version = try dataVersion()
        let loaded = (try loadState(), try loadLedger())
        seenVersion = version
        return loaded
    }

    // The plan is made while this connection holds the write lock: if another one committed since the last
    // load, the plan is given what is there now, and nothing can commit in between.
    func write(_ plan: (_ latest: Snapshot?) -> Change?) throws {
        try transaction {
            let latest = try dataVersion() == seenVersion ? nil : try loadSnapshot()
            guard let change = plan(latest) else { return }
            try apply(from: change.from, to: change.to, ledger: change.ledger)
        }
    }

    private func loadState() throws -> TodoState {
        var state = TodoState()
        try query("SELECT id, name, position, is_expanded, color, icon FROM list_groups") { r in
            let group = ListGroup(
                id: r.string(0), name: r.string(1), position: r.double(2), isExpanded: r.bool(3),
                color: Sticker.Color(rawValue: r.string(4)) ?? .blue, icon: ListGroup.Icon(rawValue: r.string(5)) ?? .folder
            )
            state.groups[group.id] = group
        }
        try query("""
            SELECT id, title, group_id, position, is_inbox, sticker_shape, sticker_color, sort_type, sort_ascending,
                   show_completed, created_at, archived_at
            FROM lists
            """) { r in
            let list = TaskList(
                id: r.string(0),
                title: r.string(1),
                groupID: r.optionalString(2),
                position: r.double(3),
                isInbox: r.bool(4),
                sticker: Sticker(
                    Sticker.Shape(rawValue: r.string(5)) ?? .circle,
                    Sticker.Color(rawValue: r.string(6)) ?? .blue
                ),
                sort: SortOrder(type: SortType(rawValue: r.string(7)) ?? .manual, ascending: r.bool(8)),
                showCompleted: r.bool(9),
                createdAt: r.date(10),
                archivedAt: r.optionalDate(11)
            )
            state.lists[list.id] = list
        }
        try query("SELECT id, kept_at, content FROM kept_recaps") { r in
            let kept = KeptRecap(id: r.string(0), keptAt: r.date(1), content: r.string(2))
            state.keptRecaps[kept.id] = kept
        }
        let decoder = JSONDecoder()
        try query("""
            SELECT id, list_id, title, note, is_important, completed_at, due_day, reminder_at, recurrence,
                   committed_day, committed_order, postponed_day, categories, position, created_at
            FROM tasks
            """) { r in
            let task = TodoTask(
                id: r.string(0),
                listID: r.string(1),
                title: r.string(2),
                note: r.string(3),
                isImportant: r.bool(4),
                completedAt: r.optionalDate(5),
                dueDay: r.day(6),
                reminderAt: r.optionalDate(7),
                recurrence: try r.optionalString(8).map { try decoder.decode(Recurrence.self, from: Data($0.utf8)) },
                committedDay: r.day(9),
                committedOrder: r.double(10),
                postponedDay: r.day(11),
                categories: try decoder.decode([String].self, from: Data(r.string(12).utf8)),
                position: r.double(13),
                createdAt: r.date(14)
            )
            state.tasks[task.id] = task
        }
        try query("SELECT id, task_id, title, is_completed, position FROM steps") { r in
            let step = TaskStep(id: r.string(0), taskID: r.string(1), title: r.string(2), isCompleted: r.bool(3), position: r.double(4))
            state.steps[step.id] = step
        }
        try query("SELECT id, task_id, name, size, added_at FROM attachments") { r in
            let attachment = Attachment(id: r.string(0), taskID: r.string(1), name: r.string(2), size: Int64(r.int(3)), addedAt: r.date(4))
            state.attachments[attachment.id] = attachment
        }
        return state
    }

    private func loadLedger() throws -> SyncLedger {
        var marks: [ID: SyncMark] = [:]
        var cursors: [ID: Int] = [:]
        let decoder = JSONDecoder()
        try query("SELECT id, fields FROM sync_marks") { r in
            marks[r.string(0)] = try r.optionalString(1)
                .map { .fields(Set(try decoder.decode([String].self, from: Data($0.utf8)))) } ?? .whole
        }
        try query("SELECT id, seq FROM sync_cursors") { r in cursors[r.string(0)] = r.int(1) }
        return SyncLedger(pending: marks, cursors: cursors)
    }

    private func apply(from old: TodoState, to new: TodoState, ledger: (from: SyncLedger?, to: SyncLedger?)) throws {
        try keep(ledger.from?.marks ?? [:], ledger.to?.marks ?? [:], in: "sync_marks", as: "fields") { mark in
            guard case .fields(let names) = mark else { return .text(nil) }
            return .text(String(decoding: try JSONEncoder().encode(names.sorted()), as: UTF8.self))
        }
        try keep(ledger.from?.cursors ?? [:], ledger.to?.cursors ?? [:], in: "sync_cursors", as: "seq") {
            .int(Int64($0))
        }
        try upsertChanged(old.groups, new.groups, upsert)
        try upsertChanged(old.lists, new.lists, upsert)
        try upsertChanged(old.tasks, new.tasks, upsert)
        try upsertChanged(old.steps, new.steps, upsert)
        try upsertChanged(old.attachments, new.attachments, upsert)
        try upsertChanged(old.keptRecaps, new.keptRecaps, upsert)
        try deleteRemoved(old.keptRecaps, new.keptRecaps, "kept_recaps")
        try deleteRemoved(old.attachments, new.attachments, "attachments")
        try deleteRemoved(old.steps, new.steps, "steps")
        try deleteRemoved(old.tasks, new.tasks, "tasks")
        try deleteRemoved(old.lists, new.lists, "lists")
        try deleteRemoved(old.groups, new.groups, "list_groups")
    }

    private func upsertChanged<T: Equatable>(_ old: [ID: T], _ new: [ID: T], _ write: (T) throws -> Void) throws {
        for (id, value) in new where old[id] != value { try write(value) }
    }

    private func deleteRemoved<T>(_ old: [ID: T], _ new: [ID: T], _ table: String) throws {
        for id in old.keys where new[id] == nil {
            try run("DELETE FROM \(table) WHERE id = ?", [.text(id)])
        }
    }

    private func keep<T: Equatable>(
        _ old: [ID: T], _ new: [ID: T], in table: String, as column: String, _ value: (T) throws -> Value
    ) throws {
        for (id, item) in new where old[id] != item { try upsert(table, ["id": .text(id), column: try value(item)]) }
        try deleteRemoved(old, new, table)
    }

    private func upsert(_ table: String, _ row: KeyValuePairs<String, Value>) throws {
        let columns = row.map(\.key)
        try run(
            """
            INSERT INTO \(table) (\(columns.joined(separator: ", "))) VALUES (\(columns.map { _ in "?" }.joined(separator: ",")))
            ON CONFLICT(id) DO UPDATE SET \(columns.dropFirst().map { "\($0)=excluded.\($0)" }.joined(separator: ", "))
            """,
            row.map(\.value)
        )
    }

    private func upsert(_ g: ListGroup) throws {
        try upsert("list_groups", [
            "id": .text(g.id), "name": .text(g.name), "position": .real(g.position), "is_expanded": .bool(g.isExpanded),
            "color": .text(g.color.rawValue), "icon": .text(g.icon.rawValue),
        ])
    }

    private func upsert(_ l: TaskList) throws {
        try upsert("lists", [
            "id": .text(l.id), "title": .text(l.title), "group_id": .text(l.groupID), "position": .real(l.position),
            "is_inbox": .bool(l.isInbox), "sticker_shape": .text(l.sticker.shape.rawValue),
            "sticker_color": .text(l.sticker.color.rawValue), "sort_type": .text(l.sort.type.rawValue),
            "sort_ascending": .bool(l.sort.ascending), "show_completed": .bool(l.showCompleted),
            "created_at": .date(l.createdAt), "archived_at": .date(l.archivedAt),
        ])
    }

    private func upsert(_ k: KeptRecap) throws {
        try upsert("kept_recaps", ["id": .text(k.id), "kept_at": .date(k.keptAt), "content": .text(k.content)])
    }

    private func upsert(_ t: TodoTask) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let recurrence = try t.recurrence.map { String(decoding: try encoder.encode($0), as: UTF8.self) }
        let categories = String(decoding: try encoder.encode(t.categories), as: UTF8.self)
        try upsert("tasks", [
            "id": .text(t.id), "list_id": .text(t.listID), "title": .text(t.title), "note": .text(t.note),
            "is_important": .bool(t.isImportant), "completed_at": .date(t.completedAt), "due_day": .day(t.dueDay),
            "reminder_at": .date(t.reminderAt), "recurrence": .text(recurrence), "committed_day": .day(t.committedDay),
            "committed_order": .real(t.committedOrder), "postponed_day": .day(t.postponedDay),
            "categories": .text(categories), "position": .real(t.position), "created_at": .date(t.createdAt),
        ])
    }

    private func upsert(_ s: TaskStep) throws {
        try upsert("steps", [
            "id": .text(s.id), "task_id": .text(s.taskID), "title": .text(s.title), "is_completed": .bool(s.isCompleted),
            "position": .real(s.position),
        ])
    }

    private func upsert(_ a: Attachment) throws {
        try upsert("attachments", [
            "id": .text(a.id), "task_id": .text(a.taskID), "name": .text(a.name), "size": .int(a.size),
            "added_at": .date(a.addedAt),
        ])
    }
}
