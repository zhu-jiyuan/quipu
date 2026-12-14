import Foundation

public enum PlannedFilter: String, Codable, CaseIterable, Sendable {
    case all, overdue, today, tomorrow, thisWeek, later
}

public enum BadgeMode: String, Codable, CaseIterable, Sendable {
    case never, dueAndOverdue, myDay
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var addNewTasksOnTop = true
    public var moveStarredToTop = true
    public var playCompletionSound = true
    public var confirmBeforeDeleting = true
    public var recognizeDates = true
    public var removeDateText = true
    public var openDetailOnCreate = false
    public var autoPopulateMyDay = false
    public var hideEmptySmartLists = false
    public var showMenuBarIcon = false
    public var badge = BadgeMode.myDay
    public var hiddenSmartLists: Set<String> = ["completed"]
    public var smartSort: [String: SortOrder] = [:]
    public var smartShowCompleted: [String: Bool] = [:]
    public var plannedFilter = PlannedFilter.all
    public var openAIKey = ""
    public var openAIModel = ""
    public var checkForUpdates = true
    public var lastUpdateCheck: Day?

    public init() {}

    public func isUpdateCheckDue(today: Day) -> Bool {
        checkForUpdates && lastUpdateCheck != today
    }

    public init(json: Data) throws {
        var values = try JSONSerialization.jsonObject(with: AppSettings().json) as! [String: Any]
        values.merge(try JSONSerialization.jsonObject(with: json) as? [String: Any] ?? [:]) { $1 }
        self = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: values))
    }

    public var json: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try! encoder.encode(self)
    }
}
