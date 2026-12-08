import Foundation
import TodoCore

/// Sample content for `--seed-demo`. Only ever applied to an empty database.
enum DemoData {
    static func seed(_ store: TodoStore) {
        let today = store.today
        let wasOnTop = store.settings.addNewTasksOnTop
        store.settings.addNewTasksOnTop = false
        defer { store.settings.addNewTasksOnTop = wasOnTop }

        let work = store.createList(title: "Work", sticker: Sticker(.heart, .pink))
        let home = store.createList(title: "Home", sticker: Sticker(.circle, .sage))
        let group = store.createGroup(name: "Projects", color: .blue, icon: .briefcase)
        let launch = store.createList(title: "Launch plan", group: group, sticker: Sticker(.star, .butter))

        let report = store.addTask(title: "Finish the quarterly report", to: .list(work))!
        store.toggleMyDay([report])
        store.toggleImportant([report])
        store.setDueDay(today, tasks: [report])
        store.addStep(title: "Collect the numbers", task: report)
        store.addStep(title: "Draft the summary", task: report)
        store.toggleStep(store.state.steps(of: report)[0].id)
        store.setNote("Numbers are in the shared folder.", task: report)
        store.setCategories(["Blue category"], task: report)

        let standup = store.addTask(title: "Team standup", to: .list(work))!
        store.setRecurrence(.weekdaysOnly, task: standup)
        store.toggleMyDay([standup])

        store.addTask(title: "Review the design doc", to: .list(work))
        let overdue = store.addTask(title: "Send the invoice", to: .list(work))!
        store.setDueDay(today.adding(days: -2), tasks: [overdue])

        let groceries = store.addTask(title: "Buy groceries", to: .list(home))!
        store.setDueDay(today.adding(days: 1), tasks: [groceries])
        store.addTask(title: "Fix the kitchen tap", to: .list(home))
        let done = store.addTask(title: "Pay the electricity bill", to: .list(home))!
        store.toggleCompleted([done])

        let beta = store.addTask(title: "Invite the beta testers", to: .list(launch))!
        store.setDueDay(today.adding(days: 3), tasks: [beta])
        store.addTask(title: "Write the announcement", to: .list(launch))

        store.addTask(title: "Call the dentist", to: .all)
    }
}
