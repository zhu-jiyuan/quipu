import CryptoKit
import Foundation
import Network

struct GitHubSignIn {
    struct Grant {
        let code: String
        let verifier: String
        let redirect: String
    }

    let server: URL
    let browse: (URL) -> Void

    func grant() async throws -> Grant {
        let verifier = Self.random(32)
        let state = Self.random(16)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let callback = try LoopbackCallback(page: L("Return to Quipu to finish signing in."))
        let query = try await callback.query { [server, browse] port in
            var page = URLComponents(url: server.appendingPathComponent("auth/github"), resolvingAgainstBaseURL: false)!
            page.queryItems = [
                URLQueryItem(name: "redirect_uri", value: Self.redirect(port)), URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "code_challenge", value: challenge),
            ]
            browse(page.url!)
        }
        guard query["state"] == state, let code = query["code"] else {
            throw Cloud.Failure(message: L("Signing in was not completed in the browser."))
        }
        return Grant(code: code, verifier: verifier, redirect: Self.redirect(callback.port))
    }

    private static func redirect(_ port: UInt16) -> String { "http://127.0.0.1:\(port)/callback" }

    private static func random(_ count: Int) -> String {
        Data((0..<count).map { _ in UInt8.random(in: .min ... .max) }).base64URL
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// GitHub sends the browser back to an address on this Mac, so the code reaches the app that asked for it
// and nothing else; a URL scheme would need an app bundle to claim it, which a debug build is not.
private final class LoopbackCallback {
    private(set) var port: UInt16 = 0
    private let listener: NWListener
    private let page: String
    private var waiting: CheckedContinuation<[String: String], Error>?

    init(page: String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.page = "<!doctype html><meta charset=\"utf-8\"><title>Quipu</title><p style=\"font: 16px system-ui; margin: 3em\">\(page)</p>"
    }

    func query(started: @escaping (UInt16) -> Void) async throws -> [String: String] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiting = continuation
                listener.stateUpdateHandler = { [self] state in
                    switch state {
                    case .ready:
                        port = listener.port?.rawValue ?? 0
                        started(port)
                    case .failed(let error):
                        finish(.failure(error))
                    case .cancelled:
                        finish(.failure(CancellationError()))
                    default:
                        break
                    }
                }
                listener.newConnectionHandler = { [self] in answer($0) }
                listener.start(queue: .main)
            }
        } onCancel: {
            listener.cancel()
        }
    }

    private func finish(_ result: Result<[String: String], Error>) {
        waiting?.resume(with: result)
        waiting = nil
        listener.cancel()
    }

    private func answer(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [self] data, _, _, _ in
            let request = String(decoding: data ?? Data(), as: UTF8.self).split(separator: "\r\n").first ?? ""
            let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let isCallback = target.hasPrefix("/callback")
            let body = isCallback ? page : ""
            let head = "HTTP/1.1 \(isCallback ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\n"
                + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { [self] _ in
                connection.cancel()
                guard isCallback else { return }
                let items = URLComponents(string: target)?.queryItems ?? []
                finish(.success(Dictionary(items.map { ($0.name, $0.value ?? "") }) { $1 }))
            })
        }
    }
}
