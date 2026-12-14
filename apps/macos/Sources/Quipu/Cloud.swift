import AppKit
import Observation
import TodoCore

@Observable
final class Cloud {
    struct Account: Codable, Equatable {
        var login: String
        var space: ID
        var token: String
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static var configuredServer: URL? {
        let address = Bundle.main.object(forInfoDictionaryKey: "QuipuSyncServer") as? String
            ?? ProcessInfo.processInfo.environment["QUIPU_SYNC_SERVER"]
        return address.flatMap(URL.init(string:))
    }

    let server: URL
    private(set) var account: Account?
    private(set) var isSigningIn = false
    private(set) var failure: String?
    private(set) var syncedAt: Date?
    @ObservationIgnored private let store: TodoStore
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let transport: (URLRequest) async throws -> (Data, URLResponse)
    @ObservationIgnored private let browse: (URL) -> Void
    @ObservationIgnored private let show: () -> Void
    @ObservationIgnored private var engine: SyncEngine?
    @ObservationIgnored private var signingIn: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var restUntil = Date.distantPast
    @ObservationIgnored private var pullAt = Date.distantPast

    init(
        server: URL, store: TodoStore, file: URL, transport: @escaping (URLRequest) async throws -> (Data, URLResponse),
        browse: @escaping (URL) -> Void, show: @escaping () -> Void
    ) {
        self.server = server
        self.store = store
        self.file = file
        self.transport = transport
        self.browse = browse
        self.show = show
        if let account = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Account.self, from: $0) }) {
            start(account)
        }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.syncIfDue() }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.pullAt = .distantPast
        }
    }

    func signIn() {
        guard account == nil, signingIn == nil else { return }
        failure = nil
        isSigningIn = true
        signingIn = Task { @MainActor in
            do {
                let account = try await exchange(try await GitHubSignIn(server: server, browse: browse).grant())
                try save(account)
                start(account)
            } catch is CancellationError {
            } catch {
                failure = error.localizedDescription
            }
            show()
            isSigningIn = false
            signingIn = nil
        }
    }

    func cancelSignIn() {
        signingIn?.cancel()
    }

    func signOut() {
        guard let account else { return }
        var request = URLRequest(url: server.appendingPathComponent("session"), timeoutInterval: 30)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(account.token)", forHTTPHeaderField: "Authorization")
        Task { [transport] in _ = try? await transport(request) }
        try? FileManager.default.removeItem(at: file)
        store.unlink()
        engine = nil
        self.account = nil
        syncedAt = nil
    }

    private func start(_ account: Account) {
        store.link(inbox: account.space)
        let engine = SyncEngine(store: store, server: server, token: account.token)
        engine.transport = transport
        self.engine = engine
        self.account = account
        pullAt = .distantPast
    }

    private func exchange(_ grant: GitHubSignIn.Grant) async throws -> Account {
        var request = URLRequest(url: server.appendingPathComponent("auth/github"), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["code": grant.code, "verifier": grant.verifier, "redirect_uri": grant.redirect])
        let (data, response) = try await transport(request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return try JSONDecoder().decode(Account.self, from: data)
        case 403: throw Failure(message: L("This GitHub account has not been invited."))
        case let status: throw Failure(message: L("Signing in failed: the server answered with HTTP %d.", status))
        }
    }

    private func save(_ account: Account) throws {
        let contents = try JSONEncoder().encode(account)
        guard FileManager.default.createFile(atPath: file.path, contents: contents, attributes: [.posixPermissions: 0o600]) else {
            throw Failure(message: L("The session could not be saved on this Mac."))
        }
    }

    private func syncIfDue() {
        guard let engine, !isSyncing, Date() >= restUntil else { return }
        guard store.ledger?.marks.isEmpty == false || Date() >= pullAt else { return }
        isSyncing = true
        Task { @MainActor in
            do {
                try await engine.sync()
                syncedAt = Date()
                failure = nil
                pullAt = Date().addingTimeInterval(30)
            } catch SyncEngine.Failure.unauthorized {
                signOut()
                failure = L("The session has ended. Sign in again to keep syncing.")
            } catch SyncEngine.Failure.status(let status) {
                failure = L("Syncing failed: the server answered with HTTP %d.", status)
                restUntil = Date().addingTimeInterval(30)
            } catch {
                failure = error.localizedDescription
                restUntil = Date().addingTimeInterval(30)
            }
            isSyncing = false
        }
    }
}
