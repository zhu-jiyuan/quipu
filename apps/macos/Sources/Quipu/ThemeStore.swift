import AppKit
import Observation
import TodoCore

/// Themes are plain files: `config` and `themes/` in the data directory, edited with any editor. Saving
/// one restyles the window within a second; nothing in them can run code.
@Observable
final class ThemeStore {
    struct Entry: Identifiable {
        let name: String
        let theme: Theme
        let isBuiltIn: Bool
        var id: String { name }
    }

    struct Issue: Identifiable {
        let file: String
        let issue: ConfigIssue
        var id: String { "\(file):\(issue.line)" }
    }

    let configURL: URL
    let themesURL: URL

    private(set) var journal = Journal.standard
    private(set) var entries: [Entry] = []
    private(set) var currentName = BuiltInTheme.journal.name
    /// Lines skipped in the config and in the theme in use.
    private(set) var issues: [Issue] = []

    private var signature = ""
    private var timer: Timer?

    init(dataDirectory: URL) {
        configURL = dataDirectory.appendingPathComponent("config")
        themesURL = dataDirectory.appendingPathComponent("themes", isDirectory: true)
        try? FileManager.default.createDirectory(at: themesURL, withIntermediateDirectories: true)
        reload()
        // Polling the few files is simpler than file events, and also catches editors that replace the
        // file on save, and the system switching between light and dark.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.reloadIfChanged() }
    }

    private static var systemIsDark: Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    private func currentSignature() -> String {
        let manager = FileManager.default
        func stamp(_ url: URL) -> String {
            let date = (try? manager.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
            return "\(url.lastPathComponent)@\(date?.timeIntervalSince1970 ?? 0)"
        }
        let files = themeFiles().map(stamp).joined(separator: ",")
        return "\(stamp(configURL))|\(files)|\(Self.systemIsDark)"
    }

    private func themeFiles() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: themesURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    func reloadIfChanged() {
        if currentSignature() != signature { reload() }
    }

    func reload() {
        signature = currentSignature()
        let configText = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        let (config, configIssues) = AppearanceConfig.parse(configText)
        var found: [Issue] = configIssues.map { Issue(file: "config", issue: $0) }

        var themeTexts: [(name: String, text: String, isBuiltIn: Bool)] = []
        for url in themeFiles() {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            themeTexts.append((url.lastPathComponent, text, false))
        }
        // A file named like a built-in theme takes its place, as a user theme does in Ghostty.
        let builtIns = BuiltInTheme.all.filter { builtIn in !themeTexts.contains { $0.name == builtIn.name } }
        themeTexts.insert(contentsOf: builtIns.map { ($0.name, $0.text, true) }, at: 0)
        entries = themeTexts.map { Entry(name: $0.name, theme: Theme.parse($0.text).0, isBuiltIn: $0.isBuiltIn) }

        let wanted = config.themeName(dark: Self.systemIsDark)
        let chosen = themeTexts.first { $0.name == wanted }
        if chosen == nil {
            let lines = configText.components(separatedBy: "\n")
            let index = lines.lastIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("theme") } ?? 0
            found.append(Issue(file: "config", issue: ConfigIssue(
                line: index + 1, text: lines.indices.contains(index) ? lines[index] : "", problem: .missingTheme
            )))
        }
        let used = chosen ?? themeTexts[0]
        let (theme, themeIssues) = Theme.parse(used.text)
        found += themeIssues.map { Issue(file: used.name, issue: $0) }

        currentName = used.name
        issues = found
        journal = Journal(theme: theme, config: config)
        applyAppearance()
    }

    /// Menus, scroll bars and pickers follow the theme's paper, not the system setting. The first load
    /// runs before NSApp exists, so the window applies it again when it appears.
    func applyAppearance() {
        NSApp?.appearance = NSAppearance(named: journal.theme.isDark ? .darkAqua : .aqua)
    }

    // MARK: Changing it from the app

    func select(_ name: String) {
        let text = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        write(AppearanceConfig.setting(theme: name, dark: Self.systemIsDark, in: text), to: configURL)
        reload()
    }

    /// Copies the theme in use into the folder under a free name and switches to the copy.
    func duplicateCurrent() {
        let text: String
        if let builtIn = BuiltInTheme.all.first(where: { $0.name == currentName }),
           !FileManager.default.fileExists(atPath: themesURL.appendingPathComponent(currentName).path) {
            text = builtIn.text
        } else {
            text = (try? String(contentsOf: themesURL.appendingPathComponent(currentName), encoding: .utf8)) ?? ""
        }
        var name = L("My %@", currentName)
        var number = 2
        while entries.contains(where: { $0.name == name }) {
            name = L("My %@", currentName) + " \(number)"
            number += 1
        }
        write(text, to: themesURL.appendingPathComponent(name))
        select(name)
    }

    func revealFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([themesURL])
    }

    func openConfig() {
        if !FileManager.default.fileExists(atPath: configURL.path) {
            write("theme = \(currentName)\n", to: configURL)
        }
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        let editor = NSWorkspace.shared.urlForApplication(toOpen: configURL) ?? textEdit
        NSWorkspace.shared.open([configURL], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    private func write(_ text: String, to url: URL) {
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
