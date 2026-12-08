import Foundation
import SQLite3

public struct DatabaseError: Error, CustomStringConvertible {
    public let description: String
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thin SQLite layer: load the whole document, and apply a diff between two documents in one transaction.
public final class Database {
    private var handle: OpaquePointer?

    /// Bump when `migrations` grows. `PRAGMA user_version` records what has been applied.
    private static let migrations: [String] = [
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
    ]

    public init(path: String) throws {
        guard sqlite3_open(path, &handle) == SQLITE_OK else {
            throw DatabaseError(description: "Cannot open database at \(path)")
        }
        try exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA foreign_keys=ON;")
        try migrate()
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

    // MARK: Statements

    private struct Row {
        let statement: OpaquePointer
        func string(_ i: Int32) -> String { String(cString: sqlite3_column_text(statement, i)) }
        func optionalString(_ i: Int32) -> String? {
            sqlite3_column_type(statement, i) == SQLITE_NULL ? nil : string(i)
        }
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(statement, i)) }
        func bool(_ i: Int32) -> Bool { sqlite3_column_int64(statement, i) != 0 }
        func double(_ i: Int32) -> Double { sqlite3_column_double(statement, i) }
        // Reference-date seconds are what Date stores, so the value round-trips exactly.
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

    // MARK: Load

    public func load() throws -> TodoState {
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
                   show_completed, created_at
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
                createdAt: r.date(10)
            )
            state.lists[list.id] = list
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

    // MARK: Save

    /// Writes only what changed. Parents are upserted before children and children removed before
    /// parents, so foreign keys hold at every statement and ON DELETE CASCADE never fires unexpectedly.
    public func apply(from old: TodoState, to new: TodoState) throws {
        try transaction {
            try upsertChanged(old.groups, new.groups, upsert)
            try upsertChanged(old.lists, new.lists, upsert)
            try upsertChanged(old.tasks, new.tasks, upsert)
            try upsertChanged(old.steps, new.steps, upsert)
            try upsertChanged(old.attachments, new.attachments, upsert)
            try deleteRemoved(old.attachments, new.attachments, "attachments")
            try deleteRemoved(old.steps, new.steps, "steps")
            try deleteRemoved(old.tasks, new.tasks, "tasks")
            try deleteRemoved(old.lists, new.lists, "lists")
            try deleteRemoved(old.groups, new.groups, "list_groups")
        }
    }

    private func upsertChanged<T: Equatable>(_ old: [ID: T], _ new: [ID: T], _ write: (T) throws -> Void) throws {
        for (id, value) in new where old[id] != value { try write(value) }
    }

    private func deleteRemoved<T>(_ old: [ID: T], _ new: [ID: T], _ table: String) throws {
        for id in old.keys where new[id] == nil {
            try run("DELETE FROM \(table) WHERE id = ?", [.text(id)])
        }
    }

    // ON CONFLICT DO UPDATE rather than INSERT OR REPLACE for rows with children: REPLACE deletes the
    // old row first, which would cascade to the row's tasks or steps, or take a group's lists out of it.
    private func upsert(_ g: ListGroup) throws {
        try run(
            """
            INSERT INTO list_groups (id, name, position, is_expanded, color, icon) VALUES (?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET
                name=excluded.name, position=excluded.position, is_expanded=excluded.is_expanded,
                color=excluded.color, icon=excluded.icon
            """,
            [.text(g.id), .text(g.name), .real(g.position), .bool(g.isExpanded), .text(g.color.rawValue), .text(g.icon.rawValue)]
        )
    }

    private func upsert(_ l: TaskList) throws {
        try run(
            """
            INSERT INTO lists (id, title, group_id, position, is_inbox, sticker_shape, sticker_color, sort_type,
                               sort_ascending, show_completed, created_at)
            VALUES (?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET
                title=excluded.title, group_id=excluded.group_id, position=excluded.position,
                is_inbox=excluded.is_inbox, sticker_shape=excluded.sticker_shape,
                sticker_color=excluded.sticker_color, sort_type=excluded.sort_type,
                sort_ascending=excluded.sort_ascending, show_completed=excluded.show_completed
            """,
            [
                .text(l.id), .text(l.title), .text(l.groupID), .real(l.position), .bool(l.isInbox),
                .text(l.sticker.shape.rawValue), .text(l.sticker.color.rawValue),
                .text(l.sort.type.rawValue), .bool(l.sort.ascending), .bool(l.showCompleted), .date(l.createdAt),
            ]
        )
    }

    private func upsert(_ t: TodoTask) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let recurrence = try t.recurrence.map { String(decoding: try encoder.encode($0), as: UTF8.self) }
        let categories = String(decoding: try encoder.encode(t.categories), as: UTF8.self)
        try run(
            """
            INSERT INTO tasks (id, list_id, title, note, is_important, completed_at, due_day, reminder_at, recurrence,
                               committed_day, committed_order, postponed_day, categories, position, created_at)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET
                list_id=excluded.list_id, title=excluded.title, note=excluded.note, is_important=excluded.is_important,
                completed_at=excluded.completed_at, due_day=excluded.due_day, reminder_at=excluded.reminder_at,
                recurrence=excluded.recurrence, committed_day=excluded.committed_day,
                committed_order=excluded.committed_order, postponed_day=excluded.postponed_day,
                categories=excluded.categories, position=excluded.position
            """,
            [
                .text(t.id), .text(t.listID), .text(t.title), .text(t.note), .bool(t.isImportant), .date(t.completedAt),
                .day(t.dueDay), .date(t.reminderAt), .text(recurrence), .day(t.committedDay), .real(t.committedOrder),
                .day(t.postponedDay), .text(categories), .real(t.position), .date(t.createdAt),
            ]
        )
    }

    private func upsert(_ s: TaskStep) throws {
        try run(
            "INSERT OR REPLACE INTO steps (id, task_id, title, is_completed, position) VALUES (?,?,?,?,?)",
            [.text(s.id), .text(s.taskID), .text(s.title), .bool(s.isCompleted), .real(s.position)]
        )
    }

    private func upsert(_ a: Attachment) throws {
        try run(
            "INSERT OR REPLACE INTO attachments (id, task_id, name, size, added_at) VALUES (?,?,?,?,?)",
            [.text(a.id), .text(a.taskID), .text(a.name), .int(a.size), .date(a.addedAt)]
        )
    }
}
