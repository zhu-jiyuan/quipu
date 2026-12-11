import AppKit
import SwiftUI
import TodoCore

@MainActor @Observable
final class ReceiptMotion {
    var feed = 1.0
    var printing = false
    var counted = 1.0
    var grown = true
    var stamped = true
    var shake = 0
    var confetti: Date?
    var titled = true
    var typed = Int.max
    @ObservationIgnored private var started = Date.distantPast
    @ObservationIgnored private var still = false
    @ObservationIgnored private var timeline: Task<Void, Never>?
    @ObservationIgnored private var typing: Task<Void, Never>?

    func play(still: Bool) {
        timeline?.cancel()
        typing?.cancel()
        self.still = still
        titled = false
        typed = 0
        guard !still else { return }
        started = Date()
        feed = 0
        counted = 0
        grown = false
        stamped = false
        confetti = nil
        timeline = Task {
            printing = true
            withAnimation(.linear(duration: 1.9)) { feed = 1 }
            await pause(0.65)
            withAnimation(.easeOut(duration: 1.3)) { counted = 1 }
            await pause(0.15)
            grown = true
            await pause(1.1)
            printing = false
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { stamped = true }
            shake += 1
            confetti = Date()
            await pause(3.6)
            confetti = nil
        }
    }

    func reveal(length: Int) {
        typing?.cancel()
        guard !still else {
            titled = true
            typed = length
            return
        }
        typing = Task {
            let wait = 1.15 - Date().timeIntervalSince(started)
            if wait > 0 { await pause(wait) }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { titled = true }
            typed = 0
            while typed < length, !Task.isCancelled {
                await pause(0.034)
                typed += 1
            }
        }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }
}

struct RecapMaker: View {
    let model: AppModel
    let say: (String) -> Void
    let back: () -> Void
    let keep: (ID) -> Void
    @State private var period: RecapPeriod? = .week
    @State private var start: Day
    @State private var end: Day
    @State private var tone = RecapPrompt.Tone.proud
    @State private var variant = 0
    @State private var writing: RecapPrompt.Writing?
    @State private var motion = ReceiptMotion()
    @State private var receiptHeight: CGFloat = 900
    @State private var poster: CGImage?
    @Environment(\.journal) private var journal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, say: @escaping (String) -> Void, back: @escaping () -> Void, keep: @escaping (ID) -> Void) {
        self.model = model
        self.say = say
        self.back = back
        self.keep = keep
        _start = State(initialValue: RecapPeriod.week.start(today: model.currentDay, calendar: model.store.calendar))
        _end = State(initialValue: model.currentDay)
    }

    private var calendar: Calendar { model.store.calendar }

    private var recap: Recap {
        model.queries.recap(from: start, through: end, comparedWith: RecapPeriod.comparison(for: period, start: start, end: end, calendar: calendar))
    }

    private var content: RecapContent {
        RecapContent(store: model.store, today: model.currentDay, recap: recap, period: period, writing: writing, tone: tone, variant: variant)
    }

    var body: some View {
        let content = content
        HStack(spacing: 0) {
            stage(content)
            panel(content)
                .frame(width: 344)
                .background(journal.card)
                .overlay(alignment: .leading) { Rectangle().fill(journal.ink.opacity(0.1)).frame(width: 1) }
        }
        .task(id: "\(period?.rawValue ?? "custom") \(start)…\(end)") { await write() }
        .onChange(of: "\(content.title)|\(content.comment)|\(content.total)|\(content.range)", initial: true) {
            poster = PosterView.picture(of: content, journal: journal)
        }
        .testID("recap-sheet")
    }

    private func stage(_ content: RecapContent) -> some View {
        ScrollView {
            ZStack(alignment: .top) {
                ReceiptView(content: content, parts: content.screenParts, motion: motion)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { receiptHeight = $0 }
                    .modifier(FeedOut(progress: motion.feed, height: receiptHeight + 20))
                    .keyframeAnimator(initialValue: 0.0, trigger: motion.shake) { view, x in
                        view.offset(x: x)
                    } keyframes: { _ in
                        KeyframeTrack {
                            CubicKeyframe(-4, duration: 0.07)
                            CubicKeyframe(4, duration: 0.08)
                            CubicKeyframe(-2, duration: 0.07)
                            CubicKeyframe(0, duration: 0.08)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 40)
                    .clipped()
                    .padding(.top, 64)
                PrinterDevice(motion: motion)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 26)
        }
        .scrollIndicators(.never)
        .overlay { Confetti(start: motion.confetti).allowsHitTesting(false) }
    }

    private func panel(_ content: RecapContent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button(action: back) {
                            Label(L("Memories"), systemImage: "chevron.left").foregroundStyle(journal.inkBlue)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(journal.muted) }
                            .buttonStyle(.plain)
                            .keyboardShortcut(.cancelAction)
                            .help(L("Close"))
                    }
                    Text(L("Make a receipt")).font(journal.title(28))
                }
                section(L("Period")) {
                    FlowRow {
                        ForEach(RecapPeriod.allCases, id: \.self) { choice in
                            Chip(text: Self.name(of: choice), on: period == choice) { pick(choice) }
                                .testID("recap-\(choice.rawValue)")
                        }
                        Chip(text: L("Custom"), on: period == nil) { period = nil }
                    }
                    if period == nil {
                        HStack(spacing: 12) {
                            DatePicker(L("From"), selection: dayBinding($start), in: ...end.date(calendar: calendar, hour: 12), displayedComponents: .date)
                            DatePicker(L("To"), selection: dayBinding($end), in: start.date(calendar: calendar, hour: 12)...model.currentDay.date(calendar: calendar, hour: 12), displayedComponents: .date)
                        }
                        .fixedSize()
                    }
                }
                if writing != nil {
                    section(L("Tone")) {
                        FlowRow {
                            ForEach(RecapPrompt.Tone.allCases, id: \.self) { choice in
                                Chip(text: Self.name(of: choice), on: tone == choice) {
                                    tone = choice
                                    variant = 0
                                    motion.reveal(length: self.content.comment.count)
                                }
                                .testID("recap-tone-\(choice.rawValue)")
                            }
                            Chip(text: L("Another"), on: false) {
                                variant += 1
                                motion.reveal(length: self.content.comment.count)
                            }
                            .testID("recap-again")
                        }
                    }
                }
                section(L("Caption")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(content.caption).font(.system(size: 14)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Button(L("Copy caption")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(content.caption, forType: .string)
                            say(L("Caption copied"))
                        }
                        .controlSize(.small)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(journal.ink.opacity(0.05)))
                }
                section(L("Picture to share")) {
                    if let poster {
                        Image(decorative: poster, scale: PosterView.scale)
                            .resizable()
                            .aspectRatio(3 / 4, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    }
                    ReceiptButtons(content: content, poster: poster, say: say)
                    Text(L("A 1080 × 1440 picture, for Moments or Xiaohongshu. The printed receipt has the full list."))
                        .font(.system(size: 12))
                        .foregroundStyle(journal.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(22)
        }
        .scrollIndicators(.never)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Button { keepReceipt(content) } label: {
                    Label(L("Keep in Memories"), systemImage: "archivebox").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(journal.inkBlue)
                .controlSize(.large)
                .testID("recap-keep")
                Text(L("Only kept receipts stay; looking keeps nothing."))
                    .font(.system(size: 12))
                    .foregroundStyle(journal.muted)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(journal.card)
            .overlay(alignment: .top) { Rectangle().fill(journal.ink.opacity(0.08)).frame(height: 1) }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(journal.muted)
            content()
        }
    }

    private func pick(_ choice: RecapPeriod) {
        period = choice
        start = choice.start(today: model.currentDay, calendar: calendar)
        end = model.currentDay
    }

    private func write() async {
        writing = nil
        variant = 0
        motion.play(still: reduceMotion)
        let recap = recap
        if model.drafter.isReady, !recap.tasks.isEmpty {
            let prompt = RecapPrompt(
                recap: recap, state: model.store.state, calendar: calendar,
                language: usesChinese ? "Simplified Chinese" : "English", periodName: content.name,
                listNames: Dictionary(uniqueKeysWithValues: model.store.state.lists.values.map { ($0.id, $0.displayTitle) })
            )
            let result = try? await model.drafter.writeRecap(prompt)
            guard !Task.isCancelled else { return }
            writing = result
        }
        motion.reveal(length: content.comment.count)
    }

    private func keepReceipt(_ content: RecapContent) {
        guard let data = try? JSONEncoder().encode(content), let json = String(data: data, encoding: .utf8) else { return }
        keep(model.store.keepRecap(json))
    }

    private func dayBinding(_ day: Binding<Day>) -> Binding<Date> {
        Binding(get: { day.wrappedValue.date(calendar: calendar, hour: 12) }, set: { day.wrappedValue = Day($0, calendar: calendar) })
    }

    static func name(of period: RecapPeriod) -> String {
        switch period {
        case .today: return L("Today")
        case .week: return L("This week")
        case .month: return L("This month")
        case .year: return L("This year")
        }
    }

    static func name(of tone: RecapPrompt.Tone) -> String {
        switch tone {
        case .proud: return L("Proud")
        case .humble: return L("Humble")
        case .poetic: return L("Poetic")
        case .wry: return L("Wry")
        }
    }
}

struct ReceiptButtons: View {
    let content: RecapContent
    let poster: CGImage?
    let say: (String) -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                Button { save() } label: { Text(L("Save picture")).frame(maxWidth: .infinity) }
                Button { copy() } label: { Text(L("Copy picture")).frame(maxWidth: .infinity) }
            }
            GridRow {
                if let poster {
                    let picture = Image(decorative: poster, scale: PosterView.scale)
                    ShareLink(item: picture, preview: SharePreview(fileName, image: picture)) {
                        Text(L("Share…")).frame(maxWidth: .infinity)
                    }
                }
                Button { ReceiptPrinter.print(content, journal: journal) } label: { Text(L("Print receipt…")).frame(maxWidth: .infinity) }
                    .keyboardShortcut("p")
            }
        }
        .controlSize(.large)
    }

    private var fileName: String {
        "Quipu \(L("Recap")) · \(content.name) \(content.range).png".replacingOccurrences(of: "/", with: "-")
    }

    private func save() {
        guard let poster, let png = NSBitmapImageRep(cgImage: poster).representation(using: .png, properties: [:]) else { return }
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        var url = folder.appendingPathComponent(fileName)
        var copy = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent(fileName.replacingOccurrences(of: ".png", with: " \(copy).png"))
            copy += 1
        }
        do {
            try png.write(to: url)
            say(L("Saved to Downloads: %@", url.lastPathComponent))
        } catch {
            say(error.localizedDescription)
        }
    }

    private func copy() {
        guard let poster else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: poster, size: PosterView.size)])
        say(L("Picture copied, ready to paste into WeChat"))
    }
}

struct SheetToast: View {
    let text: String?
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack {
            if let text {
                Text(text)
                    .font(.system(size: 13))
                    .foregroundStyle(journal.card)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(journal.ink))
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: text)
    }
}

private struct FeedOut: ViewModifier, Animatable {
    var progress: Double
    let height: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.offset(y: -(1 - (progress * 19).rounded(.down) / 19) * height)
    }
}

private struct PrinterDevice: View {
    let motion: ReceiptMotion
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(journal.card)
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(journal.ink.opacity(0.12), lineWidth: 1.5))
                .shadow(color: .black.opacity(0.12), radius: 0, y: 3)
            Text("QUIPU · " + L("Recap receipt"))
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .tracking(3)
                .foregroundStyle(journal.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, 26)
                .padding(.top, 18)
            let light = Circle().fill(Color(red: 0.37, green: 0.75, blue: 0.45)).frame(width: 10, height: 10)
            Group {
                if motion.printing {
                    TimelineView(.periodic(from: .now, by: 0.12)) { context in
                        light.opacity(Int(context.date.timeIntervalSinceReferenceDate / 0.12) % 2 == 0 ? 0.25 : 1)
                    }
                } else {
                    light
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.trailing, 28)
            .padding(.top, 19)
            Capsule()
                .fill(journal.ink)
                .frame(height: 10)
                .padding(.horizontal, 30)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 16)
        }
        .frame(width: ReceiptView.width + 50, height: 84)
        .accessibilityHidden(true)
    }
}

private struct Confetti: View {
    let start: Date?
    @Environment(\.journal) private var journal

    private struct Piece {
        let x, size, drift, fall, spin, delay, duration: Double
        let shape: Sticker.Shape
        let color: Sticker.Color
    }

    private static let pieces: [Piece] = {
        var seed: UInt64 = 0x51F15
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<30).map { index in
            Piece(x: next(), size: 12 + next() * 12, drift: next() * 160 - 80, fall: 0.75 + next() * 0.4, spin: next() * 1080 - 540,
                  delay: next() * 0.5, duration: 1.8 + next() * 1.3,
                  shape: Sticker.Shape.allCases[index % 5], color: Sticker.Color.allCases[(index * 3) % 5])
        }
    }()

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { context in
            Canvas { canvas, size in
                guard let start else { return }
                let elapsed = context.date.timeIntervalSince(start)
                for piece in Self.pieces {
                    let t = (elapsed - piece.delay) / piece.duration
                    guard t > 0, t < 1 else { continue }
                    let eased = 1 - pow(1 - t, 1.6)
                    let rect = CGRect(x: -piece.size / 2, y: -piece.size / 2, width: piece.size, height: piece.size)
                    var copy = canvas
                    copy.opacity = t > 0.85 ? (1 - t) / 0.15 : 1
                    copy.translateBy(x: piece.x * size.width + piece.drift * eased, y: -30 + eased * size.height * piece.fall)
                    copy.rotate(by: .degrees(piece.spin * eased))
                    let path = StickerShape(kind: piece.shape).path(in: rect)
                    if journal.stickers { copy.stroke(path, with: .color(journal.stickerBorder), lineWidth: 3) }
                    copy.fill(path, with: .color(journal.sticker(piece.color)))
                }
            }
        }
    }
}

private struct Chip: View {
    let text: String
    let on: Bool
    let action: () -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 13, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? journal.ink(on: .blue) : journal.ink)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(on ? journal.sticker(.blue) : .clear))
                .overlay(Capsule().strokeBorder(journal.ink.opacity(on ? 0 : 0.2)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

private struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: .unspecified)
                x += size.width + spacing
            }
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        var y: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.items.isEmpty, current.width + spacing + size.width > width {
                rows.append((current.items, y, current.width, current.height))
                y += current.height + spacing
                current = ([], 0, 0)
            }
            current.width += (current.items.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.items.append(index)
        }
        if !current.items.isEmpty { rows.append((current.items, y, current.width, current.height)) }
        return rows
    }
}
