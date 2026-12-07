import Foundation

/// A task before it is added: what the parser read from the add field, or what AI drafted from a
/// longer text.
public struct TaskDraft: Equatable, Sendable {
    public var title: String
    public var dueDay: Day?
    public var reminderAt: Date?
    public var recurrence: Recurrence?
    public var categories: [String] = []
    public var steps: [String] = []
    /// Nil files the task wherever it is being added.
    public var listID: ID?
    public var isImportant = false
    public var note = ""
    /// Where each recognised detail sits in the typed text, so the field can mark it and take it back.
    public var spans: [Span] = []

    public struct Span: Equatable, Sendable {
        public enum Field: Sendable { case day, time, recurrence, category }
        public var field: Field
        /// In UTF-16 units of the typed text, as `NSString` counts.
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
}
