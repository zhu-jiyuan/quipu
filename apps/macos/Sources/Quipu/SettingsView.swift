import SwiftUI
import TodoCore

struct SettingsView: View {
    let model: AppModel
    @Bindable var store: TodoStore
    let themes: ThemeStore
    @Environment(\.journal) private var journal

    init(model: AppModel, themes: ThemeStore) {
        self.model = model
        store = model.store
        self.themes = themes
    }

    var body: some View {
        TabView {
            general.tabItem { Label(L("General"), systemImage: "gearshape") }
            lists.tabItem { Label(L("Lists"), systemImage: "list.bullet") }
            AppearanceSettings(themes: themes).tabItem { Label(L("Appearance"), systemImage: "paintpalette") }
        }
        .frame(width: 520)
        .padding()
    }

    private var general: some View {
        Form {
            if let cloud = model.cloud { CloudSettings(cloud: cloud) }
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
            AISettings(model: model)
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
            if let updater = model.updater {
                Section(L("Updates")) {
                    LabeledContent(L("Version"), value: updater.version.description)
                    Toggle(L("Check for updates automatically"), isOn: $store.settings.checkForUpdates)
                        .testID("settings-update-check")
                    Text(L("Once a day, Quipu asks GitHub whether a newer version is out. Nothing about you or your tasks is sent."))
                        .font(.caption)
                        .foregroundStyle(journal.muted)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var lists: some View {
        Form {
            Section(L("Show lists")) {
                ForEach(SmartList.builtIn.dropFirst(), id: \.key) { smartToggle($0.key, $0.title) }
                Toggle(L("Hide list when empty"), isOn: $store.settings.hideEmptySmartLists)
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

private struct AISettings: View {
    let model: AppModel
    @State private var models: [String] = []
    @State private var failure: String?
    @Environment(\.journal) private var journal

    private var openAI: OpenAI { model.drafter.openAI }

    var body: some View {
        @Bindable var store = model.store
        Section(L("AI")) {
            SecureField(L("OpenAI API key"), text: $store.settings.openAIKey)
            Picker(L("Model"), selection: $store.settings.openAIModel) {
                Text(String(format: L("Default (%@)"), OpenAI.defaultModel)).tag("")
                ForEach(choices, id: \.self) { Text($0).tag($0) }
            }
            .disabled(!openAI.isReady)
            if let failure {
                Text(failure).font(.caption).foregroundStyle(journal.alert)
            }
            LabeledContent(L("Answered by"), value: answerer)
                .testID("ai-answerer", value: answerer)
            Text(caption)
                .font(.caption)
                .foregroundStyle(journal.muted)
        }
        .task(id: openAI.key) { await loadModels() }
    }

    private var answerer: String {
        switch model.drafter.answerer {
        case .openAI: return L("Your OpenAI key")
        case .server: return L("Quipu’s AI, on your plan")
        case nil: return L("No one")
        }
    }

    private var caption: String {
        guard let host = model.cloud?.server.host else {
            return L("Type or paste a text in the add field and press ⌘↩: AI drafts the task with its steps and notes, which you can edit or ask it to change before adding. Recap sends the tasks done in its period, with their steps and notes, to write its words. With a key, all of it goes straight to OpenAI. Nothing is sent otherwise.")
        }
        return L("Type or paste a text in the add field and press ⌘↩: AI drafts the task with its steps and notes, which you can edit or ask it to change before adding. Recap sends the tasks done in its period, with their steps and notes, to write its words. With a key, all of it goes straight to OpenAI. Without one, on a plan, it goes to OpenAI through %@, which keeps none of it and only counts the tokens. Nothing is sent otherwise.", host)
    }

    private var choices: [String] {
        let chosen = model.store.settings.openAIModel
        return chosen.isEmpty || models.contains(chosen) ? models : [chosen] + models
    }

    private func loadModels() async {
        failure = nil
        guard openAI.isReady else {
            models = []
            return
        }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        do {
            models = try await openAI.models()
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

private struct AppearanceSettings: View {
    let themes: ThemeStore
    @Environment(\.journal) private var journal

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("Theme")).font(journal.title(22))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 14)], spacing: 14) {
                    ForEach(themes.entries) { entry in
                        ThemeCard(entry: entry, isCurrent: entry.name == themes.currentName) {
                            themes.select(entry.name)
                        }
                    }
                    Button(action: themes.duplicateCurrent) {
                        VStack(spacing: 6) {
                            Image(systemName: "plus").font(.title2).foregroundStyle(journal.inkBlue)
                            Text(L("Duplicate current theme")).multilineTextAlignment(.center)
                        }
                        .foregroundStyle(journal.muted)
                        .frame(maxWidth: .infinity, minHeight: 118)
                        .dashedSpot(cornerRadius: 12, fill: false)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text(L("Built-in themes are read-only: duplicate one to change it. A Ghostty theme file dropped into the folder works as it is."))
                    .font(journal.small)
                    .foregroundStyle(journal.muted)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Theme folder")).fontWeight(.semibold)
                    Text(themes.themesURL.path)
                        .font(journal.small)
                        .foregroundStyle(journal.muted)
                        .textSelection(.enabled)
                    HStack {
                        Button(L("Show in Finder"), action: themes.revealFolder)
                        Button(L("Edit config"), action: themes.openConfig)
                    }
                    Text(L("Edit with any editor. Saving restyles the window, no restart."))
                        .font(journal.small)
                        .foregroundStyle(journal.muted)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .labelSticker(cornerRadius: 12)

                ForEach(themes.issues) { item in
                    HStack(alignment: .top, spacing: 10) {
                        IconSticker(symbol: "exclamationmark", color: .coral, size: 24, tilt: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("%@, line %d:", item.file, item.issue.line)).fontWeight(.semibold).foregroundStyle(journal.alert)
                            Text(item.issue.text).font(journal.small)
                            Text(Self.explain(item.issue.problem)).font(journal.small).foregroundStyle(journal.muted)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(journal.sticker(.butter), in: RoundedRectangle(cornerRadius: 4))
                }
            }
            .padding(20)
        }
        .frame(height: 560)
        .background(PaperBackground())
    }

    static func explain(_ problem: ConfigIssue.Problem) -> String {
        switch problem {
        case .notKeyValue: return L("Not a key = value line. Skipped.")
        case .invalidColor: return L("Not a colour; write #rrggbb. Skipped.")
        case .invalidNumber: return L("Not a number in range. Skipped.")
        case .invalidPalette: return L("Write palette = N=#rrggbb with N from 0 to 255. Skipped.")
        case .invalidTheme: return L("Write a theme name, or light:Name,dark:Name. Skipped.")
        case .invalidBool: return L("Write true or false. Skipped.")
        case .invalidChoice(let options): return L("Use one of: %@. Skipped.", options.joined(separator: ", "))
        case .missingTheme: return L("No theme has this name, so Journal is used.")
        }
    }
}

private struct ThemeCard: View {
    let entry: ThemeStore.Entry
    let isCurrent: Bool
    let pick: () -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        let preview = Journal(theme: entry.theme, config: AppearanceConfig())
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    PaperBackground()
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle().strokeBorder(preview.ink, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2])).frame(width: 11, height: 11)
                            Capsule().fill(preview.ink).frame(width: 70, height: 4)
                        }
                        HStack(spacing: 6) {
                            StickerView(shape: .circle, color: preview.sticker(.sage), size: 12, tilt: 0)
                            Capsule().fill(preview.muted).frame(width: 48, height: 4)
                            StickerView(shape: .star, color: preview.sticker(.coral), size: 12, tilt: 10)
                        }
                    }
                    .padding(10)
                }
                .environment(\.journal, preview)
                .frame(height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                Text(entry.isBuiltIn ? L(entry.name) : entry.name).fontWeight(.medium).lineLimit(1)
                Text(L(entry.isBuiltIn ? "Built-in" : "Theme file"))
                    .font(journal.small)
                    .foregroundStyle(journal.muted)
            }
            .padding(8)
            .labelSticker(cornerRadius: 12)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isCurrent ? journal.ink : .clear, lineWidth: 2))
            .overlay(alignment: .topTrailing) {
                if isCurrent {
                    IconSticker(symbol: "checkmark", color: .sage, size: 28, tilt: -10)
                        .offset(x: 8, y: -8)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
