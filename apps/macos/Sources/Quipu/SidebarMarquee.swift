import AppKit
import SwiftUI
import TodoCore

struct Marquee: ViewModifier {
    static let space = "sidebar-marquee"
    let model: AppModel
    @State private var frames: [SidebarItem: CGRect] = [:]
    @State private var area: CGRect?
    @State private var kept: Set<SidebarItem> = []
    @Environment(\.journal) private var journal

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { model.clearPicked() }
                    .gesture(drag)
            }
            .overlay(alignment: .topLeading) {
                if let area {
                    let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
                    shape.fill(journal.inkBlue.opacity(0.08))
                        .overlay(shape.strokeBorder(journal.inkBlue.opacity(0.6), lineWidth: 1))
                        .frame(width: area.width, height: area.height)
                        .offset(x: area.minX, y: area.minY)
                        .allowsHitTesting(false)
                }
            }
            .onPreferenceChange(PickFrames.self) { frames = $0 }
            .coordinateSpace(name: Self.space)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { drag in
                if area == nil { kept = NSApp.currentEvent?.modifierFlags.contains(.command) == true ? model.picked : [] }
                let rect = CGRect(
                    x: min(drag.startLocation.x, drag.location.x), y: min(drag.startLocation.y, drag.location.y),
                    width: abs(drag.location.x - drag.startLocation.x), height: abs(drag.location.y - drag.startLocation.y)
                )
                area = rect
                let touched = frames.filter { $0.value.intersects(rect) }
                    .sorted { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }
                model.pick(touched.map(\.key), adding: kept)
            }
            .onEnded { _ in area = nil }
    }
}

struct PickFrames: PreferenceKey {
    static let defaultValue: [SidebarItem: CGRect] = [:]

    static func reduce(value: inout [SidebarItem: CGRect], nextValue: () -> [SidebarItem: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func pickFrame(_ item: SidebarItem?) -> some View {
        background {
            if let item {
                GeometryReader { proxy in
                    Color.clear.preference(key: PickFrames.self, value: [item: proxy.frame(in: .named(Marquee.space))])
                }
            }
        }
    }
}
