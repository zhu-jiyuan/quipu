import AppKit
import Carbon.HIToolbox
import SwiftUI
import TodoCore

final class QuickAddController {
    private let model: AppModel
    private var panel: NSPanel?
    private var hotKey: EventHotKeyRef?

    private static var shared: QuickAddController?

    private let themes: ThemeStore
    private let stage: Stage

    init(model: AppModel, themes: ThemeStore, stage: Stage) {
        self.model = model
        self.themes = themes
        self.stage = stage
        Self.shared = self
        registerHotKey()
    }

    /// Carbon is still the only API for a global hot key that needs no Accessibility permission.
    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { QuickAddController.shared?.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: "TWMQ".utf8.reduce(0) { $0 << 8 | OSType($1) }, id: 1)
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
        stage.show(panel)
    }

    func close() {
        panel?.orderOut(nil)
    }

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
            Picker("", selection: $listID) {
                ForEach(model.queries.sidebarOrderedLists()) { list in
                    Text(list.displayTitle).tag(Optional(list.id))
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
