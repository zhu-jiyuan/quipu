import AppKit
import SwiftUI
import TodoCore

struct Journal {
    let theme: Theme
    let paper: Color
    let ink: Color
    let muted: Color
    let inkBlue: Color
    let card: Color
    let line: Color
    let stickerBorder: Color
    let alert: Color
    let kraft: Color
    var stickers: Bool { theme.stickers }

    private let bodyDescriptor: NSFontDescriptor?
    private let titleDescriptor: NSFontDescriptor?
    let bodySize: CGFloat

    init(theme: Theme, config: AppearanceConfig) {
        self.theme = theme
        paper = Color(theme.background)
        ink = Color(theme.foreground)
        muted = Color(theme.muted)
        inkBlue = Color(theme.accent)
        card = Color(theme.selectionBackground)
        line = Color(theme.paperLineColor)
        stickerBorder = Color(theme.stickerBorder)
        alert = Color(theme.color(.coral).mixed(with: theme.foreground, 0.45))
        kraft = Color(theme.color(.butter).mixed(with: theme.color(.coral), 0.25).mixed(with: theme.selectionBackground, 0.16)
            .mixed(with: theme.foreground, 0.04))
        bodySize = config.fontSize
        bodyDescriptor = Self.descriptor(config.fontFamilies)
        titleDescriptor = Self.descriptor(config.titleFontFamilies)
    }

    static let standard = Journal(theme: Theme.parse(BuiltInTheme.journal.text).0, config: AppearanceConfig())

    func sticker(_ color: Sticker.Color) -> Color { Color(theme.color(color)) }

    func tilt(_ degrees: Double) -> Angle { .degrees(stickers ? degrees : 0) }

    func ink(on color: Sticker.Color) -> Color {
        let dark = theme.foreground.luminance < theme.background.luminance ? theme.foreground : theme.background
        return theme.color(color).luminance > 0.3 ? Color(dark) : .white
    }

    var onAccent: Color {
        let inkIsDark = theme.foreground.luminance < theme.background.luminance
        let (dark, light) = inkIsDark ? (theme.foreground, theme.background) : (theme.background, theme.foreground)
        return Color(theme.accent.luminance > 0.45 ? dark : light)
    }

    var stamp: Color { Color(theme.color(.coral).mixed(with: theme.foreground, 0.22)) }

    var body: Font { Font(bodyFont as CTFont) }
    var small: Font { Font(nsFont(bodyDescriptor, size: bodySize - 2) { NSFont.systemFont(ofSize: $0) } as CTFont) }
    var bodyFont: NSFont { nsFont(bodyDescriptor, size: bodySize) { NSFont.systemFont(ofSize: $0) } }

    func title(_ size: CGFloat) -> Font { Font(titleFont(size) as CTFont) }

    func titleFont(_ size: CGFloat) -> NSFont {
        nsFont(titleDescriptor, size: size) { size in
            let base = NSFont.systemFont(ofSize: size, weight: .semibold)
            return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
    }

    private func nsFont(_ descriptor: NSFontDescriptor?, size: CGFloat, fallback: (CGFloat) -> NSFont) -> NSFont {
        descriptor.flatMap { NSFont(descriptor: $0, size: size) } ?? fallback(size)
    }

    private static func descriptor(_ families: [String]) -> NSFontDescriptor? {
        guard !families.isEmpty else { return nil }
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        let usable = families.filter(installed.contains)
        guard let first = usable.first else { return nil }
        let cascade = usable.dropFirst().map { NSFontDescriptor(fontAttributes: [.family: $0]) }
        return NSFontDescriptor(fontAttributes: [.family: first, .cascadeList: cascade])
    }
}

extension Color {
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

private struct JournalKey: EnvironmentKey {
    static let defaultValue = Journal.standard
}

extension EnvironmentValues {
    var journal: Journal {
        get { self[JournalKey.self] }
        set { self[JournalKey.self] = newValue }
    }
}

func stickerTilt(_ seed: String, range: Double = 8) -> Double {
    let sum = seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
    return Double(sum % Int(range * 2 + 1)) - range
}

struct PaperBackground: View {
    @Environment(\.journal) private var journal

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(journal.paper))
            let step = journal.theme.paperSize
            var lines = Path()
            switch journal.theme.paper {
            case .grid:
                for x in stride(from: 0, through: size.width, by: step) {
                    lines.addRect(CGRect(x: x, y: 0, width: 1, height: size.height))
                }
                for y in stride(from: 0, through: size.height, by: step) {
                    lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                }
            case .ruled:
                for y in stride(from: step, through: size.height, by: step) {
                    lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                }
            case .dot:
                for x in stride(from: 0, through: size.width, by: step) {
                    for y in stride(from: 0, through: size.height, by: step) {
                        lines.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                    }
                }
            case .plain:
                break
            }
            context.fill(lines, with: .color(journal.line))
        }
        .ignoresSafeArea()
    }
}

struct StickerShape: Shape {
    let kind: Sticker.Shape

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        switch kind {
        case .circle:
            path.addEllipse(in: rect.insetBy(dx: w * 0.06, dy: h * 0.06))
        case .square:
            path.addRoundedRect(in: rect.insetBy(dx: w * 0.1, dy: h * 0.1), cornerSize: CGSize(width: w * 0.16, height: h * 0.16))
        case .heart:
            path.move(to: p(0.5, 0.9))
            path.addCurve(to: p(0.05, 0.38), control1: p(0.24, 0.73), control2: p(0.05, 0.58))
            path.addCurve(to: p(0.5, 0.26), control1: p(0.05, 0.1), control2: p(0.4, 0.06))
            path.addCurve(to: p(0.95, 0.38), control1: p(0.6, 0.06), control2: p(0.95, 0.1))
            path.addCurve(to: p(0.5, 0.9), control1: p(0.95, 0.58), control2: p(0.76, 0.73))
            path.closeSubpath()
        case .star:
            for i in 0..<10 {
                let radius = i.isMultiple(of: 2) ? Self.starRadii.point : Self.starRadii.notch
                let angle = Double(i) * .pi / 5 - .pi / 2
                let point = p(0.5 + radius * cos(angle), 0.54 + radius * sin(angle))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        case .cloud:
            path = Self.cloud.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: w / 100, y: h / 100))
        }
        return path
    }

    private static let cloud = [
        Path(ellipseIn: CGRect(x: 6, y: 40, width: 36, height: 36)),
        Path(ellipseIn: CGRect(x: 24, y: 20, width: 46, height: 46)),
        Path(ellipseIn: CGRect(x: 54, y: 36, width: 40, height: 40)),
        Path(roundedRect: CGRect(x: 14, y: 52, width: 72, height: 24), cornerSize: CGSize(width: 12, height: 12)),
    ].reduce(Path()) { $0.union($1) }

    private static let starRadii = (point: 0.48, notch: 0.22)
    fileprivate static let starSide = hypot(starRadii.point - starRadii.notch * cos(.pi / 5), starRadii.notch * sin(.pi / 5))
}

struct StickerOutline: Shape {
    let kind: Sticker.Shape

    func path(in rect: CGRect) -> Path {
        let lineWidth = 1.5
        let gap = 1.6 * lineWidth
        var dash = 2 * lineWidth
        var phase = 0.0
        // A star's sides are about one dash and gap long, so dashes of a set length break at its corners.
        // Its dashes are fitted to a side instead, one bent around each corner.
        if kind == .star {
            let side = StickerShape.starSide * rect.width
            dash = side / max(1, (side / (dash + gap)).rounded()) - gap
            phase = dash / 2
        }
        return StickerShape(kind: kind).path(in: rect)
            .strokedPath(StrokeStyle(lineWidth: lineWidth, dash: [dash, gap], dashPhase: phase))
    }
}

private extension Sticker.Shape {
    func symbol(_ name: String, size: CGFloat) -> some View {
        let fit: (scale: CGFloat, drop: CGFloat) = switch self {
        case .circle, .square: (0.5, 0)
        case .heart: (0.5, -0.04)
        case .star: (0.38, 0.05)
        case .cloud: (0.4, 0.03)
        }
        return Image(systemName: name)
            .font(.system(size: size * fit.scale, weight: .bold))
            .offset(y: size * fit.drop)
    }
}

struct NewListSticker: View {
    let sticker: Sticker
    var size: CGFloat = 18
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack {
            StickerView(shape: sticker.shape, color: journal.sticker(sticker.color), size: size, tilt: -4)
            sticker.shape.symbol("plus", size: size).foregroundStyle(journal.ink(on: sticker.color))
        }
    }
}

struct StickerView: View {
    let shape: Sticker.Shape
    let color: Color
    var size: CGFloat = 20
    var tilt: Double = -6
    @Environment(\.journal) private var journal

    var body: some View {
        let outline = StickerShape(kind: shape)
        ZStack {
            if journal.stickers {
                outline
                    .stroke(journal.stickerBorder, style: StrokeStyle(lineWidth: max(2.5, size * 0.16), lineJoin: .round))
                    .shadow(color: .black.opacity(0.25), radius: 1.2, y: 1)
            }
            outline.fill(color)
        }
        .frame(width: size, height: size)
        .rotationEffect(journal.tilt(tilt))
    }
}

struct IconSticker: View {
    let symbol: String
    let color: Sticker.Color?
    var size: CGFloat = 26
    var tilt: Double = -6
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack {
            if let color {
                StickerView(shape: .circle, color: journal.sticker(color), size: size, tilt: tilt)
            } else {
                Circle()
                    .strokeBorder(journal.muted, style: StrokeStyle(lineWidth: 1.3, dash: [3, 2.5]))
                    .frame(width: size * 0.9, height: size * 0.9)
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(color.map(journal.ink) ?? journal.muted)
                .rotationEffect(journal.tilt(color == nil ? 0 : tilt))
        }
        .frame(width: size, height: size)
    }
}

extension View {
    func labelSticker(_ isOn: Bool = true, cornerRadius: CGFloat = 12, edge: Color? = nil) -> some View {
        modifier(LabelSticker(isOn: isOn, cornerRadius: cornerRadius, edge: edge))
    }

    func dashedSpot(cornerRadius: CGFloat = 20, fill: Bool = true) -> some View {
        modifier(DashedSpot(cornerRadius: cornerRadius, fill: fill))
    }
}

private struct LabelSticker: ViewModifier {
    let isOn: Bool
    let cornerRadius: CGFloat
    let edge: Color?
    @Environment(\.journal) private var journal

    func body(content: Content) -> some View {
        content.background {
            if isOn {
                RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
                    .fill(journal.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
                            .strokeBorder(edge ?? journal.stickerBorder, lineWidth: edge == nil ? 2 : 1.5)
                    )
                    .shadow(color: .black.opacity(journal.stickers ? 0.16 : 0.06), radius: 3, y: 1.5)
            }
        }
    }
}

private struct DashedSpot: ViewModifier {
    let cornerRadius: CGFloat
    let fill: Bool
    @Environment(\.journal) private var journal

    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
                .fill(fill ? journal.card.opacity(0.85) : .clear)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
                        .strokeBorder(journal.muted, style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                )
        }
    }
}

struct WavyLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let wave = 22.0
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        var x = rect.minX
        var up = true
        while x < rect.maxX {
            let next = min(x + wave, rect.maxX)
            path.addQuadCurve(
                to: CGPoint(x: next, y: rect.midY),
                control: CGPoint(x: (x + next) / 2, y: up ? rect.minY : rect.maxY)
            )
            x = next
            up.toggle()
        }
        return path
    }
}

struct ProgressDots: View {
    let done: Int
    let total: Int
    @Environment(\.journal) private var journal

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if total <= 14 {
                HStack(spacing: 9) {
                    HStack(spacing: 5) {
                        ForEach(0..<total, id: \.self) { index in
                            if index < done {
                                Circle().fill(journal.sticker(.sage)).frame(width: 10, height: 10)
                            } else {
                                Circle().strokeBorder(journal.muted, lineWidth: 1.3).frame(width: 10, height: 10)
                            }
                        }
                    }
                    label
                }
            }
            label
        }
    }

    private var label: some View {
        Text(L("Done %d/%d", done, total))
            .font(journal.small)
            .foregroundStyle(journal.muted)
            .lineLimit(1)
            .testID("progress-done")
    }
}

struct CompletionSticker: View {
    let isCompleted: Bool
    let seed: String
    var size: CGFloat = 22
    var sticker: Sticker?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.journal) private var journal

    var body: some View {
        let mark = sticker ?? Sticker(.circle, .sage)
        let check = mark.shape.symbol("checkmark", size: size)
        Button(action: action) {
            ZStack {
                if isCompleted {
                    ZStack {
                        StickerView(shape: mark.shape, color: journal.sticker(mark.color), size: size + 2, tilt: stickerTilt(seed))
                        check.foregroundStyle(journal.ink(on: mark.color))
                    }
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                } else {
                    StickerOutline(kind: mark.shape)
                        .fill(journal.ink)
                        .frame(width: size, height: size)
                    if hovering {
                        check.foregroundStyle(journal.muted).scaleEffect(0.9)
                    }
                }
            }
            .frame(width: size + 8, height: size + 8)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.5), value: isCompleted)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .help(L(isCompleted ? "Mark as not completed" : "Mark as completed"))
    }
}

struct StarButton: View {
    let isOn: Bool
    var showsEmpty = true
    var size: CGFloat = 20
    let action: () -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        Button(action: action) {
            ZStack {
                if isOn {
                    StickerView(shape: .star, color: journal.sticker(.coral), size: size, tilt: 8)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                } else {
                    StickerShape(kind: .star)
                        .stroke(showsEmpty ? journal.muted : .clear, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
                        .frame(width: size, height: size)
                }
            }
            .frame(width: size + 10, height: size + 10)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.5), value: isOn)
            .animation(.easeOut(duration: 0.12), value: showsEmpty)
        }
        .buttonStyle(PressableStyle())
        .help(L(isOn ? "Remove importance" : "Mark as important"))
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct WashiTape: View {
    let color: Sticker.Color
    @State private var pulled = false
    @Environment(\.journal) private var journal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = pulled || reduceMotion
        Group {
            if journal.stickers {
                TornBand()
                    .fill(journal.sticker(color))
                    .overlay(Stripes().stroke(.white.opacity(0.28), lineWidth: 5).clipShape(TornBand()))
                    .rotationEffect(.degrees(-0.7))
            } else {
                RoundedRectangle(cornerRadius: 8).fill(journal.sticker(color))
            }
        }
        .scaleEffect(x: on ? 1 : 0.55, anchor: .leading)
        .opacity(on ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) { pulled = true } }
    }
}

private struct TornBand: Shape {
    func path(in rect: CGRect) -> Path {
        let teeth = 6
        let depth = min(3, rect.width * 0.015)
        func y(_ i: Int) -> CGFloat { rect.minY + rect.height * CGFloat(i) / CGFloat(teeth) }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        for i in 1...teeth {
            path.addLine(to: CGPoint(x: i.isMultiple(of: 2) ? rect.maxX : rect.maxX - depth, y: y(i)))
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        for i in stride(from: teeth - 1, through: 1, by: -1) {
            path.addLine(to: CGPoint(x: i.isMultiple(of: 2) ? rect.minX : rect.minX + depth, y: y(i)))
        }
        path.closeSubpath()
        return path
    }
}

private struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX + rect.height {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height * 0.7, y: rect.minY))
            x += 11
        }
        return path
    }
}

struct FolderShape: Shape {
    static let bodyMidY: CGFloat = (7.5 + 19.5) / 2 / 24

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        let r = 1.7 * s
        var path = Path()
        path.move(to: p(3, 12))
        path.addArc(tangent1End: p(3, 5.5), tangent2End: p(9.3, 5.5), radius: r)
        path.addLine(to: p(9.3, 5.5))
        path.addLine(to: p(11.2, 7.5))
        path.addArc(tangent1End: p(21, 7.5), tangent2End: p(21, 19.5), radius: r)
        path.addArc(tangent1End: p(21, 19.5), tangent2End: p(3, 19.5), radius: r)
        path.addArc(tangent1End: p(3, 19.5), tangent2End: p(3, 5.5), radius: r)
        path.closeSubpath()
        return path
    }
}

struct FolderSticker: View {
    let color: Sticker.Color
    let icon: ListGroup.Icon
    var size: CGFloat = 24
    var tilt: Double = -5
    @Environment(\.journal) private var journal

    var body: some View {
        ZStack {
            if journal.stickers {
                FolderShape()
                    .stroke(journal.stickerBorder, style: StrokeStyle(lineWidth: max(2.5, size * 0.13), lineJoin: .round))
                    .shadow(color: .black.opacity(0.25), radius: 1.2, y: 1)
            }
            FolderShape().fill(journal.sticker(color))
            if let symbol = icon.symbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(journal.ink(on: color))
                    .offset(y: size * (FolderShape.bodyMidY - 0.5))
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(journal.tilt(tilt))
    }
}

extension ListGroup.Icon {
    var symbol: String? {
        switch self {
        case .folder: return nil
        case .briefcase: return "briefcase"
        case .house: return "house"
        case .book: return "book.closed"
        case .graduationCap: return "graduationcap"
        case .heart: return "heart"
        case .star: return "star"
        case .paperPlane: return "paperplane"
        case .dumbbell: return "dumbbell"
        case .palette: return "paintpalette"
        case .music: return "music.note"
        case .cart: return "cart"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .leaf: return "leaf"
        case .camera: return "camera"
        case .gift: return "gift"
        case .flag: return "flag"
        case .sparkles: return "sparkles"
        }
    }

    var label: String {
        switch self {
        case .folder: return L("Just a folder")
        case .briefcase: return L("Work")
        case .house: return L("Home")
        case .book: return L("Books")
        case .graduationCap: return L("Study")
        case .heart: return L("Heart")
        case .star: return L("Star")
        case .paperPlane: return L("Travel")
        case .dumbbell: return L("Sport")
        case .palette: return L("Art")
        case .music: return L("Music")
        case .cart: return L("Shopping")
        case .code: return L("Code")
        case .leaf: return L("Plants")
        case .camera: return L("Photos")
        case .gift: return L("Gifts")
        case .flag: return L("Goals")
        case .sparkles: return L("Ideas")
        }
    }
}

extension View {
    func journal(_ journal: Journal) -> some View {
        environment(\.journal, journal)
            .font(journal.body)
            .foregroundStyle(journal.ink)
            .tint(journal.inkBlue)
    }
}
