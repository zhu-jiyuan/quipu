import Foundation

/// A colour written as `#rrggbb`.
public struct RGB: Hashable, Sendable, ExpressibleByIntegerLiteral {
    public var value: UInt32

    public init(_ value: UInt32) { self.value = value & 0xFF_FFFF }
    public init(integerLiteral value: UInt32) { self.init(value) }

    /// Accepts `#rrggbb` and, as Ghostty does, `rrggbb`.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(value)
    }

    public var red: Double { Double((value >> 16) & 0xFF) / 255 }
    public var green: Double { Double((value >> 8) & 0xFF) / 255 }
    public var blue: Double { Double(value & 0xFF) / 255 }

    /// WCAG relative luminance, 0 for black and 1 for white.
    public var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio, from 1 for the same colour to 21 for black on white.
    public func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// `fraction` of the way from this colour to `other`.
    public func mixed(with other: RGB, _ fraction: Double) -> RGB {
        func channel(_ shift: UInt32) -> UInt32 {
            let a = Double((value >> shift) & 0xFF), b = Double((other.value >> shift) & 0xFF)
            return UInt32((a + (b - a) * fraction).rounded()) << shift
        }
        return RGB(channel(16) | channel(8) | channel(0))
    }
}

public enum Paper: String, CaseIterable, Sendable {
    case grid, dot, ruled, plain
}

/// What a theme file sets. Keys Ghostty knows keep Ghostty's meaning, so a Ghostty theme file works as it
/// is; `paper*` and `sticker*` are this app's own. A key a file leaves out keeps the value here, which is
/// plain paper without stickers: a Ghostty theme gets its colours and nothing else.
public struct Theme: Equatable, Sendable {
    public var background: RGB = 0xF4F2EC
    public var foreground: RGB = 0x2F2C28
    public var cursorColor: RGB = 0x2F4F9F
    public var selectionBackground: RGB = 0xFDFCF8
    public var selectionForeground: RGB = 0x2F2C28
    public var palette: [Int: RGB] = [1: 0xE08F86, 2: 0xCFDCC4, 3: 0xF6E3A1, 4: 0xC9D6E8, 5: 0xF0C4BD]
    public var paper = Paper.plain
    public var paperSize = 20.0
    public var paperLineColor: RGB = 0xDBE2EA
    public var paperMarginColor: RGB?
    public var stickers = false
    public var stickerBorder: RGB = 0xFDFCF8

    public init() {}

    public var isDark: Bool { background.luminance < 0.35 }

    /// The cursor colour as text: pulled toward the foreground until it reads on the background, since a
    /// theme that leaves the cursor out keeps the dark default even on dark paper.
    public var accent: RGB {
        (0...10).lazy.map { cursorColor.mixed(with: foreground, Double($0) / 10) }
            .first { $0.contrast(with: background) >= 4.5 } ?? foreground
    }

    /// Secondary text: between ink and paper, so it reads on any theme.
    public var muted: RGB { foreground.mixed(with: background, 0.38) }

    /// Sticker colours sit in palette slots 1 to 5.
    public func color(_ sticker: Sticker.Color) -> RGB {
        let slot: Int
        switch sticker {
        case .coral: slot = 1
        case .sage: slot = 2
        case .butter: slot = 3
        case .blue: slot = 4
        case .pink: slot = 5
        }
        return palette[slot] ?? Theme().palette[slot]!
    }

    public static func parse(_ text: String) -> (Theme, [ConfigIssue]) {
        var theme = Theme()
        let issues = ConfigLine.each(in: text) { key, value in
            func color() throws -> RGB {
                guard let rgb = RGB(hex: value) else { throw ConfigIssue.Problem.invalidColor }
                return rgb
            }
            switch key {
            case "background": theme.background = try color()
            case "foreground": theme.foreground = try color()
            case "cursor-color": theme.cursorColor = try color()
            case "selection-background": theme.selectionBackground = try color()
            case "selection-foreground": theme.selectionForeground = try color()
            case "palette":
                let parts = value.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2, let index = Int(parts[0]), (0...255).contains(index) else {
                    throw ConfigIssue.Problem.invalidPalette
                }
                guard let rgb = RGB(hex: parts[1]) else { throw ConfigIssue.Problem.invalidColor }
                theme.palette[index] = rgb
            case "paper":
                guard let paper = Paper(rawValue: value) else {
                    throw ConfigIssue.Problem.invalidChoice(Paper.allCases.map(\.rawValue))
                }
                theme.paper = paper
            case "paper-size":
                guard let size = Double(value), (8...64).contains(size) else { throw ConfigIssue.Problem.invalidNumber }
                theme.paperSize = size
            case "paper-line-color": theme.paperLineColor = try color()
            case "paper-margin-color": theme.paperMarginColor = try color()
            case "stickers": theme.stickers = try ConfigLine.bool(value)
            case "sticker-border": theme.stickerBorder = try color()
            default: break  // Other Ghostty keys, such as cursor-text, mean nothing here.
            }
        }
        return (theme, issues)
    }
}

/// The `config` file next to the themes folder: which theme to use and the fonts.
public struct AppearanceConfig: Equatable, Sendable {
    public var lightTheme = BuiltInTheme.journal.name
    /// Nil uses the light theme in dark mode too.
    public var darkTheme: String?
    /// Tried in order; later families supply the characters earlier ones lack, such as Chinese.
    public var fontFamilies: [String] = []
    public var titleFontFamilies: [String] = []
    public var fontSize = 13.0

    public init() {}

    public func themeName(dark: Bool) -> String {
        dark ? (darkTheme ?? lightTheme) : lightTheme
    }

    public static func parse(_ text: String) -> (AppearanceConfig, [ConfigIssue]) {
        var config = AppearanceConfig()
        let issues = ConfigLine.each(in: text) { key, value in
            switch key {
            case "theme":
                guard let pair = parseTheme(value) else { throw ConfigIssue.Problem.invalidTheme }
                config.lightTheme = pair.0
                config.darkTheme = pair.1
            // An empty value clears the list, as in Ghostty.
            case "font-family":
                if value.isEmpty { config.fontFamilies = [] } else { config.fontFamilies.append(value) }
            case "title-font-family":
                if value.isEmpty { config.titleFontFamilies = [] } else { config.titleFontFamilies.append(value) }
            case "font-size":
                guard let size = Double(value), (8...40).contains(size) else { throw ConfigIssue.Problem.invalidNumber }
                config.fontSize = size
            default: break
            }
        }
        return (config, issues)
    }

    /// `Name`, or `light:Name,dark:Other`.
    private static func parseTheme(_ value: String) -> (String, String?)? {
        guard value.contains("light:") || value.contains("dark:") else {
            return value.isEmpty ? nil : (value, nil)
        }
        var light: String?, dark: String?
        for part in value.split(separator: ",") {
            let pair = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, !pair[1].isEmpty else { return nil }
            switch pair[0] {
            case "light": light = pair[1]
            case "dark": dark = pair[1]
            default: return nil
            }
        }
        guard let light = light ?? dark else { return nil }
        return (light, dark)
    }

    /// `text` with its theme line set to `name` for one appearance, keeping every other line. A config
    /// with one theme for both appearances keeps one.
    public static func setting(theme name: String, dark: Bool, in text: String) -> String {
        let current = parse(text).0
        let value: String
        if let darkTheme = current.darkTheme {
            value = dark ? "light:\(current.lightTheme),dark:\(name)" : "light:\(name),dark:\(darkTheme)"
        } else {
            value = name
        }
        var lines = text.components(separatedBy: "\n")
        if let index = lines.lastIndex(where: { ConfigLine.key(of: $0) == "theme" }) {
            lines[index] = "theme = \(value)"
        } else {
            if lines.last == "" { lines.removeLast() }
            lines.append("theme = \(value)")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

/// A line that was skipped, with its 1-based number for the person editing the file.
public struct ConfigIssue: Error, Equatable, Sendable {
    public enum Problem: Error, Equatable, Sendable {
        case notKeyValue
        case invalidColor
        case invalidNumber
        case invalidPalette
        case invalidTheme
        case invalidBool
        case invalidChoice([String])
        /// No built-in theme or file in the themes folder has this name.
        case missingTheme
    }

    public var line: Int
    public var text: String
    public var problem: Problem

    public init(line: Int, text: String, problem: Problem) {
        self.line = line
        self.text = text
        self.problem = problem
    }
}

/// Ghostty's syntax: `key = value` per line, `#` starts a comment line, values may be quoted.
enum ConfigLine {
    static func each(in text: String, _ apply: (String, String) throws -> Void) -> [ConfigIssue] {
        var issues: [ConfigIssue] = []
        for (index, raw) in text.components(separatedBy: .newlines).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let equals = line.firstIndex(of: "=") else {
                issues.append(ConfigIssue(line: index + 1, text: line, problem: .notKeyValue))
                continue
            }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            do {
                try apply(key, value)
            } catch let problem as ConfigIssue.Problem {
                issues.append(ConfigIssue(line: index + 1, text: line, problem: problem))
            } catch {}
        }
        return issues
    }

    static func key(of line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("#"), let equals = trimmed.firstIndex(of: "=") else { return nil }
        return trimmed[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
    }

    static func bool(_ value: String) throws -> Bool {
        switch value {
        case "true": return true
        case "false": return false
        default: throw ConfigIssue.Problem.invalidBool
        }
    }
}

/// Themes that ship with the app. They are theme files like any other, so duplicating one gives the
/// person a file to edit.
public struct BuiltInTheme: Sendable {
    public let name: String
    public let text: String

    public static let all = [journal, notebookPaper]

    public static let journal = BuiltInTheme(name: "Journal", text: """
        # Journal: the default theme. Grid paper with stickers.
        background = #f4f2ec
        foreground = #2f2c28
        cursor-color = #2f4f9f
        selection-background = #fdfcf8
        selection-foreground = #2f2c28

        # Sticker colours: 1 coral, 2 sage, 3 butter, 4 blue, 5 pink
        palette = 1=#e08f86
        palette = 2=#cfdcc4
        palette = 3=#f6e3a1
        palette = 4=#c9d6e8
        palette = 5=#f0c4bd

        paper = grid
        paper-size = 20
        paper-line-color = #dbe2ea
        stickers = true
        sticker-border = #fdfcf8

        """)

    /// A Ghostty theme with ruled paper added.
    public static let notebookPaper = BuiltInTheme(name: "Notebook Paper", text: """
        palette = 0=#073642
        palette = 1=#dc322f
        palette = 2=#859900
        palette = 3=#b58900
        palette = 4=#268bd2
        palette = 5=#d33682
        palette = 6=#2aa198
        palette = 7=#bbb5a2
        palette = 8=#002b36
        palette = 9=#cb4b16
        palette = 10=#586e75
        palette = 11=#657b83
        palette = 12=#839496
        palette = 13=#6c71c4
        palette = 14=#93a1a1
        palette = 15=#f4f2ec
        background = #f4f2ec
        foreground = #2f2c28
        cursor-color = #2f4f9f
        cursor-text = #f4f2ec
        selection-background = #e4dfd2
        selection-foreground = #2f2c28

        paper = ruled
        paper-size = 24
        paper-line-color = #c9d6e8
        paper-margin-color = #e08f86

        """)
}
