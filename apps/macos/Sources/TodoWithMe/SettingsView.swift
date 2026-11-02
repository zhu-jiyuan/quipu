import SwiftUI
import TodoCore

struct SettingsView: View {
    @Bindable var store: TodoStore

    var body: some View {
        TabView {
            general.tabItem { Label(L("General"), systemImage: "gearshape") }
            lists.tabItem { Label(L("Lists"), systemImage: "list.bullet") }
        }
        .frame(width: 480)
        .padding()
    }

    private var general: some View {
        Form {
            Section {
                Toggle(L("Add new tasks to the top"), isOn: $store.settings.addNewTasksOnTop)
                Toggle(L("Move starred tasks to the top"), isOn: $store.settings.moveStarredToTop)
                Toggle(L("Show detail view when creating new tasks"), isOn: $store.settings.openDetailOnCreate)
            }
            Section {
                Toggle(L("Recognize dates and times in task titles"), isOn: $store.settings.recognizeDates)
                Toggle(L("Remove dates and times from task titles once recognized"), isOn: $store.settings.removeDateText)
                    .disabled(!store.settings.recognizeDates)
            }
            Section {
                Toggle(L("Play completion sound"), isOn: $store.settings.playCompletionSound)
                Toggle(L("Confirm before deleting"), isOn: $store.settings.confirmBeforeDeleting)
            }
            Section {
                Picker(L("Badge on Dock icon"), selection: $store.settings.badge) {
                    Text(L("Never")).tag(BadgeMode.never)
                    Text(L("Due today and overdue")).tag(BadgeMode.dueAndOverdue)
                    Text(L("Added to My Day and not completed")).tag(BadgeMode.myDay)
                }
                Toggle(L("Show menu bar icon"), isOn: $store.settings.showMenuBarIcon)
                Text(L("Quick add shortcut: ⌃⌥Space")).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var lists: some View {
        Form {
            Section(L("Show lists")) {
                smartToggle("important", L("Important"))
                smartToggle("planned", L("Planned"))
                smartToggle("all", L("All"))
                smartToggle("completed", L("Completed"))
                Toggle(L("Hide list when empty"), isOn: $store.settings.hideEmptySmartLists)
            }
            Section(L("My Day")) {
                Toggle(L("Auto populate tasks in My Day"), isOn: $store.settings.autoPopulateMyDay)
            }
        }
        .formStyle(.grouped)
    }

    private func smartToggle(_ key: String, _ title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { !store.settings.hiddenSmartLists.contains(key) },
            set: { isVisible in
                if isVisible {
                    store.settings.hiddenSmartLists.remove(key)
                } else {
                    store.settings.hiddenSmartLists.insert(key)
                }
            }
        ))
    }
}
