import SwiftUI
import TodoCore

enum Memory: Hashable {
    case recap(ID)
    case list(ID)
}

struct MemoriesSheet: View {
    let model: AppModel
    @State private var making = false
    @State private var selection: Memory?
    @State private var poster: CGImage?
    @State private var toast: String?
    @Environment(\.journal) private var journal
    @Environment(\.dismiss) private var dismiss

    private var store: TodoStore { model.store }

    private struct Entry: Identifiable {
        let memory: Memory
        let date: Date
        var id: Memory { memory }
    }

    private var entries: [Entry] {
        let kept = store.state.keptRecaps.values.map { Entry(memory: .recap($0.id), date: $0.keptAt) }
        let lists = store.state.archivedLists.map { Entry(memory: .list($0.id), date: $0.archivedAt!) }
        return (kept + lists).sorted { $0.date > $1.date }
    }

    var body: some View {
        Group {
            if making {
                RecapMaker(model: model, say: say, back: { making = false }) { id in
                    making = false
                    selection = .recap(id)
                    say(L("Kept in Memories"))
                }
            } else {
                timeline
            }
        }
        .frame(width: 1060, height: 790)
        .background(PaperBackground())
        .overlay(alignment: .bottom) { SheetToast(text: toast) }
        .onAppear {
            if let shown = model.shownMemory { selection = shown }
            model.shownMemory = nil
            store.markMemoriesSeen()
        }
    }

    private var timeline: some View {
        let entries = entries
        let current = selection.flatMap { picked in entries.contains { $0.memory == picked } ? picked : nil } ?? entries.first?.memory
        return HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text(L("By when each came in, the latest first."))
                            .font(.system(size: 13))
                            .foregroundStyle(journal.muted)
                        Spacer()
                        Button { making = true } label: { Label(L("Make a receipt"), systemImage: "receipt") }
                            .buttonStyle(.borderedProminent)
                            .tint(journal.inkBlue)
                            .testID("memories-make")
                    }
                    ForEach(months(entries), id: \.title) { month in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(month.title).font(journal.title(16))
                                Text("\(month.entries.count)").font(.system(size: 12)).foregroundStyle(journal.muted)
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                                ForEach(month.entries) { card($0.memory, selected: $0.memory == current) }
                            }
                        }
                    }
                    if entries.isEmpty {
                        VStack(spacing: 14) {
                            Image(systemName: "archivebox").font(.system(size: 40)).foregroundStyle(journal.muted)
                            Text(L("Memories keep what was done. Make a receipt of a stretch of days, or put a finished list away from its right-click menu."))
                                .font(journal.title(16))
                                .foregroundStyle(journal.muted)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 380)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 140)
                    }
                }
                .padding(26)
            }
            .scrollIndicators(.never)
            detail(current)
                .frame(width: 384)
                .background(journal.card)
                .overlay(alignment: .leading) { Rectangle().fill(journal.ink.opacity(0.1)).frame(width: 1) }
        }
        .testID("memories-sheet")
    }

    private func months(_ entries: [Entry]) -> [(title: String, entries: [Entry])] {
        let thisYear = store.calendar.component(.year, from: store.now())
        var result: [(title: String, entries: [Entry])] = []
        for entry in entries {
            let sameYear = store.calendar.component(.year, from: entry.date) == thisYear
            let title = entry.date.formatted(sameYear ? .dateTime.month(.abbreviated) : .dateTime.year().month(.abbreviated))
            if result.last?.title == title { result[result.count - 1].entries.append(entry) } else { result.append((title, [entry])) }
        }
        return result
    }

    private func content(_ kept: KeptRecap) -> RecapContent? {
        try? JSONDecoder().decode(RecapContent.self, from: Data(kept.content.utf8))
    }

    private func summary(_ list: TaskList) -> String {
        let tasks = store.state.tasks(inList: list.id)
        let open = tasks.filter { !$0.isCompleted }.count
        if tasks.isEmpty { return L("No tasks") }
        return open == 0 ? L("%d tasks, all done", tasks.count) : L("%d tasks, %d not done", tasks.count, open)
    }

    @ViewBuilder private func card(_ memory: Memory, selected: Bool) -> some View {
        let (title, line) = cardText(memory)
        Button { selection = memory } label: {
            HStack(spacing: 12) {
                switch memory {
                case .recap: ReceiptThumbnail()
                case .list(let id):
                    if let list = store.state.lists[id] {
                        StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 28, tilt: stickerTilt(id))
                            .frame(width: 36)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(journal.title(15)).foregroundStyle(journal.ink).lineLimit(1)
                    Text(line).font(.system(size: 11.5)).foregroundStyle(journal.muted).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 70)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(journal.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? journal.inkBlue : .clear, lineWidth: 1.8))
            .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .testID("memory-\(title)")
    }

    private func cardText(_ memory: Memory) -> (String, String) {
        switch memory {
        case .recap(let id):
            guard let kept = store.state.keptRecaps[id], let content = content(kept) else { return ("", "") }
            return (content.title, "\(content.range) · \(L("%d done", content.total))")
        case .list(let id):
            guard let list = store.state.lists[id], let at = list.archivedAt else { return ("", "") }
            return (list.title, summary(list) + " · " + L("Put away %@", at.formatted(.dateTime.month(.abbreviated).day())))
        }
    }

    private func detail(_ memory: Memory?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Memories")).font(journal.title(28))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(journal.muted) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help(L("Close"))
                    .testID("memories-close")
            }
            .padding([.horizontal, .top], 22)
            .padding(.bottom, 14)
            switch memory {
            case .recap(let id): recapDetail(id)
            case .list(let id): listDetail(id)
            case nil: Spacer()
            }
        }
    }

    @ViewBuilder private func recapDetail(_ id: ID) -> some View {
        if let kept = store.state.keptRecaps[id], let content = content(kept) {
            ScrollView {
                ReceiptView(content: content, parts: content.screenParts)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Kept %@", kept.keptAt.formatted(date: .abbreviated, time: .shortened)))
                    .font(.system(size: 12))
                    .foregroundStyle(journal.muted)
                ReceiptButtons(content: content, poster: poster, say: say)
                Button(L("Delete this receipt")) {
                    store.deleteKeptRecap(id)
                    say(L("Receipt deleted. ⌘Z brings it back."))
                }
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(journal.alert)
            }
            .padding(22)
            .task(id: id) { poster = PosterView.picture(of: content, journal: journal) }
        }
    }

    @ViewBuilder private func listDetail(_ id: ID) -> some View {
        if let list = store.state.lists[id] {
            let tasks = store.state.tasks(inList: id)
            let open = tasks.filter { !$0.isCompleted }.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
            let done = tasks.filter(\.isCompleted).sorted { ($0.completedAt!, $0.id) > ($1.completedAt!, $1.id) }
            HStack(alignment: .top, spacing: 12) {
                StickerView(shape: list.sticker.shape, color: journal.sticker(list.sticker.color), size: 40, tilt: stickerTilt(id))
                VStack(alignment: .leading, spacing: 4) {
                    Text(list.title).font(journal.title(22)).lineLimit(2)
                    Text(summary(list)).font(.system(size: 12)).foregroundStyle(journal.muted)
                    if let group = list.groupID.flatMap({ store.state.groups[$0] }) {
                        Label(L("Was in “%@”", group.name), systemImage: "folder")
                            .font(.system(size: 12))
                            .foregroundStyle(journal.muted)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(open + done) { task in
                        HStack(spacing: 10) {
                            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(task.isCompleted ? journal.sticker(list.sticker.color) : journal.muted)
                            Text(task.title)
                                .strikethrough(task.isCompleted)
                                .foregroundStyle(task.isCompleted ? journal.muted : journal.ink)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 13.5))
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(journal.ink.opacity(0.08)).frame(height: 1) }
                    }
                }
                .padding(.horizontal, 22)
            }
            .scrollIndicators(.never)
            VStack(alignment: .leading, spacing: 10) {
                Text(L("In Memories a list can only be read. Put it back to change it; it returns where it was."))
                    .font(.system(size: 12))
                    .foregroundStyle(journal.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Button(L("Back to the sidebar")) { restore(list) }
                        .buttonStyle(.borderedProminent)
                        .tint(journal.inkBlue)
                        .controlSize(.large)
                        .testID("memory-restore")
                    Button(L("Delete…")) { model.deleteLists([id]) }
                        .buttonStyle(.plain)
                        .foregroundStyle(journal.alert)
                }
            }
            .padding(22)
        }
    }

    private func restore(_ list: TaskList) {
        let group = list.groupID.flatMap { store.state.groups[$0] }
        store.restoreList(list.id)
        say(group.map { L("“%@” is back in “%@”", list.title, $0.name) } ?? L("“%@” is back in the sidebar", list.title))
    }

    private func say(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if toast == text { toast = nil }
        }
    }
}

private struct ReceiptThumbnail: View {
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack(alignment: .top) {
            TornPaper(top: false).fill(journal.paper)
            TornPaper(top: false).stroke(journal.ink.opacity(0.18), lineWidth: 1)
            VStack(spacing: 4) {
                Capsule().fill(journal.ink.opacity(0.35)).frame(width: 16, height: 2.5)
                RoundedRectangle(cornerRadius: 2).fill(journal.sticker(.butter)).frame(width: 20, height: 7)
                Capsule().fill(journal.ink.opacity(0.2)).frame(width: 18, height: 2)
                Capsule().fill(journal.ink.opacity(0.2)).frame(width: 12, height: 2)
            }
            .padding(.top, 7)
        }
        .frame(width: 32, height: 44)
        .rotationEffect(journal.tilt(-4))
        .frame(width: 36)
    }
}

struct MemoryPocket: View {
    let unseen: Int
    @State private var hovering = false
    @State private var drops = 0
    @Environment(\.journal) private var journal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lift = hovering && !reduceMotion
        ZStack(alignment: .bottom) {
            StickerView(shape: .heart, color: journal.sticker(.pink), size: 13, tilt: lift ? -22 : -12)
                .offset(x: lift ? -9 : -7, y: lift ? -19 : -14)
            slip
                .rotationEffect(journal.tilt(lift ? 15 : 9))
                .offset(x: lift ? 7 : 5, y: lift ? -14 : -9)
                .keyframeAnimator(initialValue: CGFloat.zero, trigger: drops) { content, fall in
                    content.offset(y: fall)
                } keyframes: { _ in
                    KeyframeTrack {
                        LinearKeyframe(-30, duration: 0.001)
                        SpringKeyframe(0, spring: Spring(duration: 0.5, bounce: 0.2))
                    }
                }
            front
                .keyframeAnimator(initialValue: CGFloat(1), trigger: drops) { content, squash in
                    content.scaleEffect(x: 2 - squash, y: squash, anchor: .bottom)
                } keyframes: { _ in
                    KeyframeTrack {
                        LinearKeyframe(1, duration: 0.2)
                        CubicKeyframe(0.84, duration: 0.08)
                        SpringKeyframe(1, spring: .bouncy)
                    }
                }
        }
        .frame(width: 34, height: 20, alignment: .bottom)
        .rotationEffect(.degrees(lift ? -4 : 0), anchor: .bottom)
        .scaleEffect(lift ? 1.06 : 1, anchor: .bottom)
        .overlay(alignment: .topTrailing) {
            if unseen > 0 {
                CountBadge(count: unseen)
                    .offset(x: 9, y: -15)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.55), value: lift)
        .animation(.spring(response: 0.35, dampingFraction: 0.55), value: unseen)
        .onHover { hovering = $0 }
        .onChange(of: unseen) { old, new in
            if new > old, !reduceMotion { drops += 1 }
        }
    }

    private var front: some View {
        ZStack(alignment: .bottom) {
            if journal.stickers {
                PocketShape()
                    .stroke(journal.stickerBorder, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                    .shadow(color: .black.opacity(0.25), radius: 1.2, y: 1)
            }
            PocketShape().fill(journal.kraft)
            Capsule().fill(journal.card.opacity(0.45)).frame(width: 18, height: 1.2).offset(y: -5)
        }
        .frame(width: 30, height: 17)
    }

    private var slip: some View {
        ZStack(alignment: .top) {
            TornPaper(top: true, tooth: 4, depth: 2).fill(journal.card).shadow(color: .black.opacity(0.22), radius: 1, y: 0.6)
            VStack(alignment: .leading, spacing: 2.2) {
                ForEach([0.8, 0.55, 0.7, 0.45], id: \.self) { width in
                    Capsule().fill(journal.muted.opacity(0.55)).frame(width: 9 * width, height: 1.3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 3)
            .padding(.top, 5)
        }
        .frame(width: 15, height: 22)
    }
}

private struct PocketShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.height * 0.32
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.44))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
