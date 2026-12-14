import Foundation

public struct SyncRow: Equatable, Codable, Sendable {
    public var id: ID
    public var kind: String
    public var data: [String: JSONValue]

    public init(id: ID, kind: String, data: [String: JSONValue]) {
        self.id = id
        self.kind = kind
        self.data = data
    }
}

protocol SyncTable {
    var kind: String { get }
    func ids(in state: TodoState) -> [ID]
    func row(_ id: ID, in state: TodoState) -> SyncRow?
    func put(_ row: SyncRow, in state: inout TodoState)
    func remove(_ id: ID, from state: inout TodoState)
    func changes(from old: TodoState, to new: TodoState) -> (changed: [ID], removed: [ID])
}

private struct Table<Row: Codable & Equatable>: SyncTable {
    let kind: String
    let path: WritableKeyPath<TodoState, [ID: Row]>

    func ids(in state: TodoState) -> [ID] { Array(state[keyPath: path].keys) }

    func row(_ id: ID, in state: TodoState) -> SyncRow? {
        guard let value = state[keyPath: path][id] else { return nil }
        var data = try! JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(value))
        data["id"] = nil
        return SyncRow(id: id, kind: kind, data: data.mapValues(\.storable))
    }

    func put(_ row: SyncRow, in state: inout TodoState) {
        var data = row.data
        data["id"] = .string(row.id)
        guard let value = try? JSONDecoder().decode(Row.self, from: JSONEncoder().encode(data)) else { return }
        state[keyPath: path][row.id] = value
    }

    func remove(_ id: ID, from state: inout TodoState) { state[keyPath: path][id] = nil }

    func changes(from old: TodoState, to new: TodoState) -> (changed: [ID], removed: [ID]) {
        let (before, after) = (old[keyPath: path], new[keyPath: path])
        return (after.filter { before[$0.key] != $0.value }.map(\.key), before.keys.filter { after[$0] == nil })
    }
}

extension TodoState {
    static let syncTables: [SyncTable] = [
        Table(kind: "group", path: \.groups), Table(kind: "list", path: \.lists), Table(kind: "task", path: \.tasks),
        Table(kind: "step", path: \.steps), Table(kind: "recap", path: \.keptRecaps),
    ]

    var rowIDs: [ID] { Self.syncTables.flatMap { $0.ids(in: self) } }

    func row(_ id: ID) -> SyncRow? {
        for table in Self.syncTables {
            if let row = table.row(id, in: self) { return row }
        }
        return nil
    }

    mutating func put(_ row: SyncRow) {
        Self.syncTables.first { $0.kind == row.kind }?.put(row, in: &self)
    }

    mutating func removeRow(_ id: ID) {
        for table in Self.syncTables { table.remove(id, from: &self) }
    }

    mutating func dropDanglingReferences() {
        for list in lists.values where list.groupID.map({ groups[$0] == nil }) ?? false {
            lists[list.id]?.groupID = nil
        }
        if let inbox {
            for task in tasks.values where lists[task.listID] == nil { tasks[task.id]?.listID = inbox.id }
        }
        for step in steps.values where tasks[step.taskID] == nil { steps[step.id] = nil }
        for file in attachments.values where tasks[file.taskID] == nil { attachments[file.id] = nil }
    }
}
