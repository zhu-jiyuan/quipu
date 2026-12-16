import AppKit
import Observation
import TodoCore

@Observable
final class Cloud {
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
    private(set) var plan: String?
    private(set) var usage: SyncAnswer.Account.Usage?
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
        if let account = Account(file: file) {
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
                guard account.write(to: file) else { throw Failure(message: L("The session could not be saved on this Mac.")) }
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
        sendWithoutWaiting(call("session", "DELETE", token: account.token))
        try? FileManager.default.removeItem(at: file)
        store.unlink()
        engine = nil
        self.account = nil
        syncedAt = nil
        plan = nil
        usage = nil
    }

    @MainActor func ask(_ question: AIQuestion, within time: TimeInterval) async throws -> Data {
        guard let token = account?.token else { throw Failure(message: L("The session has ended. Sign in again to use AI.")) }
        let deadline = ContinuousClock.now + .seconds(time)
        var post = call("ai", "POST", token: token)
        post.setValue("application/json", forHTTPHeaderField: "Content-Type")
        post.httpBody = try JSONSerialization.data(withJSONObject: [
            "instructions": question.instructions, "input": question.input,
            "schema": ["name": question.schema.name, "schema": question.schema.value],
        ])
        let (taken, status) = try await send(post, before: deadline)
        guard status == 202, let id = Self.field("id", in: taken) else { throw aiFailure(status) }
        do {
            var (answer, status) = (Data(), 202)
            while status == 202 {
                // The server holds each GET for up to 50 s before it says the answer is not ready yet.
                (answer, status) = try await send(call("ai/\(id)", "GET", token: token, timeout: 60), before: deadline)
            }
            guard status == 200 else { throw aiFailure(status) }
            guard let text = Self.field("text", in: answer) else { throw Failure(message: L("The answer was empty.")) }
            pullAt = .distantPast
            return Data(text.utf8)
        } catch {
            sendWithoutWaiting(call("ai/\(id)", "DELETE", token: token))
            throw error
        }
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

    private func call(_ path: String, _ method: String, token: String, timeout: TimeInterval = 30) -> URLRequest {
        var request = URLRequest(url: server.appendingPathComponent(path), timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func sendWithoutWaiting(_ request: URLRequest) {
        Task { [transport] in _ = try? await transport(request) }
    }

    private func send(_ request: URLRequest, before deadline: ContinuousClock.Instant) async throws -> (Data, Int) {
        let transport = transport
        return try await withThrowingTaskGroup(of: (Data, Int).self) { group in
            group.addTask {
                let (data, response) = try await transport(request)
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            group.addTask {
                try await Task.sleep(until: deadline, clock: .continuous)
                throw Failure(message: L("AI took too long to answer. Try again."))
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private static func field(_ name: String, in data: Data) -> String? {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?[name] as? String
    }

    private func aiFailure(_ status: Int) -> Failure {
        switch status {
        case 401:
            endSession()
            return Failure(message: L("The session has ended. Sign in again to use AI."))
        case 403:
            plan = nil
            return Failure(message: L("This account has no plan with AI. An OpenAI key of your own, in Settings, works too."))
        case 413: return Failure(message: L("That is too much text for AI at once. Try with less."))
        case 422: return Failure(message: L("AI declined to answer this. Try putting it another way."))
        case 429: return Failure(message: L("AI is still working on your other requests. Try again in a moment."))
        case let status: return Failure(message: L("AI failed: the server answered with HTTP %d.", status))
        }
    }

    private func endSession() {
        signOut()
        failure = L("The session has ended. Sign in again to keep syncing.")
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
                if self.engine === engine { (plan, usage) = (engine.account?.plan, engine.account?.usage) }
            } catch SyncEngine.Failure.unauthorized {
                endSession()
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
