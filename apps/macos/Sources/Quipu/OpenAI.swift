import Foundation
import TodoCore

final class OpenAI {
    static let defaultModel = "gpt-6-luna"

    struct Failure: LocalizedError {
        let message: String
        var param: String?
        var errorDescription: String? { message }
    }

    var transport: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    private let store: TodoStore

    init(store: TodoStore) {
        self.store = store
    }

    var key: String {
        let key = store.settings.openAIKey.trimmed
        return key.isEmpty ? (ProcessInfo.processInfo.environment["OPENAI_API_KEY"] ?? "").trimmed : key
    }

    var model: String {
        store.settings.openAIModel.isEmpty ? Self.defaultModel : store.settings.openAIModel
    }

    var isReady: Bool { !key.isEmpty }

    func models() async throws -> [String] {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!, timeoutInterval: 30)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await transport(request)
        let namesOfOtherPurposes = ["audio", "realtime", "live", "tts", "transcribe", "whisper", "image", "search", "embedding", "moderation"]
        return (try Self.envelope(data, response)["data"] as? [[String: Any]] ?? [])
            .compactMap { entry -> (id: String, created: Int)? in
                guard let id = entry["id"] as? String else { return nil }
                return (id, entry["created"] as? Int ?? 0)
            }
            .filter { model in
                (model.id.hasPrefix("gpt-") || model.id.wholeMatch(of: #/o\d.*/#) != nil)
                    && model.id.firstMatch(of: #/-\d{4}-\d{2}-\d{2}$/#) == nil
                    && !namesOfOtherPurposes.contains { model.id.contains($0) }
            }
            .sorted { $0.created > $1.created }
            .map(\.id)
    }

    func ask(_ question: AIQuestion, within time: TimeInterval) async throws -> Data {
        func send(reasoning: Bool) async throws -> Data {
            let (data, response) = try await transport(try request(question, reasoning: reasoning, timeout: time))
            return try Self.answer(from: data, response: response)
        }
        do {
            return try await send(reasoning: true)
        } catch let failure as Failure where failure.param == "reasoning.effort" {
            return try await send(reasoning: false)
        }
    }

    private func request(_ question: AIQuestion, reasoning: Bool, timeout: TimeInterval) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "model": model,
            "instructions": question.instructions,
            "input": question.input,
            "store": false,
            "text": ["format": ["type": "json_schema", "name": question.schema.name, "schema": question.schema.value, "strict": true]],
        ]
        if reasoning { body["reasoning"] = ["effort": "low"] }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func answer(from data: Data, response: URLResponse) throws -> Data {
        let parts = (try envelope(data, response)["output"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "message" }
            .flatMap { $0["content"] as? [[String: Any]] ?? [] }
        if let refusal = parts.lazy.compactMap({ $0["refusal"] as? String }).first {
            throw Failure(message: refusal)
        }
        guard let text = parts.lazy.compactMap({ $0["type"] as? String == "output_text" ? $0["text"] as? String : nil }).first
        else { throw Failure(message: L("The answer was empty.")) }
        return Data(text.utf8)
    }

    private static func envelope(_ data: Data, _ response: URLResponse) throws -> [String: Any] {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let error = json?["error"] as? [String: Any], let message = error["message"] as? String {
            throw Failure(message: message, param: error["param"] as? String)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let json else { throw Failure(message: "HTTP \(status)") }
        return json
    }
}
