import Foundation

/// Asking a language model for a recap's words: what to tell it, the period's figures and every task
/// done in it, steps and notes included, the JSON shape to answer in, and how to read it back.
public struct RecapPrompt {
    public enum Tone: String, CaseIterable, Sendable {
        case proud, humble, poetic, wry
    }

    public struct Voice: Equatable, Sendable {
        public var titles: [String]
        public var comments: [String]
        public var captions: [String]
    }

    public struct Pick: Equatable, Sendable {
        public var taskID: ID
        public var reason: String
    }

    public struct Writing: Equatable, Sendable {
        public var voices: [Tone: Voice]
        public var picks: [Pick]
        public var keywords: [String]
    }

    public var recap: Recap
    public var state: TodoState
    public var calendar: Calendar
    /// The language to write in, in English: "Simplified Chinese".
    public var language: String
    /// How the period is called on the receipt, such as "This week".
    public var periodName: String
    public var listNames: [ID: String]

    public init(recap: Recap, state: TodoState, calendar: Calendar, language: String, periodName: String, listNames: [ID: String]) {
        self.recap = recap
        self.state = state
        self.calendar = calendar
        self.language = language
        self.periodName = periodName
        self.listNames = listNames
    }

    public var instructions: String {
        """
        You write the words on a recap receipt: a playful receipt of what someone got done in a period, which they will share with friends. Write in \(language).
        The input gives the period, figures already counted, and every task done in it with its steps, note, when it was added and when it was done.

        - Only state facts found in the input. Take every number from the figures or from counting a task's steps. Quote a note word for word, in 「」 in Chinese and “” in English. Name a task by its exact title, never shortened.
        - Write dates and times as people say them in that language (11月25日、周三、早上 6:58), never in the input's form. Start no line with a label such as "收银台：".
        - For each tone write 3 titles, 3 comments and 2 captions.
        - titles: a nickname for the person in this period, at most 8 Chinese characters or 4 English words, no punctuation.
        - comments: a note from the cashier, one or two sentences, at most 60 Chinese characters or 35 English words. Each names something concrete from the tasks: a task with many steps, a line from a note, a task that waited long before it was done, the busiest day, an early or a late finish. The three use different facts.
        - captions: a line to post with the picture, at most 30 Chinese characters or 18 English words.
        - Tones: proud shows off cheerfully; humble is low-key and warm; poetic is gentle and literary; wry teases the person, never meanly.
        - picks: up to 6 tasks most worth showing off, best first, by their n, each with a reason of at most 16 Chinese characters or 8 English words taken from its steps, note, wait or timing.
        - keywords: 3 short tags for what the period was about, without #.
        - Never mention AI, models, or that any of this was written for them.
        """
    }

    /// A strict JSON Schema: every key required, nothing extra, so the answer always decodes.
    public var schema: [String: Any] {
        let strings: [String: Any] = ["type": "array", "items": ["type": "string"]]
        let voice: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["titles", "comments", "captions"],
            "properties": ["titles": strings, "comments": strings, "captions": strings],
        ]
        let tones = Tone.allCases.map(\.rawValue)
        return [
            "type": "object", "additionalProperties": false, "required": ["voices", "picks", "keywords"],
            "properties": [
                "voices": [
                    "type": "object", "additionalProperties": false, "required": tones,
                    "properties": Dictionary(uniqueKeysWithValues: tones.map { ($0, voice as Any) }),
                ],
                "picks": ["type": "array", "items": [
                    "type": "object", "additionalProperties": false, "required": ["n", "reason"],
                    "properties": ["n": ["type": "integer"], "reason": ["type": "string"]],
                ]],
                "keywords": strings,
            ],
        ]
    }

    private func format(_ pattern: String, _ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// The figures and every task, numbered from 1 so picks can name them. Empty fields are left out.
    public var input: String {
        var figures: [String: Any] = [
            "done": recap.tasks.count,
            "important": recap.important,
            "steps_ticked": recap.steps,
            "days_with_something_done": recap.activeDays,
            "streak_days_up_to_the_end": recap.streak,
            "longest_streak_days_in_the_period": recap.longestStreak,
            "by_list": Dictionary(recap.lists.map { (listNames[$0.listID] ?? "", $0.count) }, uniquingKeysWith: +),
        ]
        if let previous = recap.previousCount { figures["done_in_the_period_before"] = previous }
        if let day = recap.busiestDay {
            figures["busiest_day"] = format("yyyy-MM-dd EEE", day.date(calendar: calendar, hour: 12))
            figures["busiest_day_done"] = recap.busiestCount
        }
        if let busiest = recap.byHour.indices.max(by: { recap.byHour[$0] < recap.byHour[$1] }), recap.byHour[busiest] > 0 {
            figures["busiest_hour"] = String(format: "%02d:00", busiest)
        }
        if let earliest = recap.earliest { figures["earliest_finish"] = format("yyyy-MM-dd EEE HH:mm", earliest) }
        if let latest = recap.latest { figures["latest_finish"] = format("yyyy-MM-dd EEE HH:mm", latest) }

        let tasks = recap.tasks.enumerated().map { index, task -> [String: Any] in
            var item: [String: Any] = [
                "n": index + 1,
                "title": task.title,
                "list": listNames[task.listID] ?? "",
                "done": format("yyyy-MM-dd EEE HH:mm", task.completedAt!),
                "added": format("yyyy-MM-dd", task.createdAt),
                "waited_days": calendar.dateComponents([.day], from: calendar.startOfDay(for: task.createdAt), to: calendar.startOfDay(for: task.completedAt!)).day ?? 0,
            ]
            if task.isImportant { item["important"] = true }
            if let due = task.dueDay {
                item["due"] = due.description
                item["late"] = Day(task.completedAt!, calendar: calendar) > due
            }
            if task.recurrence != nil { item["repeats"] = true }
            let steps = state.steps(of: task.id)
            if !steps.isEmpty { item["steps"] = steps.map { ["title": $0.title, "done": $0.isCompleted] } }
            let note = task.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty { item["note"] = note }
            if !task.categories.isEmpty { item["tags"] = task.categories }
            return item
        }
        let body: [String: Any] = [
            "period": "\(periodName), \(recap.start) to \(recap.end)",
            "figures": figures,
            "tasks": tasks,
        ]
        let data = try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private struct Answer: Decodable {
        struct Voice: Decodable {
            let titles: [String]
            let comments: [String]
            let captions: [String]
        }
        struct Pick: Decodable {
            let n: Int
            let reason: String
        }
        let voices: [String: Voice]
        let picks: [Pick]
        let keywords: [String]
    }

    /// Reads the model's answer. Empty lines go; a pick that names no task is dropped.
    public func writing(fromJSON data: Data) throws -> Writing {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let clean = { (lines: [String]) in lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        var voices: [Tone: Voice] = [:]
        for (key, voice) in answer.voices {
            guard let tone = Tone(rawValue: key) else { continue }
            voices[tone] = Voice(titles: clean(voice.titles), comments: clean(voice.comments), captions: clean(voice.captions))
        }
        var seen = Set<ID>()
        let picks = answer.picks.compactMap { pick -> Pick? in
            guard recap.tasks.indices.contains(pick.n - 1) else { return nil }
            let id = recap.tasks[pick.n - 1].id
            guard seen.insert(id).inserted else { return nil }
            return Pick(taskID: id, reason: pick.reason.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return Writing(voices: voices, picks: picks, keywords: clean(answer.keywords).map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 })
    }
}
