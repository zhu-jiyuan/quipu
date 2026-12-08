import AppKit
import SwiftUI
import TodoCore

/// The look in use: the theme file's colours and the config's fonts, as SwiftUI values.
struct Journal {
    let theme: Theme
    let paper: Color
    let ink: Color
    let muted: Color
    /// Cursor colour, kept readable: links, the add buttons and the wavy underline.
    let inkBlue: Color
    /// Selection background: the white label a selected row becomes, and cards.
    let card: Color
    let line: Color
    let stickerBorder: Color
    /// Overdue and error text: the coral sticker colour, darkened until it reads as text.
    let alert: Color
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
        bodySize = config.fontSize
        bodyDescriptor = Self.descriptor(config.fontFamilies)
        titleDescriptor = Self.descriptor(config.titleFontFamilies)
    }

    static let standard = Journal(theme: Theme.parse(BuiltInTheme.journal.text).0, config: AppearanceConfig())

    func sticker(_ color: Sticker.Color) -> Color { Color(theme.color(color)) }

    /// Ink for anything drawn on a sticker. Sticker colours are pale in most themes, so text in the
    /// theme's foreground would vanish on them in a dark theme.
    func ink(on color: Sticker.Color) -> Color {
        let dark = theme.foreground.luminance < theme.background.luminance ? theme.foreground : theme.background
        return theme.color(color).luminance > 0.3 ? Color(dark) : .white
    }

    /// Text on a field of the accent colour.
    var onAccent: Color {
        let inkIsDark = theme.foreground.luminance < theme.background.luminance
        let (dark, light) = inkIsDark ? (theme.foreground, theme.background) : (theme.background, theme.foreground)
        return Color(theme.accent.luminance > 0.45 ? dark : light)
    }

    /// A rubber stamp's ink: the coral sticker colour, deep enough to read as a stamp.
    var stamp: Color { Color(theme.color(.coral).mixed(with: theme.foreground, 0.22)) }

    var body: Font { Font(bodyFont as CTFont) }
    var small: Font { font(bodyDescriptor, size: bodySize - 2) { NSFont.systemFont(ofSize: $0) } }
    /// The body face for AppKit views.
    var bodyFont: NSFont { nsFont(bodyDescriptor, size: bodySize) { NSFont.systemFont(ofSize: $0) } }

    /// Headings. Without a configured family, the rounded system face.
    func title(_ size: CGFloat) -> Font {
        font(titleDescriptor, size: size) { size in
            let base = NSFont.systemFont(ofSize: size, weight: .semibold)
            return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
    }

    private func font(_ descriptor: NSFontDescriptor?, size: CGFloat, fallback: (CGFloat) -> NSFont) -> Font {
        Font(nsFont(descriptor, size: size, fallback: fallback) as CTFont)
    }

    private func nsFont(_ descriptor: NSFontDescriptor?, size: CGFloat, fallback: (CGFloat) -> NSFont) -> NSFont {
        descriptor.flatMap { NSFont(descriptor: $0, size: size) } ?? fallback(size)
    }

    /// The first installed family, with the rest as its cascade list, so a Latin face can hand Chinese
    /// to a CJK one the way Ghostty's font-codepoint-map does. Families that are not installed are skipped.
    private static func descriptor(_ families: [String]) -> NSFontDescriptor? {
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

/// A stable slant per item, so stickers look stuck on by hand but do not move between launches.
func stickerTilt(_ seed: String, range: Double = 8) -> Double {
    let sum = seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
    return Double(sum % Int(range * 2 + 1)) - range
}

// MARK: Paper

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
            if let margin = journal.theme.paperMarginColor {
                context.fill(Path(CGRect(x: 18, y: 0, width: 1.5, height: size.height)), with: .color(Color(margin)))
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: Stickers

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
                let radius = i.isMultiple(of: 2) ? 0.48 : 0.22
                let angle = Double(i) * .pi / 5 - .pi / 2
                let point = p(0.5 + radius * cos(angle), 0.54 + radius * sin(angle))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        case .cloud:
            path.addEllipse(in: CGRect(origin: p(0.06, 0.4), size: CGSize(width: w * 0.36, height: h * 0.36)))
            path.addEllipse(in: CGRect(origin: p(0.24, 0.2), size: CGSize(width: w * 0.46, height: h * 0.46)))
            path.addEllipse(in: CGRect(origin: p(0.54, 0.36), size: CGSize(width: w * 0.4, height: h * 0.4)))
            path.addRoundedRect(in: CGRect(origin: p(0.14, 0.52), size: CGSize(width: w * 0.72, height: h * 0.24)),
                                cornerSize: CGSize(width: w * 0.12, height: h * 0.12))
        }
        return path
    }
}

/// A die-cut sticker: the shape in a colour, with a white border and a shadow, stuck on at a slant.
/// With stickers off in the theme it is a flat shape.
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
        .rotationEffect(.degrees(journal.stickers ? tilt : 0))
    }
}

/// A round sticker with a symbol on it; without a colour, an empty dashed spot where it would go.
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
                .rotationEffect(.degrees(color != nil && journal.stickers ? tilt : 0))
        }
        .frame(width: size, height: size)
    }
}

extension View {
    /// A white label stuck on the page: how cards look, and with an `edge` a selected task.
    func labelSticker(_ isOn: Bool = true, cornerRadius: CGFloat = 12, edge: Color? = nil) -> some View {
        modifier(LabelSticker(isOn: isOn, cornerRadius: cornerRadius, edge: edge))
    }

    /// An empty spot with a dashed outline: where something can go.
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

// MARK: Journal pieces

/// Tear-off calendar: month on a coral band, the day large, the weekday under it.
struct CalendarSticker: View {
    let day: Day
    var width: CGFloat = 58
    @Environment(\.journal) private var journal

    var body: some View {
        let date = day.date(hour: 12)
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.system(size: width * 0.17, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
                .foregroundStyle(journal.ink(on: .coral))
                .background(journal.sticker(.coral))
            Text("\(day.day)")
                .font(journal.title(width * 0.55))
                .padding(.top, 1)
            Text(date.formatted(.dateTime.weekday(.abbreviated)))
                .font(.system(size: width * 0.17))
                .foregroundStyle(journal.muted)
                .padding(.bottom, 4)
        }
        .foregroundStyle(journal.ink)
        .frame(width: width)
        .background(journal.card)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(journal.stickerBorder, lineWidth: journal.stickers ? 3 : 0))
        .shadow(color: .black.opacity(journal.stickers ? 0.2 : 0.06), radius: 3, y: 2)
        .rotationEffect(.degrees(journal.stickers ? -4 : 0))
        .accessibilityHidden(true)
    }
}

/// A hand-drawn wavy underline.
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

/// One dot per task, filled for each done: progress at a glance.
struct ProgressDots: View {
    let done: Int
    let total: Int
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 5) {
            if total <= 14 {
                ForEach(0..<total, id: \.self) { index in
                    if index < done {
                        Circle().fill(journal.sticker(.sage)).frame(width: 10, height: 10)
                    } else {
                        Circle().strokeBorder(journal.muted, lineWidth: 1.3).frame(width: 10, height: 10)
                    }
                }
            }
            Text(L("Done %d/%d", done, total))
                .font(journal.small)
                .foregroundStyle(journal.muted)
                .padding(.leading, 4)
        }
    }
}

/// Completing puts a sticker on the empty spot.
struct CompletionSticker: View {
    let isCompleted: Bool
    let seed: String
    var size: CGFloat = 22
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.journal) private var journal

    var body: some View {
        Button(action: action) {
            ZStack {
                if isCompleted {
                    ZStack {
                        StickerView(shape: .circle, color: journal.sticker(.sage), size: size + 2, tilt: stickerTilt(seed))
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.5, weight: .bold))
                            .foregroundStyle(journal.ink(on: .sage))
                    }
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                } else {
                    Circle()
                        .strokeBorder(journal.ink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.4]))
                        .frame(width: size, height: size)
                    if hovering {
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.45, weight: .bold))
                            .foregroundStyle(journal.muted)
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
    /// Off, an empty star is not drawn but its spot still takes a click.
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

/// Small round sticker button for a toolbar action.
struct StickerButton: View {
    let symbol: String
    let color: Sticker.Color
    let help: String
    var tilt: Double = -5
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IconSticker(symbol: symbol, color: color, size: 30, tilt: tilt)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(help)
    }
}

/// A plain button that gives a little under the pointer, like pressing on a sticker.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: Tape and folders

/// Washi tape across the current row: the row's sticker colour with torn ends and faint stripes, stuck
/// on at a slant and pulled on from the left. Flat themes get a plain band.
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

/// A band with zigzag ends, as tape torn off the roll.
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

/// A folder outline in a 24-point grid: a tab at the top left, then the body.
struct FolderShape: Shape {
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

/// A group's folder: a sticker in its colour with its icon on it. Folded, the lists inside peek out of
/// the top as sheets in their colours, at most three.
struct FolderSticker: View {
    let color: Sticker.Color
    let icon: ListGroup.Icon
    var sheets: [Sticker.Color] = []
    var size: CGFloat = 24
    var tilt: Double = -5
    @Environment(\.journal) private var journal

    private static let places: [(x: CGFloat, y: CGFloat, angle: Double)] = [(4.5, -0.5, -14), (8, -1.6, 2), (11.5, -0.4, 15)]

    var body: some View {
        let s = size / 24
        ZStack {
            ForEach(Array(sheets.prefix(3).enumerated()), id: \.offset) { index, sheet in
                let place = Self.places[index]
                RoundedRectangle(cornerRadius: 1.2 * s)
                    .fill(journal.sticker(sheet))
                    .overlay(RoundedRectangle(cornerRadius: 1.2 * s).strokeBorder(journal.stickerBorder, lineWidth: 1.4 * s))
                    .frame(width: 9 * s, height: 10 * s)
                    .position(x: (place.x + 4.5) * s, y: (place.y + 5) * s)
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(place.angle), anchor: UnitPoint(x: 0.5, y: 1 / 3))
                    .transition(.offset(y: 5 * s).combined(with: .opacity))
            }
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
                    .offset(y: size * 0.11)
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(journal.stickers ? tilt : 0))
    }
}

extension ListGroup.Icon {
    /// The SF Symbol drawn on the folder; a plain folder has none.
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
