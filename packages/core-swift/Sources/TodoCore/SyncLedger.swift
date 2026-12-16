import Foundation

public enum SyncMark: Equatable, Sendable {
    case whole
    case fields(Set<String>)

    func adding(_ other: SyncMark) -> SyncMark {
        guard case .fields(let mine) = self, case .fields(let theirs) = other else { return .whole }
        return .fields(mine.union(theirs))
    }
}

public struct SyncChange: Equatable, Codable, Sendable {
    public enum Op: String, Codable, Sendable {
        case put, patch, delete
    }

    public var op: Op
    public var id: ID
    public var kind: String?
    public var data: [String: JSONValue]?
}

public struct SyncRequest: Equatable, Codable, Sendable {
    public var cursors: [ID: Int]
    public var changes: [SyncChange]
}

public struct SyncAnswer: Equatable, Codable, Sendable {
    public struct Space: Equatable, Codable, Sendable {
        public var rows: [SyncRow]
        public var gone: [ID]
        public var cursor: Int
    }

    public struct Account: Equatable, Codable, Sendable {
        public struct Usage: Equatable, Codable, Sendable {
            public var requests: Int
            public var inputTokens: Int
            public var outputTokens: Int

            enum CodingKeys: String, CodingKey {
                case requests, inputTokens = "input_tokens", outputTokens = "output_tokens"
            }
        }

        public var plan: String?
        public var usage: Usage
    }

    public var spaces: [ID: Space]
    public var account: Account?
}

public struct SyncLedger: Equatable, Sendable {
    public private(set) var pending: [ID: SyncMark]
    public private(set) var cursors: [ID: Int]
    private var flying: [ID: SyncMark] = [:]

    init(pending: [ID: SyncMark] = [:], cursors: [ID: Int] = [:]) {
        self.pending = pending
        self.cursors = cursors
    }

    public var marks: [ID: SyncMark] { pending.merging(flying) { $0.adding($1) } }

    private mutating func mark(_ id: ID, _ mark: SyncMark) {
        pending[id] = pending[id]?.adding(mark) ?? mark
    }

    mutating func record(from old: TodoState, to new: TodoState) {
        for table in TodoState.syncTables {
            let (changed, removed) = table.changes(from: old, to: new)
            for id in removed { mark(id, .whole) }
            for id in changed {
                guard let before = table.row(id, in: old)?.data, let after = table.row(id, in: new)?.data else {
                    mark(id, .whole)
                    continue
                }
                let fields = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
                if !fields.isEmpty { mark(id, .fields(fields)) }
            }
        }
    }

    mutating func request(for state: TodoState) -> SyncRequest {
        flying = marks
        pending = [:]
        let changes = flying.sorted { $0.key < $1.key }.map { id, mark -> SyncChange in
            guard let row = state.row(id) else { return SyncChange(op: .delete, id: id) }
            guard case .fields(let fields) = mark else {
                return SyncChange(op: .put, id: id, kind: row.kind, data: row.data)
            }
            let values = fields.map { ($0, row.data[$0] ?? .null) }
            return SyncChange(op: .patch, id: id, data: Dictionary(uniqueKeysWithValues: values))
        }
        return SyncRequest(cursors: cursors, changes: changes)
    }

    mutating func merge(_ answer: SyncAnswer, to request: SyncRequest, into state: inout TodoState) {
        flying = [:]
        var known: Set<ID> = []
        for (space, part) in answer.spaces.sorted(by: { $0.key < $1.key }) {
            for id in part.gone {
                known.insert(id)
                guard pending[id] != .whole else { continue }
                state.removeRow(id)
                pending[id] = nil
            }
            for var row in part.rows {
                known.insert(row.id)
                if case .fields(let fields) = pending[row.id] {
                    guard let mine = state.row(row.id) else {
                        pending[row.id] = nil
                        state.put(row)
                        continue
                    }
                    for field in fields { row.data[field] = mine.data[field] }
                } else if pending[row.id] != nil {
                    continue
                }
                state.put(row)
            }
            cursors[space] = part.cursor
        }
        if request.cursors.isEmpty {
            for id in state.rowIDs where !known.contains(id) && pending[id] == nil { pending[id] = .whole }
        }
        let merged = state
        state.dropDanglingReferences()
        record(from: merged, to: state)
    }
}
