import Foundation

public final class SyncEngine {
    public enum Failure: Error, Equatable {
        case unauthorized
        case status(Int)
    }

    public var transport: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    public private(set) var account: SyncAnswer.Account?
    private let store: TodoStore
    private let server: URL
    private let token: String
    private var isRunning = false

    public init(store: TodoStore, server: URL, token: String) {
        self.store = store
        self.server = server
        self.token = token
    }

    @MainActor public func sync() async throws {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        repeat {
            guard let request = store.syncRequest() else { return }
            var call = URLRequest(url: server.appendingPathComponent("sync"), timeoutInterval: 30)
            call.httpMethod = "POST"
            call.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            call.setValue("application/json", forHTTPHeaderField: "Content-Type")
            call.httpBody = try JSONEncoder().encode(request)
            let (data, response) = try await transport(call)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw status == 401 ? Failure.unauthorized : Failure.status(status) }
            let answer = try JSONDecoder().decode(SyncAnswer.self, from: data)
            account = answer.account
            store.merge(answer, to: request)
        } while store.ledger?.pending.isEmpty == false
    }
}
