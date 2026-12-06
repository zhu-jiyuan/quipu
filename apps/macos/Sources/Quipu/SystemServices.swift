import AppKit
import Carbon.HIToolbox
import SwiftUI
import TodoCore
import UserNotifications

// MARK: Reminders

/// Mirrors task reminders into macOS notifications. Rescheduling everything on change is cheap and
/// cannot leave a stale notification behind.
final class ReminderCenter: NSObject, UNUserNotificationCenterDelegate {
    private let model: AppModel
    private static let snoozeMinutes = 15
    /// macOS keeps at most 64 pending notifications per app.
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
        let now = Date()
        let due = model.store.state.tasks.values
            .filter { !$0.isCompleted && ($0.reminderAt ?? .distantPast) > now }
            .sorted { $0.reminderAt! < $1.reminderAt! }
            .prefix(Self.maxPending)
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

// MARK: Quick add

final class QuickAddController {
    private let model: AppModel
    private var panel: NSPanel?
    private var hotKey: EventHotKeyRef?

    private static var shared: QuickAddController?

    private let themes: ThemeStore

    init(model: AppModel, themes: ThemeStore) {
        self.model = model
        self.themes = themes
        Self.shared = self
        registerHotKey()
    }

    /// ⌃⌥Space, system-wide. Carbon is still the only API for a global hot key that needs no
    /// Accessibility permission.
    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { QuickAddController.shared?.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x54574D51), id: 1)  // 'TWMQ'
        RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(controlKey | optionKey),
            id,
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
    }

    func toggle() {
        if let panel, panel.isVisible {
            close()
        } else {
            show()
        }
    }

    func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: QuickAddView(model: model, close: { [weak self] in self?.close() })
            .journal(themes.journal))
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
    }

    var isVisible: Bool { panel?.isVisible ?? false }
    var panelWindow: NSWindow? { panel }

    private func makePanel() -> NSPanel {
        let panel = QuickAddPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 64),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        return panel
    }
}

/// A borderless-looking panel still has to accept key status for its text field.
private final class QuickAddPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct QuickAddView: View {
    let model: AppModel
    let close: () -> Void

    @State private var text = ""
    @State private var listID: ID?
    @FocusState private var focused: Bool
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .strokeBorder(journal.ink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.4]))
                .frame(width: 20, height: 20)
            TextField(L("What would you like to do?"), text: $text)
                .textFieldStyle(.plain)
                .font(journal.title(19))
                .focused($focused)
                .onSubmit(submit)
                .onExitCommand(perform: close)
                .testID("quick-add-field")
            Picker("", selection: $listID) {
                ForEach(model.queries.sidebarOrderedLists()) { list in
                    Text(model.displayTitle(list)).tag(Optional(list.id))
                }
            }
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(width: 520, height: 64)
        .background(journal.card)
        .onAppear {
            listID = model.store.state.inbox?.id
            focused = true
        }
    }

    private func submit() {
        guard let listID, model.store.addTask(title: text, to: .list(listID)) != nil else { return }
        text = ""
        close()
    }
}

// MARK: Dock badge

enum DockBadge {
    static func update(_ count: Int) {
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }
}
