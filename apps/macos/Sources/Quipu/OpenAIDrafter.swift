import Foundation
import TodoCore

/// Asks OpenAI to turn a text into tasks or to change the drafts it made, and which models the key can
/// use. The prompt and the reading of the answer live in `DraftingPrompt`; this is only the requests
/// and their envelope.
enum OpenAIDrafter {
    static let defaultModel = "gpt-6-luna"

    struct Failure: LocalizedError {
        let message: String
        /// The request parameter the API named, if any.
        var param: String?
        var errorDescription: String? { message }
    }

    /// With `revising`, the drafts go back as the model's earlier answer, followed by the change asked for.
    static func request(
        for text: String, revising: (answer: String, change: String)?, prompt: DraftingPrompt, key: String, model: String, reasoning: Bool
    ) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var input = [["role": "user", "content": text]]
        if let revising {
            input += [["role": "assistant", "content": revising.answer], ["role": "user", "content": revising.change]]
        }
        var body: [String: Any] = [
            "model": model,
            "instructions": prompt.instructions,
            "input": input,
            "store": false,
            "text": ["format": ["type": "json_schema", "name": "tasks", "schema": prompt.schema, "strict": true]],
        ]
        // Without reasoning gpt-5.4-mini put a reminder whose time had passed on today; more took longer
        // for the same answers.
        if reasoning { body["reasoning"] = ["effort": "low"] }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The JSON the model wrote, taken out of the API's envelope.
    static func answer(from data: Data, response: URLResponse) throws -> Data {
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

    static func modelsRequest(key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!, timeoutInterval: 30)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// The models that write text, newest first. The list says nothing else about a model, so the
    /// ones for sound, pictures, search and embeddings are told apart by name; dated snapshots are left out.
    static func models(from data: Data, response: URLResponse) throws -> [String] {
        let other = ["audio", "realtime", "live", "tts", "transcribe", "whisper", "image", "search", "embedding", "moderation"]
        return (try envelope(data, response)["data"] as? [[String: Any]] ?? [])
            .compactMap { entry -> (id: String, created: Int)? in
                guard let id = entry["id"] as? String else { return nil }
                return (id, entry["created"] as? Int ?? 0)
            }
            .filter { model in
                (model.id.hasPrefix("gpt-") || model.id.wholeMatch(of: #/o\d.*/#) != nil)
                    && model.id.firstMatch(of: #/-\d{4}-\d{2}-\d{2}$/#) == nil
                    && !other.contains { model.id.contains($0) }
            }
            .sorted { $0.created > $1.created }
            .map(\.id)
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
