import SwiftUI

extension View {
    func testID(_ id: String, value: String? = nil) -> some View {
        #if DEBUG
        accessibilityIdentifier(id).modifier(OnScreen(id: id, value: value))
        #else
        accessibilityIdentifier(id)
        #endif
    }
}

#if DEBUG
@MainActor
enum TestRegistry {
    struct Entry {
        var frame: CGRect = .zero
        var value: String?
        var shown = 0
    }

    static var entries: [String: Entry] = [:]

    static func visible(_ id: String) -> Entry? {
        entries[id].flatMap { $0.shown > 0 ? $0 : nil }
    }
}

private struct OnScreen: ViewModifier {
    let id: String
    let value: String?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                TestRegistry.entries[id, default: .init()].frame = frame
            }
            .onAppear {
                TestRegistry.entries[id, default: .init()].shown += 1
                TestRegistry.entries[id]?.value = value
            }
            .onChange(of: value) { _, new in TestRegistry.entries[id]?.value = new }
            .onChange(of: id) { old, new in
                let moved = TestRegistry.entries[old]
                if let shown = moved?.shown { TestRegistry.entries[old]?.shown = max(0, shown - 1) }
                TestRegistry.entries[new, default: .init()].shown += 1
                TestRegistry.entries[new]?.value = value
                TestRegistry.entries[new]?.frame = moved?.frame ?? .zero
            }
            .onDisappear {
                if let shown = TestRegistry.entries[id]?.shown { TestRegistry.entries[id]?.shown = max(0, shown - 1) }
            }
    }
}
#endif
