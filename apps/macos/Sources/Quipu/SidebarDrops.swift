import SwiftUI
import UniformTypeIdentifiers
import TodoCore

/// Noted as the drag starts: a row under the drag has to say what a drop would do before the dragged
/// text can be read.
enum Dragged: Equatable {
    case tasks([ID])
    case lists([ID])
    case groups([ID])

    var payload: String {
        switch self {
        case .tasks(let ids): "todo-task:" + ids.joined(separator: ",")
        case .lists(let ids): "todo-list:" + ids.joined(separator: ",")
        case .groups(let ids): "todo-group:" + ids.joined(separator: ",")
        }
    }

    init?(payload: String) {
        let parts = payload.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let ids = parts[1].components(separatedBy: ",")
        switch parts[0] {
        case "todo-task": self = .tasks(ids)
        case "todo-list": self = .lists(ids)
        case "todo-group": self = .groups(ids)
        default: return nil
        }
    }
}

enum RowZone {
    case above, middle, below
}

enum SidebarDrop: Equatable {
    case ontoList(Container)
    case intoGroup(ID?)
    case insert(group: ID?, index: Int)
    case stack(onto: ID)
}

struct SidebarDropDelegate: DropDelegate {
    let model: AppModel
    let key: String
    let length: CGFloat
    var across = false
    var opens: ID?
    let answer: (Dragged, RowZone) -> SidebarDrop?

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) {
        guard let group = opens, case .lists = model.dragging else { return }
        model.springOpen?.cancel()
        model.springOpen = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            withAnimation(.fold) { model.store.setGroupExpanded(group, true) }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let drop = proposal(info)
        model.showDrop(drop, from: key)
        guard let drop else { return DropProposal(operation: .forbidden) }
        if case .ontoList(let container) = drop, container.smartKey != nil { return DropProposal(operation: .copy) }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        model.springOpen?.cancel()
        model.showDrop(nil, from: key)
    }

    func performDrop(info: DropInfo) -> Bool {
        model.springOpen?.cancel()
        model.showDrop(nil, from: key)
        guard let drop = proposal(info), let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let dragged = (object as? String).flatMap(Dragged.init(payload:)) else { return }
            DispatchQueue.main.async { model.drop(dragged, on: drop) }
        }
        return true
    }

    private func proposal(_ info: DropInfo) -> SidebarDrop? {
        let at = (across ? info.location.x : info.location.y) / max(length, 1)
        return model.dragging.flatMap { answer($0, at < 0.3 ? .above : at > 0.7 ? .below : .middle) }
    }
}

struct DrawerSpring: DropDelegate {
    let model: AppModel

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) {
        model.springOpen?.cancel()
        model.springOpen = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            model.panes.drawerOpen = true
        }
    }

    func dropExited(info: DropInfo) {
        model.springOpen?.cancel()
    }

    func performDrop(info: DropInfo) -> Bool {
        false
    }
}

struct DropHint: View {
    let text: String
    var compact = false
    @Environment(\.journal) private var journal

    var body: some View {
        Text(text)
            .font(.system(size: compact ? 10 : 11, weight: .semibold))
            .foregroundStyle(journal.onAccent)
            .lineLimit(1)
            .padding(.horizontal, compact ? 6 : 8)
            .frame(height: compact ? 18 : 20)
            .background(Capsule().fill(journal.inkBlue))
            .allowsHitTesting(false)
    }
}

extension View {
    func dropOutline(_ shown: Bool, _ shape: some InsettableShape) -> some View {
        modifier(DropOutline(shown: shown, shape: shape))
    }
}

private struct DropOutline<Outline: InsettableShape>: ViewModifier {
    let shown: Bool
    let shape: Outline
    @Environment(\.journal) private var journal

    func body(content: Content) -> some View {
        content.overlay {
            if shown { shape.strokeBorder(journal.inkBlue, style: StrokeStyle(lineWidth: 1.6, dash: [4, 3])) }
        }
    }
}

struct InsertionLine: View {
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 0) {
            Circle().strokeBorder(journal.inkBlue, lineWidth: 2).frame(width: 7, height: 7)
            Rectangle().fill(journal.inkBlue).frame(height: 2)
        }
        .frame(height: 7)
        .allowsHitTesting(false)
    }
}
