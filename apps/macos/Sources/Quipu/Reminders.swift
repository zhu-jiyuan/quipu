import Foundation
import TodoCore
import UserNotifications

final class ReminderCenter: NSObject, UNUserNotificationCenterDelegate {
    private let model: AppModel
    private static let snoozeMinutes = 15
    private static let maxPending = 60
    private var scheduled: [String: Date] = [:]
    private var didRequestAuthorization = false

    init?(model: AppModel) {
        // UNUserNotificationCenter aborts the process outside an app bundle, such as under `swift run`.
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        self.model = model
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: "task",
                actions: [
                    UNNotificationAction(identifier: "complete", title: L("Complete")),
                    UNNotificationAction(identifier: "snooze", title: L("Snooze")),
                ],
                intentIdentifiers: []
            ),
        ])
    }

    func sync() {
        let due = model.queries.pendingReminders(after: Date(), limit: Self.maxPending)
        let wanted = Dictionary(uniqueKeysWithValues: due.map { ($0.id, $0.reminderAt!) })
        guard wanted != scheduled else { return }

        if !wanted.isEmpty, !didRequestAuthorization {
            didRequestAuthorization = true
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for task in due {
            let content = UNMutableNotificationContent()
            content.title = task.title
            content.body = L("Reminder")
            content.sound = .default
            content.categoryIdentifier = "task"
            content.userInfo = ["taskID": task.id]
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: task.reminderAt!
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            center.add(UNNotificationRequest(identifier: task.id, content: content, trigger: trigger))
        }
        scheduled = wanted
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completion([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completion: @escaping () -> Void
    ) {
        let id = response.notification.request.content.userInfo["taskID"] as? String
        DispatchQueue.main.async { [model] in
            defer { completion() }
            guard let id, let task = model.store.state.tasks[id] else { return }
            switch response.actionIdentifier {
            case "complete":
                model.toggleCompleted([id])
            case "snooze":
                let later = Date().addingTimeInterval(TimeInterval(Self.snoozeMinutes * 60))
                model.store.setReminder(later, task: id)
            default:
                model.selection = .list(task.listID)
                model.selectedTasks = [id]
                model.bringToFront()
            }
        }
    }
}
