import AppKit
import PDFKit
import SwiftUI
import TodoCore

/// Everything a recap shows, as plain values, so it draws the same on screen, in the picture and on paper.
struct RecapContent {
    struct Item: Identifiable {
        let id: ID
        let title: String
        let important: Bool
        let stamp: String
        let reason: String
        let sticker: Sticker?
    }

    struct ListLine: Identifiable {
        let id: ID
        let title: String
        let sticker: Sticker
        let count: Int
    }

    /// One bar of the chart; no count is a day still to come.
    struct Slot {
        let count: Int?
        let label: String
    }

    struct Fact {
        let label: String
        let value: String
        let note: String
    }

    var name = ""
    var code = ""
    var range = ""
    var titleCap = ""
    var title = ""
    var comment = ""
    var keywords: [String] = []
    var caption = ""
    var lede = ""
    var total = 0
    var previous: (label: String, count: Int)?
    var picks: [Item] = []
    var more = 0
    var everything: [Item] = []
    var lists: [ListLine] = []
    var chartTitle = ""
    var peak = ""
    var slots: [Slot] = []
    var facts: [Fact] = []
    var rows: [(String, String)] = []
    var farewell = ""
    var printedAt = Date()
    var days = 1

    init(model: AppModel, recap: Recap, period: RecapPeriod?, writing: RecapPrompt.Writing?, tone: RecapPrompt.Tone, variant: Int) {
        let calendar = model.store.calendar
        let state = model.store.state
        let today = model.currentDay
        let span = calendar.dateComponents([.day], from: recap.start.date(calendar: calendar), to: recap.end.date(calendar: calendar)).day! + 1
        days = span
        total = recap.tasks.count
        printedAt = model.store.now()
        let date = { (day: Day) in day.date(calendar: calendar, hour: 12) }
        let weekday = { (day: Day) in date(day).formatted(.dateTime.weekday(.abbreviated)) }
        let monthDay = { (day: Day) in date(day).formatted(.dateTime.month(.defaultDigits).day()) }
        let dayName = { (day: Day) in period == .week ? weekday(day) : monthDay(day) }

        switch period {
        case .today:
            (name, titleCap, lede, farewell) = (L("Today"), L("Title of the day"), L("Today I finished"), L("tomorrow"))
        case .week:
            (name, titleCap, lede, farewell) = (L("This week"), L("Title of the week"), L("This week I finished"), L("next week"))
        case .month:
            (name, titleCap, lede, farewell) = (L("This month"), L("Title of the month"), L("This month I finished"), L("next month"))
        case .year:
            (name, titleCap, lede, farewell) = (L("This year"), L("Title of the year"), L("This year I finished"), L("next year"))
        case nil:
            (name, titleCap, lede, farewell) = (L("These days"), L("Your title"), L("In these days I finished"), L("next time"))
        }
        let compact = { (day: Day, year: Bool) in
            year ? String(format: "%04d.%02d.%02d", day.year, day.month, day.day) : String(format: "%02d.%02d", day.month, day.day)
        }
        range = recap.start == recap.end
            ? compact(recap.start, true) + " " + weekday(recap.start)
            : compact(recap.start, true) + " – " + compact(recap.end, recap.start.year != recap.end.year)
        code = String(format: "%04d%02d%02d-%02d%02d-%04d", recap.start.year, recap.start.month, recap.start.day, recap.end.month, recap.end.day, total)
        if let count = recap.previousCount {
            let label: String
            switch period {
            case .today: label = L("yesterday")
            case .week: label = L("last week")
            case .month: label = L("the same days last month")
            case .year: label = L("the same days last year")
            case nil: label = L("the days before")
            }
            previous = (label, count)
        }

        // The chart: hours for a day, days up to a month, months beyond; slots still to come stay empty.
        let hourNow = calendar.component(.hour, from: printedAt)
        var peakSlot = 0
        if days == 1 {
            chartTitle = L("Each hour")
            slots = recap.byHour.enumerated().map { hour, count in
                Slot(count: recap.end == today && hour > hourNow ? nil : count, label: hour % 6 == 0 ? String(hour) : "")
            }
            peakSlot = recap.byHour.indices.max { recap.byHour[$0] < recap.byHour[$1] } ?? 0
            peak = L("%d o'clock", peakSlot)
        } else if days <= 31 {
            chartTitle = L("Each day")
            var last = recap.end
            if period == .week { last = recap.start.adding(days: 6, calendar: calendar) }
            if period == .month { last = Day(calendar.dateInterval(of: .month, for: date(recap.start))!.end.addingTimeInterval(-3600), calendar: calendar) }
            var day = recap.start
            var index = 0
            while day <= last {
                let label = period == .week ? date(day).formatted(.dateTime.weekday(.narrow))
                    : (index % 7 == 0 || day == last ? String(day.day) : "")
                slots.append(Slot(count: day > recap.end ? nil : recap.byDay[day] ?? 0, label: label))
                day = day.adding(days: 1, calendar: calendar)
                index += 1
            }
            peak = recap.busiestDay.map(dayName) ?? ""
        } else {
            chartTitle = L("Each month")
            var months: [(year: Int, month: Int)] = []
            var cursor = (year: recap.start.year, month: recap.start.month)
            let lastMonth = period == .year ? (year: recap.end.year, month: 12) : (year: recap.end.year, month: recap.end.month)
            while (cursor.year, cursor.month) <= (lastMonth.year, lastMonth.month) {
                months.append(cursor)
                cursor = cursor.month == 12 ? (cursor.year + 1, 1) : (cursor.year, cursor.month + 1)
            }
            var counts: [Int: Int] = [:]
            for (day, count) in recap.byDay { counts[day.year * 12 + day.month, default: 0] += count }
            slots = months.map { month in
                let future = (month.year, month.month) > (recap.end.year, recap.end.month)
                return Slot(count: future ? nil : counts[month.year * 12 + month.month] ?? 0, label: String(month.month))
            }
            if let best = months.max(by: { (counts[$0.year * 12 + $0.month] ?? 0) < (counts[$1.year * 12 + $1.month] ?? 0) }) {
                peak = date(Day(year: best.year, month: best.month, day: 1)).formatted(.dateTime.month(.abbreviated))
            }
        }

        // What each task brings up: its steps, how long it waited, a line from its note.
        let waited = { (task: TodoTask) in
            calendar.dateComponents([.day], from: calendar.startOfDay(for: task.createdAt), to: calendar.startOfDay(for: task.completedAt!)).day ?? 0
        }
        let reason = { (task: TodoTask) -> String in
            var parts: [String] = []
            let steps = state.steps(of: task.id).count
            if steps >= 2 { parts.append(L("%d steps", steps)) }
            if waited(task) >= 7 { parts.append(L("Waited %d days", waited(task))) }
            if let line = task.note.split(separator: "\n").first?.trimmingCharacters(in: .whitespaces), !line.isEmpty, parts.count < 2 {
                parts.append(usesChinese ? "「\(line.prefix(16))」" : "“\(line.prefix(24))”")
            }
            return parts.joined(separator: " · ")
        }
        let stamp = { (task: TodoTask) -> String in
            let done = task.completedAt!
            if span == 1 { return DateText.time(done) }
            return span <= 7 ? done.formatted(.dateTime.weekday(.abbreviated)) : done.formatted(.dateTime.month(.twoDigits).day(.twoDigits))
        }
        let item = { (task: TodoTask, why: String) in
            Item(id: task.id, title: task.title, important: task.isImportant, stamp: stamp(task), reason: why, sticker: state.lists[task.listID]?.sticker)
        }
        let written = Dictionary((writing?.picks ?? []).map { ($0.taskID, $0.reason) }, uniquingKeysWith: { first, _ in first })
        if recap.tasks.count <= 8 {
            picks = recap.tasks.map { item($0, written[$0.id] ?? reason($0)) }
        } else if let writing, !writing.picks.isEmpty {
            picks = writing.picks.prefix(6).compactMap { pick in state.tasks[pick.taskID].map { item($0, pick.reason) } }
        } else {
            let ranked = recap.tasks.sorted {
                ($0.isImportant ? 1 : 0, state.steps(of: $0.id).count, waited($0)) > ($1.isImportant ? 1 : 0, state.steps(of: $1.id).count, waited($1))
            }
            picks = ranked.prefix(6).map { item($0, reason($0)) }
        }
        more = total - picks.count
        everything = recap.tasks.map { item($0, "") }

        lists = recap.lists.prefix(5).compactMap { count in
            state.lists[count.listID].map { ListLine(id: $0.id, title: model.displayTitle($0), sticker: $0.sticker, count: count.count) }
        }

        if total > 0 {
            let earlyBird = { (moment: Date, early: Bool) -> String in
                let hour = calendar.component(.hour, from: moment)
                let label = early ? (hour < 8 ? L("Early bird") : L("First one")) : (hour >= 23 ? L("Night owl") : L("Last one"))
                return span == 1 ? label : dayName(Day(moment, calendar: calendar)) + " · " + label
            }
            facts = [
                period == .year
                    ? Fact(label: L("Longest streak"), value: L("%d days", recap.longestStreak), note: "")
                    : Fact(label: L("Streak"), value: L("%d days", recap.streak), note: recap.end == today ? L("up to today") : L("up to %@", monthDay(recap.end))),
                days == 1
                    ? Fact(label: L("Busiest"), value: peak, note: L("%d done", recap.byHour[peakSlot]))
                    : Fact(label: L("Busiest"), value: recap.busiestDay.map(dayName) ?? "", note: L("%d done", recap.busiestCount)),
            ]
            if let earliest = recap.earliest { facts.append(Fact(label: L("Earliest"), value: DateText.time(earliest), note: earlyBird(earliest, true))) }
            if let latest = recap.latest { facts.append(Fact(label: L("Latest"), value: DateText.time(latest), note: earlyBird(latest, false))) }
        }
        rows = [(L("Steps ticked"), String(recap.steps)), (L("Important"), String(recap.important))]
        if days > 1 { rows.append((L("Days with something done"), "\(recap.activeDays)/\(days)")) }

        // The words: written for this period when they could be, else said plainly from the figures.
        let voice = writing?.voices[tone]
        let pick = { (lines: [String]?) in lines.flatMap { $0.isEmpty ? nil : $0[variant % $0.count] } }
        let average = Double(total) / Double(days)
        title = pick(voice?.titles)
            ?? (average >= 6 ? L("List crusher") : average >= 3 ? L("Steady hands") : total > 0 ? L("Slow and sure") : L("Rest counts too"))
        let busiest = days == 1 ? peak : recap.busiestDay.map(dayName) ?? ""
        comment = pick(voice?.comments)
            ?? (total > 0 ? L("%@ you got %d things done; %@ was the busiest.", name, total, busiest) : L("Nothing ticked off %@. Rest counts too.", name))
        caption = pick(voice?.captions) ?? L("%@ I got %d things done. Receipt attached.", name, total)
        keywords = writing?.keywords.isEmpty == false ? Array(writing!.keywords.prefix(3)) : lists.prefix(3).map(\.title)
    }

    var screenParts: [ReceiptPart] {
        [.head, .title, .total, .picksHead] + picks.map(ReceiptPart.pick) + (more > 0 ? [.more] : []) + [.lists, .chart, .facts, .rows, .foot]
    }

    /// On paper the whole list comes too.
    var printParts: [ReceiptPart] {
        var parts = [ReceiptPart.head, .title, .total, .picksHead] + picks.map(ReceiptPart.pick) + [.lists, .chart, .facts, .rows]
        if more > 0 { parts += [.fullHead] + everything.map(ReceiptPart.full) }
        return parts + [.foot]
    }
}

enum ReceiptPart: Identifiable {
    case head, title, total, picksHead, pick(RecapContent.Item), more, lists, chart, facts, rows, fullHead, full(RecapContent.Item), foot

    var id: String {
        switch self {
        case .pick(let item): return "pick-" + item.id
        case .full(let item): return "full-" + item.id
        default: return String(describing: self)
        }
    }
}

/// A receipt, or a stretch of one. Without `motion` it is drawn complete, for pictures and paper.
struct ReceiptView: View {
    static let width: CGFloat = 340
    let content: RecapContent
    let parts: [ReceiptPart]
    var motion: ReceiptMotion?
    var tornTop = false
    var tornBottom = true
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(parts) { ReceiptPartView(content: content, part: $0, motion: motion) }
        }
        .font(.system(size: 13, design: .monospaced))
        .foregroundStyle(journal.ink)
        .padding(.horizontal, 22)
        .padding(.top, tornTop ? 26 : 30)
        .padding(.bottom, 24)
        .frame(width: Self.width)
        // The shadow goes on the paper alone: on the whole view, every letter would get one.
        .background(TornPaper(top: tornTop, bottom: tornBottom).fill(journal.card).shadow(color: .black.opacity(0.14), radius: 6, y: 4))
    }
}

private struct ReceiptPartView: View {
    let content: RecapContent
    let part: ReceiptPart
    let motion: ReceiptMotion?
    @Environment(\.journal) private var journal

    private var mono: Font { .system(size: 13, design: .monospaced) }
    private func small(_ weight: Font.Weight = .regular) -> Font { .system(size: 11.5, weight: weight, design: .monospaced) }

    var body: some View {
        switch part {
        case .head:
            VStack(spacing: 2) {
                Text("QUIPU").font(.system(size: 30, weight: .heavy, design: .monospaced)).tracking(9)
                Text(L("Recap receipt") + " · " + content.name).font(.system(size: 14, weight: .semibold, design: .monospaced))
                Group {
                    Text("No. " + content.code).padding(.top, 6)
                    Text(content.range)
                    Text(L("Cashier: you"))
                }
                .foregroundStyle(journal.muted)
                DashedRule().padding(.top, 12)
            }
            .frame(maxWidth: .infinity)
        case .title:
            TitlePart(content: content, motion: motion)
        case .total:
            TotalPart(content: content, motion: motion)
        case .picksHead:
            HStack {
                Text(L("Picks"))
                Spacer()
                Text(content.days == 1 ? L("Time") : L("Date"))
            }
            .foregroundStyle(journal.muted)
            .padding(.bottom, 2)
        case .pick(let item), .full(let item):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let sticker = item.sticker {
                    StickerShape(kind: sticker.shape).fill(journal.sticker(sticker.color)).frame(width: 10, height: 10)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title + (item.important ? " ★" : ""))
                    if !item.reason.isEmpty { Text(item.reason).font(small()).foregroundStyle(journal.muted) }
                }
                Spacer(minLength: 8)
                Text(item.stamp).foregroundStyle(journal.muted).monospacedDigit()
            }
            .padding(.vertical, 3)
        case .more:
            Text(L("…and %d more, all on the printed receipt", content.more)).foregroundStyle(journal.muted).padding(.top, 2)
        case .lists:
            VStack(spacing: 5) {
                DashedRule().padding(.vertical, 10)
                HStack { Text(L("By list")); Spacer(); Text(L("done")) }.foregroundStyle(journal.muted)
                let most = Double(content.lists.map(\.count).max() ?? 1)
                ForEach(Array(content.lists.enumerated()), id: \.element.id) { index, line in
                    HStack(spacing: 8) {
                        StickerShape(kind: line.sticker.shape).fill(journal.sticker(line.sticker.color)).frame(width: 10, height: 10)
                        Text(line.title).lineLimit(1).frame(width: 64, alignment: .leading)
                        Capsule().fill(journal.ink.opacity(0.08)).frame(height: 8).overlay(alignment: .leading) {
                            Capsule().fill(journal.sticker(line.sticker.color))
                                .scaleEffect(x: max(0.04, Double(line.count) / most) * (motion?.grown ?? true ? 1 : 0.001), anchor: .leading)
                                .animation(.easeOut(duration: 0.6).delay(Double(index) * 0.08), value: motion?.grown)
                        }
                        Text(String(line.count)).monospacedDigit().frame(minWidth: 28, alignment: .trailing)
                    }
                }
            }
        case .chart:
            ChartPart(content: content, motion: motion)
        case .facts:
            VStack(spacing: 0) {
                DashedRule().padding(.vertical, 12)
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                    ForEach(Array(stride(from: 0, to: content.facts.count, by: 2)), id: \.self) { index in
                        GridRow {
                            ForEach(content.facts[index..<min(index + 2, content.facts.count)], id: \.label) { fact in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(fact.label).font(small()).foregroundStyle(journal.muted)
                                    Text(fact.value).font(.system(size: 19, weight: .heavy, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.7)
                                    if !fact.note.isEmpty { Text(fact.note).font(small()) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
        case .rows:
            VStack(spacing: 3) {
                DashedRule().padding(.vertical, 12)
                ForEach(content.rows, id: \.0) { row in
                    HStack { Text(row.0); Spacer(); Text(row.1).monospacedDigit() }
                }
            }
        case .fullHead:
            VStack(alignment: .leading, spacing: 4) {
                DashedRule().padding(.vertical, 12)
                Text(L("Full list")).font(.system(size: 13, weight: .semibold, design: .monospaced))
            }
        case .foot:
            VStack(spacing: 6) {
                DashedRule().padding(.vertical, 12)
                Barcode(seed: content.code).frame(width: 200, height: 42)
                Text(content.code).font(small()).tracking(2).foregroundStyle(journal.muted)
                Text(L("Thank you, come back %@", content.farewell)).padding(.top, 6)
                Text(L("Printed %@", content.printedAt.formatted(date: .abbreviated, time: .shortened)) + " · Quipu")
                    .font(small()).foregroundStyle(journal.muted)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// The title on its label, then the cashier's note typing itself out under it.
private struct TitlePart: View {
    let content: RecapContent
    let motion: ReceiptMotion?
    @Environment(\.journal) private var journal

    var body: some View {
        let shown = motion?.titled ?? true
        let typed = motion?.typed ?? Int.max
        VStack(spacing: 8) {
            Text(content.titleCap).font(.system(size: 11.5, design: .monospaced)).tracking(2).foregroundStyle(journal.muted)
            Text(content.title)
                .font(journal.title(23))
                .foregroundStyle(journal.ink(on: .butter))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(journal.sticker(.butter)))
                .shadow(color: journal.ink.opacity(0.18), radius: 0, x: 0, y: 2)
                .rotationEffect(.degrees(shown ? -3 : -16))
                .scaleEffect(shown ? 1 : 0.3)
                .opacity(shown ? 1 : 0)
                .testID("recap-title", value: content.title)
            VStack(alignment: .leading, spacing: 6) {
                Label(L("Note from the cashier"), systemImage: "pencil")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(journal.inkBlue)
                (Text(String(content.comment.prefix(typed))) + Text(typed < content.comment.count ? "▍" : "").foregroundColor(journal.inkBlue))
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                    .testID("recap-comment", value: content.comment)
                if shown {
                    HStack(spacing: 6) {
                        ForEach(content.keywords, id: \.self) { keyword in
                            Text("#" + keyword)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(journal.inkBlue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 1)
                                .overlay(Capsule().strokeBorder(journal.inkBlue.opacity(0.45)))
                        }
                    }
                    .transition(.opacity)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(journal.inkBlue.opacity(0.08)))
            .padding(.top, 6)
            DashedRule().padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }
}

private struct TotalPart: View {
    let content: RecapContent
    let motion: ReceiptMotion?
    @Environment(\.journal) private var journal

    var body: some View {
        let stamped = motion?.stamped ?? true
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Done in all")).foregroundStyle(journal.muted)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    CountingText(progress: motion?.counted ?? 1, total: content.total)
                        .font(.system(size: 62, weight: .heavy, design: .monospaced))
                        .foregroundStyle(journal.inkBlue)
                        .testID("recap-total", value: String(content.total))
                    Text(L("done")).font(.system(size: 16, weight: .semibold))
                }
                if usesChinese { Text("大写：\(chineseCapital(content.total))项整") }
                if let previous = content.previous, previous.count > 0 {
                    let change = Int((Double(content.total - previous.count) / Double(previous.count) * 100).rounded())
                    (Text(L("vs %@", previous.label) + " ")
                        + Text((change >= 0 ? "↑ " : "↓ ") + "\(abs(change))%").bold().foregroundColor(journal.inkBlue)
                        + Text(" (\(previous.count) → \(content.total))").foregroundColor(journal.muted))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RubberStamp(date: content.printedAt)
                .frame(width: 116, height: 116)
                .foregroundStyle(journal.stamp)
                .opacity(stamped ? 0.9 : 0)
                .scaleEffect(stamped ? 1 : 2.4)
                .rotationEffect(.degrees(stamped ? -12 : -32))
                .offset(x: 10, y: -8)
                .accessibilityHidden(true)
        }
        .padding(.top, 12)
    }
}

private struct ChartPart: View {
    let content: RecapContent
    let motion: ReceiptMotion?
    @Environment(\.journal) private var journal

    var body: some View {
        let most = Double(content.slots.compactMap(\.count).max() ?? 0)
        let peak = content.slots.firstIndex { $0.count != nil && Double($0.count!) == most && most > 0 }
        let lag = min(0.06, 0.9 / Double(max(content.slots.count, 1)))
        VStack(spacing: 4) {
            DashedRule().padding(.vertical, 12)
            HStack {
                Text(content.chartTitle)
                Spacer()
                if !content.peak.isEmpty, most > 0 {
                    Text(L("Busiest") + " ") + Text(content.peak).bold().foregroundColor(journal.stamp)
                }
            }
            .foregroundStyle(journal.muted)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(content.slots.enumerated()), id: \.offset) { index, slot in
                    Group {
                        if let count = slot.count, count > 0 {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(index == peak ? journal.stamp : journal.inkBlue)
                                .frame(height: max(3, 70 * Double(count) / most))
                                .scaleEffect(y: motion?.grown ?? true ? 1 : 0.001, anchor: .bottom)
                                .animation(.easeOut(duration: 0.55).delay(Double(index) * lag), value: motion?.grown)
                        } else if slot.count == 0 {
                            Rectangle().fill(journal.muted.opacity(0.6)).frame(height: 2)
                        } else {
                            RoundedRectangle(cornerRadius: 2)
                                .strokeBorder(journal.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                                .frame(height: 10)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 72, alignment: .bottom)
            HStack(spacing: 2) {
                ForEach(Array(content.slots.enumerated()), id: \.offset) { _, slot in
                    Text(slot.label).font(.system(size: 10, design: .monospaced)).fixedSize().frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(journal.muted)
        }
    }
}

/// A number that counts up as its progress animates.
struct CountingText: View, Animatable {
    var progress: Double
    let total: Int

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Text(String(Int((Double(total) * progress).rounded())))
    }
}

/// How a cheque writes an amount: 壹佰贰拾叁.
func chineseCapital(_ number: Int) -> String {
    let digits = Array("零壹贰叁肆伍陆柒捌玖"), units = ["", "拾", "佰", "仟", "万", "拾", "佰", "仟"]
    let text = Array(String(number))
    var out = ""
    var zero = false
    for (index, character) in text.enumerated() {
        let digit = Int(String(character))!
        let place = text.count - 1 - index
        if digit == 0 {
            zero = true
            if place == 4, !out.isEmpty { out += "万" }
            continue
        }
        if zero, !out.isEmpty { out += "零" }
        zero = false
        out += String(digits[digit]) + units[place]
    }
    return out.isEmpty ? "零" : out
}

struct RubberStamp: View {
    let date: Date

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            let ring = usesChinese ? Array("QUIPU · 回忆专用章") : Array("QUIPU · RECAP")
            ZStack {
                Circle().strokeBorder(lineWidth: size * 0.035)
                Circle().strokeBorder(lineWidth: size * 0.01).padding(size * 0.065)
                ForEach(Array(ring.enumerated()), id: \.offset) { index, character in
                    Text(String(character))
                        .font(.system(size: size * 0.095, weight: .heavy))
                        .offset(y: -size * 0.31)
                        .rotationEffect(.degrees(-72 + 144 * Double(index) / Double(max(ring.count - 1, 1))))
                }
                Image(systemName: "star.fill").font(.system(size: size * 0.11)).offset(y: -size * 0.06)
                Text(usesChinese ? "已完成" : "DONE").font(.system(size: size * 0.16, weight: .heavy)).offset(y: size * 0.13)
                Text(String(format: "%04d.%02d.%02d", Calendar.current.component(.year, from: date), Calendar.current.component(.month, from: date), Calendar.current.component(.day, from: date)))
                    .font(.system(size: size * 0.068, design: .monospaced))
                    .offset(y: size * 0.27)
            }
            .frame(width: size, height: size)
        }
    }
}

struct DashedRule: View {
    @Environment(\.journal) private var journal

    var body: some View {
        Line()
            .stroke(journal.ink.opacity(0.42), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .frame(height: 1)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

/// Bars that only look like a code: the same receipt always draws the same ones.
private struct Barcode: View {
    let seed: String
    @Environment(\.journal) private var journal

    var body: some View {
        Canvas { context, size in
            var value = seed.unicodeScalars.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1.value) }
            var x: CGFloat = 0
            var bar = true
            while x < size.width {
                value = value &* 6364136223846793005 &+ 1442695040888963407
                let width = CGFloat(1 + (value >> 61) % 3)
                if bar { context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(journal.ink)) }
                x += width
                bar.toggle()
            }
        }
    }
}

/// Paper torn off a roll: teeth along the ends that were torn.
struct TornPaper: Shape {
    let top: Bool
    let bottom: Bool

    func path(in rect: CGRect) -> Path {
        let tooth: CGFloat = 12, depth: CGFloat = 6
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + (top ? depth : 0)))
        var x = rect.minX
        if top {
            while x < rect.maxX {
                path.addLine(to: CGPoint(x: min(x + tooth / 2, rect.maxX), y: rect.minY))
                path.addLine(to: CGPoint(x: min(x + tooth, rect.maxX), y: rect.minY + depth))
                x += tooth
            }
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - (bottom ? depth : 0)))
        if bottom {
            x = rect.maxX
            while x > rect.minX {
                path.addLine(to: CGPoint(x: max(x - tooth / 2, rect.minX), y: rect.maxY))
                path.addLine(to: CGPoint(x: max(x - tooth, rect.minX), y: rect.maxY - depth))
                x -= tooth
            }
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        path.closeSubpath()
        return path
    }
}

/// The picture to share, 3 by 4: the count large on the accent colour, the receipt peeking in below.
struct PosterView: View {
    static let size = CGSize(width: 360, height: 480)
    let content: RecapContent
    @Environment(\.journal) private var journal

    var body: some View {
        let ink = journal.onAccent
        ZStack(alignment: .topLeading) {
            journal.inkBlue
            Canvas { context, size in
                var lines = Path()
                for x in stride(from: 0, through: size.width, by: 18) { lines.addRect(CGRect(x: x, y: 0, width: 1, height: size.height)) }
                for y in stride(from: 0, through: size.height, by: 18) { lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1)) }
                context.fill(lines, with: .color(ink.opacity(0.12)))
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("QUIPU · " + L("Recap")).fontWeight(.heavy).tracking(2)
                    Spacer()
                    Text(content.range)
                }
                .font(.system(size: 10.5, design: .monospaced))
                Text(content.lede).font(.system(size: 18, weight: .semibold)).padding(.top, 18)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(content.total)).font(.system(size: 76, weight: .heavy, design: .monospaced)).minimumScaleFactor(0.5).lineLimit(1)
                    Text(L("things")).font(.system(size: 19, weight: .semibold))
                }
                Text(content.title)
                    .font(journal.title(18))
                    .foregroundStyle(journal.ink(on: .butter))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(journal.sticker(.butter)))
                    .rotationEffect(.degrees(-3))
                    .padding(.top, 6)
                if let previous = content.previous, content.total > previous.count {
                    Text(L("%d more than %@", content.total - previous.count, previous.label)).font(.system(size: 13)).padding(.top, 10)
                }
                Text("“" + content.comment + "”")
                    .font(.system(size: 13))
                    .lineLimit(2)
                    .padding(.top, 6)
                    .frame(maxWidth: 300, alignment: .leading)
            }
            .foregroundStyle(ink)
            .padding(20)
            ReceiptPeek(content: content)
                .rotationEffect(.degrees(-6))
                .offset(x: 92, y: 318)
            StickerView(shape: .star, color: journal.sticker(.butter), size: 38, tilt: 14).offset(x: 300, y: 52)
            StickerView(shape: .heart, color: journal.sticker(.coral), size: 34, tilt: -12).offset(x: 18, y: 420)
            StickerView(shape: .cloud, color: journal.sticker(.pink), size: 30, tilt: 0).offset(x: 230, y: 268)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }
}

/// The top of the receipt, as it shows in the picture.
private struct ReceiptPeek: View {
    let content: RecapContent
    @Environment(\.journal) private var journal

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("QUIPU").font(.system(size: 13, weight: .heavy, design: .monospaced)).tracking(4)
            Text(L("Recap receipt") + " · " + content.name).foregroundStyle(journal.muted)
            DashedRule().padding(.vertical, 3)
            ForEach(content.picks.prefix(3)) { item in
                HStack(spacing: 6) {
                    if let sticker = item.sticker {
                        StickerShape(kind: sticker.shape).fill(journal.sticker(sticker.color)).frame(width: 8, height: 8)
                    }
                    Text(item.title).lineLimit(1)
                }
            }
            DashedRule().padding(.vertical, 3)
            HStack { Text(L("Done in all")); Spacer(); Text(String(content.total)).fontWeight(.heavy) }
        }
        .font(.system(size: 10, design: .monospaced))
        .foregroundStyle(journal.ink)
        .padding(14)
        .frame(width: 250, height: 190, alignment: .topLeading)
        .background(journal.card)
        .overlay(alignment: .topTrailing) {
            RubberStamp(date: content.printedAt).frame(width: 64, height: 64).foregroundStyle(journal.stamp).opacity(0.9)
                .rotationEffect(.degrees(-12)).offset(x: -14, y: 10)
        }
        .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
    }
}

/// Prints a receipt through a PDF: SwiftUI views do not print themselves, and the PDF's pages break
/// only between parts, never through a line.
@MainActor
enum ReceiptPrinter {
    static let pageMargin: CGFloat = 48

    static func pdf(_ content: RecapContent, journal: Journal, paper: CGSize) -> Data {
        let room = paper.height - 2 * pageMargin - 60
        var pages: [[ReceiptPart]] = [[]]
        var used: CGFloat = 0
        for part in content.printParts {
            var height: CGFloat = 0
            ImageRenderer(content: ReceiptPartView(content: content, part: part, motion: nil)
                .frame(width: ReceiptView.width - 44).journal(journal)).render { size, _ in height = size.height }
            if used + height > room, !pages[pages.count - 1].isEmpty {
                pages.append([])
                used = 0
            }
            pages[pages.count - 1].append(part)
            used += height
        }

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: paper)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        for (index, page) in pages.enumerated() {
            let view = ReceiptView(content: content, parts: page, tornTop: index > 0, tornBottom: true)
                .padding(.top, pageMargin)
                .frame(width: paper.width, height: paper.height, alignment: .top)
                .journal(journal)
            context.beginPDFPage(nil)
            ImageRenderer(content: view).render { _, draw in draw(context) }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    static func print(_ content: RecapContent, journal: Journal) {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        let data = pdf(content, journal: journal, paper: info.paperSize)
        guard let operation = PDFDocument(data: data)?.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: false)
        else { return }
        operation.jobTitle = "Quipu \(L("Recap")) \(content.range)"
        operation.run()
    }
}
