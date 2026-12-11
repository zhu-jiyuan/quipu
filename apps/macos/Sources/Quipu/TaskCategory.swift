import SwiftUI

enum TaskCategory: String, CaseIterable {
    case blue = "Blue category"
    case green = "Green category"
    case orange = "Orange category"
    case purple = "Purple category"
    case red = "Red category"
    case yellow = "Yellow category"

    var color: Color {
        switch self {
        case .blue: return .blue
        case .green: return .green
        case .orange: return .orange
        case .purple: return .purple
        case .red: return .red
        case .yellow: return .yellow
        }
    }

    static func color(for name: String) -> Color {
        TaskCategory(rawValue: name)?.color ?? .secondary
    }

    static func displayName(_ name: String) -> String {
        TaskCategory(rawValue: name) != nil ? L(name) : name
    }
}
