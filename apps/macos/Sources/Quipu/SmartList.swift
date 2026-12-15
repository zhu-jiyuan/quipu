import SwiftUI
import TodoCore

struct SmartList {
    let container: Container
    let title: String
    let icon: String
    let color: Sticker.Color

    static let all = [
        SmartList(container: .myDay, title: L("My Day"), icon: "sun.max", color: .butter),
        SmartList(container: .important, title: L("Important"), icon: "star", color: .pink),
        SmartList(container: .planned, title: L("Planned"), icon: "calendar", color: .blue),
        SmartList(container: .all, title: L("All"), icon: "infinity", color: .coral),
        SmartList(container: .completed, title: L("Completed"), icon: "checkmark", color: .sage),
    ]

    static func of(_ container: Container) -> SmartList? {
        all.first { $0.container == container }
    }

    static var builtIn: [(title: String, key: String)] {
        all.map { ($0.title, $0.container.smartKey ?? "") } + [(L("Tasks"), Queries.inboxKey)]
    }
}

extension TaskList {
    var displayTitle: String { isInbox ? L("Tasks") : title }
}

struct InboxSticker: View {
    let size: CGFloat
    var tilt = stickerTilt("tray", range: 5)

    var body: some View {
        IconSticker(symbol: "tray", color: TaskList.inboxSticker.color, size: size, tilt: tilt)
    }
}
