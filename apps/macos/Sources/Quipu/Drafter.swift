import Foundation
import TodoCore

struct AIQuestion {
    let instructions: String
    let input: [[String: String]]
    let schema: (name: String, value: [String: Any])
}

final class Drafter {
    enum Answerer {
        case openAI(OpenAI)
        case server(Cloud)
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let openAI: OpenAI
    private let store: TodoStore
    private let cloud: Cloud?
    private var recapWritings: [String: RecapPrompt.Writing] = [:]

    init(store: TodoStore, cloud: Cloud?) {
        self.store = store
        self.cloud = cloud
        openAI = OpenAI(store: store)
    }

    var answerer: Answerer? {
        if openAI.isReady { return .openAI(openAI) }
        if let cloud, cloud.plan != nil { return .server(cloud) }
        return nil
    }

    var isReady: Bool { answerer != nil }

    func draftTasks(from text: String, revising: (drafts: [TaskDraft], change: String)? = nil) async throws -> DraftingPrompt.Reply {
        let lists = store.state.lists.values.filter { !$0.isArchived }
            .map { (name: $0.displayTitle, id: $0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let prompt = DraftingPrompt(now: store.now(), calendar: store.calendar, lists: lists)
        var input = [["role": "user", "content": text]]
        if let revising {
            input += [["role": "assistant", "content": prompt.answer(revising.drafts)], ["role": "user", "content": revising.change]]
        }
        let question = AIQuestion(instructions: prompt.instructions, input: input, schema: ("tasks", prompt.schema))
        return try prompt.reply(fromJSON: try await ask(question, within: 60))
    }

    func writeRecap(_ prompt: RecapPrompt) async throws -> RecapPrompt.Writing {
        let input = prompt.input
        if let writing = recapWritings[input] { return writing }
        let question = AIQuestion(instructions: prompt.instructions, input: [["role": "user", "content": input]], schema: ("recap", prompt.schema))
        let writing = try prompt.writing(fromJSON: try await ask(question, within: 300))
        recapWritings[input] = writing
        return writing
    }

    private func ask(_ question: AIQuestion, within time: TimeInterval) async throws -> Data {
        switch answerer {
        case .openAI(let openAI): return try await openAI.ask(question, within: time)
        case .server(let cloud): return try await cloud.ask(question, within: time)
        case nil: throw Failure(message: L("No AI is set up. Add an OpenAI key in Settings."))
        }
    }
}
