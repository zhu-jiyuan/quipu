import AppKit
import SwiftUI
import TodoCore

struct AppCommands: Commands {
    let model: AppModel

    private var store: TodoStore { model.store }
    private var selected: [ID] { Array(model.selectedTasks) }
    private var editedText: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if let updater = model.updater {
                Button(L("Check for Updates…")) {
                    model.bringToFront()
                    updater.checkNow()
                }
            }
        }
        CommandGroup(replacing: .newItem) {
            Button(L("New Task")) {
                model.bringToFront()
                model.focusAddTask += 1
            }
            .keyboardShortcut("n")
            Button(L("New List")) { model.newList() }
                .keyboardShortcut("l")
            Button(L("New Group")) { model.newGroup() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Divider()
            Button(L("Memories…")) {
                model.bringToFront()
                model.showMemory()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .undoRedo) {
            Button(L("Undo")) {
                if let text = editedText?.undoManager, text.canUndo { text.undo() } else { store.undo() }
            }
            .keyboardShortcut("z")
            Button(L("Redo")) {
                if let text = editedText?.undoManager, text.canRedo { text.redo() } else { store.redo() }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .pasteboard) {
            Button(L("Delete")) {
                if let editedText { editedText.deleteToBeginningOfLine(nil) } else { model.deleteTasks() }
            }
            .keyboardShortcut(.delete)
            Divider()
            Button(L("Find")) { model.focusSearch += 1 }
                .keyboardShortcut("f")
        }
        CommandMenu(L("Task")) {
            Button(L("Toggle Completed")) { model.toggleCompleted(selected) }
                .keyboardShortcut("d")
            Button(L("Toggle Important")) { store.toggleImportant(selected) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button(L("Add to My Day / Remove")) { store.toggleMyDay(selected) }
                .keyboardShortcut("t")
            Divider()
            Button(L("Due today")) { store.setDueDay(model.currentDay, tasks: selected) }
            Button(L("Due tomorrow")) { store.setDueDay(model.currentDay.adding(days: 1), tasks: selected) }
            Button(L("Remove due date")) { store.setDueDay(nil, tasks: selected) }
            Divider()
            Button(L("Create new list from this task")) { model.createListFromSelection() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandMenu(L("List")) {
            Button(L("Edit List…")) {
                if let id = model.editableList { model.edit(.list(id)) }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(model.editableList == nil)
            Button(L("Hide or Show Completed Tasks")) {
                let shown = model.queries.showCompleted(in: model.selection)
                store.setShowCompleted(!shown, for: model.selection)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            Button(L("Print list")) { model.printCurrentList() }
                .keyboardShortcut("p")
        }
        CommandGroup(replacing: .sidebar) {
            Button(L("Toggle Sidebar")) { model.showSidebar.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
        }
        CommandGroup(before: .windowSize) {
            Button(L("Normal View")) { model.setMinified(false) }
                .keyboardShortcut("1")
            Button(L("Minified View")) { model.setMinified(true) }
                .keyboardShortcut("2")
            Button(L("Toggle Suggestions")) {
                model.selection = .myDay
                model.selectedTasks = []
                model.showSuggestions.toggle()
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            Toggle(L("Stay in Front"), isOn: Bindable(model).stayInFront)
            Divider()
        }
    }
}
