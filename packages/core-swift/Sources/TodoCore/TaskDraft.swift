import Foundation

public struct TaskDraft: Equatable, Sendable {
    public var title: String
    public var dueDay: Day?
    public var reminderAt: Date?
    public var recurrence: Recurrence?
    public var categories: [String] = []
    public var steps: [String] = []
    public var listID: ID?
    public var isImportant = false
    public var note = ""
    public var spans: [Span] = []

    public struct Span: Equatable, Sendable {
        public enum Field: Sendable { case day, time, recurrence, category }
        public var field: Field
        public var range: NSRange
        public var text: String
    }

    public init(
        title: String, dueDay: Day? = nil, reminderAt: Date? = nil, recurrence: Recurrence? = nil,
        categories: [String] = [], steps: [String] = [], listID: ID? = nil, isImportant: Bool = false, note: String = ""
    ) {
        self.title = title
        self.dueDay = dueDay
        self.reminderAt = reminderAt
        self.recurrence = recurrence
        self.categories = categories
        self.steps = steps
        self.listID = listID
        self.isImportant = isImportant
        self.note = note
    }

    public var hasDetails: Bool {
        dueDay != nil || reminderAt != nil || recurrence != nil || !categories.isEmpty
    }

    public mutating func setDueDay(_ day: Day?, calendar: Calendar) {
        if let day {
            if let reminderAt, dueDay == Day(reminderAt, calendar: calendar) {
                self.reminderAt = day.date(atTimeOf: reminderAt, calendar: calendar)
            }
        } else {
            reminderAt = nil
            recurrence = nil
        }
        dueDay = day
    }
}
