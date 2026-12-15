import Foundation

private extension Optional where Wrapped == String {
    var int: Int? { flatMap { Int($0) } }
}

public struct DateParser {
    public var calendar: Calendar
    public var now: Date

    public init(now: Date = Date(), calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
    }

    private var today: Day { Day(now, calendar: calendar) }

    public func parse(_ input: String, removeRecognizedText: Bool = true, ignoring: [String] = []) -> TaskDraft {
        var (result, cleaned) = read(input, ignoring: ignoring)
        if cleaned.isEmpty {
            return TaskDraft(title: input.trimmed)
        }
        result.title = removeRecognizedText ? cleaned : input.trimmed
        return result
    }

    public func when(_ phrase: String) -> TaskDraft? {
        let (result, cleaned) = read(phrase, ignoring: [])
        return cleaned.isEmpty && (result.dueDay != nil || result.reminderAt != nil) ? result : nil
    }

    private func read(_ input: String, ignoring: [String]) -> (draft: TaskDraft, rest: String) {
        var text = " " + Self.mask(input, ignoring) + " "
        var spans: [TaskDraft.Span] = []
        var result = TaskDraft(title: input)

        result.categories = takeCategories(&text, &spans)
        result.recurrence = takeRecurrence(&text, &spans)
        var day = takeDay(&text, &spans)
        let clock = takeTime(&text, &spans)

        if let (hour, minute) = clock {
            if day == nil {
                let todayAtTime = today.date(calendar: calendar, hour: hour, minute: minute)
                day = todayAtTime > now ? today : today.adding(days: 1, calendar: calendar)
            }
            result.reminderAt = day!.date(calendar: calendar, hour: hour, minute: minute)
        }
        result.dueDay = day

        if result.recurrence != nil, result.dueDay == nil {
            result.dueDay = today
        }

        var remainder = " " + input + " "
        for span in spans {
            Self.blank(NSRange(location: span.range.location + 1, length: span.range.length), in: &remainder)
        }
        result.spans = spans.sorted { $0.range.location < $1.range.location }
        return (result, Self.clean(remainder))
    }

    private func takeCategories(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> [String] {
        var found: [String] = []
        for match in Self.matches(#"(?<=\s)#([\p{L}\p{N}_-]+)"#, in: text).reversed() {
            found.insert(Self.groups(match, in: text)[1]!, at: 0)
            Self.take(match.range, as: .category, from: &text, into: &spans)
        }
        return found
    }

    private static let weekdays = "sunday|monday|tuesday|wednesday|thursday|friday|saturday"
    private static let months = "jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec"
    private static let leadIn = #"(?i)(?:\b(?:by|on|due|due on|before)\s+)?"#

    private func takeRecurrence(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> Recurrence? {
        Self.take([
            (#"(?i)\bevery\s+weekday\b|工作日"#, { _ in .weekdaysOnly }),
            (#"(?i)\bevery\s+day\b|\bdaily\b|每天"#, { _ in .daily }),
            (#"(?i)\bevery\s+week\b|\bweekly\b|每周(?![一二三四五六日天])"#, { _ in .weekly }),
            (#"(?i)\bevery\s+month\b|\bmonthly\b|每月"#, { _ in .monthly }),
            (#"(?i)\bevery\s+year\b|\byearly\b|每年"#, { _ in .yearly }),
            (#"(?i)\bevery\s+(\d+)\s+(day|week|month|year)s?\b"#, { g in
                guard let count = g[1].int, let unit = RecurrenceUnit(rawValue: g[2]!.lowercased()) else { return nil }
                return Recurrence(unit: unit, interval: count)
            }),
            (#"(?i)\bevery\s+(\#(Self.weekdays))\b"#, { g in Self.englishWeekday(g[1]).map { Recurrence(unit: .week, weekdays: [$0]) } }),
            (#"每(?:周|星期)([一二三四五六日天])"#, { g in Self.chineseWeekday(g[1]).map { Recurrence(unit: .week, weekdays: [$0]) } }),
        ], as: .recurrence, from: &text, into: &spans)
    }

    private func takeDay(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> Day? {
        let inDays = { (count: Int) in self.today.adding(days: count, calendar: self.calendar) }
        let found: Day? = Self.take([
            (Self.leadIn + #"(?<![\d-])(\d{4})-(\d{1,2})-(\d{1,2})(?![\d-])(?:T(?=\d))?"#, { g in
                self.exactDay(year: g[1].int, month: g[2].int, day: g[3].int)
            }),
            (Self.leadIn + #"\bnext\s+(\#(Self.weekdays))\b"#, { g in Self.englishWeekday(g[1]).map(self.weekdayNextWeek) }),
            (#"下(?:周|星期|礼拜)([一二三四五六日天])"#, { g in Self.chineseWeekday(g[1]).map(self.weekdayNextWeek) }),
            (#"(?i)\bnext\s+weekend\b|下(?:周|星期|礼拜)末"#, { _ in self.weekdayNextWeek(7) }),
            (#"(?i)\bnext\s+week\b|下周|下星期|下礼拜"#, { _ in inDays(7) }),
            (#"(?i)\bday\s+after\s+tomorrow\b|大后天"#, { g in inDays(g[0] == "大后天" ? 3 : 2) }),
            (#"后天"#, { _ in inDays(2) }),
            (Self.leadIn + #"\b(?:tomorrow|tmrw)\b(?!['’])|明天|明日"#, { _ in inDays(1) }),
            (Self.leadIn + #"\btoday\b(?!['’])|今天|今日"#, { _ in self.today }),
            (#"(?i)\bin\s+(\d+)\s+days?\b|(\d+)\s*天后"#, { g in (g[1] ?? g[2]).int.map(inDays) }),
            (#"(?i)\bin\s+(\d+)\s+weeks?\b|(\d+)\s*周后"#, { g in (g[1] ?? g[2]).int.map { inDays(7 * $0) } }),
            (#"下个?月\s*(\d{1,2})\s*[日号]"#, { g in g[1].int.flatMap(self.nextMonth) }),
            (#"(?i)\bnext\s+month\b|下个?月"#, { _ in self.nextMonth(day: 1) }),
            (#"(?i)\bend\s+of\s+(?:the\s+)?month\b|月底|月末"#, { _ in self.endOfMonth }),
            (#"(?i)\b(?:this\s+)?weekend\b|周末"#, { _ in
                [1, 7].contains(self.today.weekday(calendar: self.calendar)) ? self.today : self.upcomingWeekday(7)
            }),
            (#"(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]"#, { g in self.upcoming(month: g[1].int, day: g[2].int) }),
            (Self.leadIn + #"(?<![\d/.])(\d{1,2})/(\d{1,2})(?![\d/])"#, { g in self.upcoming(month: g[1].int, day: g[2].int) }),
            (#"(?<![\d月])(\d{1,2})\s*[日号](?!\d)"#, { g in g[1].int.flatMap(self.upcoming(dayOfMonth:)) }),
            (Self.leadIn + #"\bthe\s+(\d{1,2})(?:st|nd|rd|th)\b"#, { g in g[1].int.flatMap(self.upcoming(dayOfMonth:)) }),
            (Self.leadIn + #"\b(\#(Self.months))[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b"#, { g in
                self.upcoming(month: Self.englishMonth(g[1]), day: g[2].int)
            }),
            (Self.leadIn + #"\b(\d{1,2})(?:st|nd|rd|th)?\s+(\#(Self.months))[a-z]*\b"#, { g in
                self.upcoming(month: Self.englishMonth(g[2]), day: g[1].int)
            }),
            (Self.leadIn + #"\b(\#(Self.weekdays))\b(?!['’])"#, { g in Self.englishWeekday(g[1]).map(self.upcomingWeekday) }),
            (#"(?i)\b(?:by|on|due)\s+(sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)\b"#, { g in
                Self.englishWeekday(g[1]).map(self.upcomingWeekday)
            }),
            (#"(?:周|星期|礼拜)([一二三四五六日天])"#, { g in Self.chineseWeekday(g[1]).map(self.upcomingWeekday) }),
        ], as: .day, from: &text, into: &spans)
        if let found { return found }
        if !Self.matches(#"(?i)\btonight\b|今晚"#, in: text).isEmpty { return today }
        if !Self.matches(#"明晚"#, in: text).isEmpty { return inDays(1) }
        return nil
    }

    private func exactDay(year: Int?, month: Int?, day: Int?) -> Day? {
        guard let year, let month, let day, let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return nil
        }
        let found = Day(date, calendar: calendar)
        return found == Day(year: year, month: month, day: day) ? found : nil
    }

    private func upcomingWeekday(_ weekday: Int) -> Day {
        let delta = (weekday - today.weekday(calendar: calendar) + 7) % 7
        return today.adding(days: delta == 0 ? 7 : delta, calendar: calendar)
    }

    private func weekdayNextWeek(_ weekday: Int) -> Day {
        let intoWeek = (weekday - calendar.firstWeekday + 7) % 7
        return today.startOfWeek(calendar: calendar).adding(days: 7 + intoWeek, calendar: calendar)
    }

    private func upcoming(month: Int?, day: Int?) -> Day? {
        guard let month, let day else { return nil }
        for year in [today.year, today.year + 1] {
            let components = DateComponents(year: year, month: month, day: day)
            guard components.isValidDate(in: calendar) else { continue }
            let candidate = Day(year: year, month: month, day: day)
            if candidate >= today { return candidate }
        }
        return nil
    }

    private func upcoming(dayOfMonth day: Int) -> Day? {
        var (year, month) = (today.year, today.month)
        for _ in 0..<12 {
            if DateComponents(year: year, month: month, day: day).isValidDate(in: calendar),
               Day(year: year, month: month, day: day) >= today {
                return Day(year: year, month: month, day: day)
            }
            (year, month) = month == 12 ? (year + 1, 1) : (year, month + 1)
        }
        return nil
    }

    private func nextMonth(day: Int) -> Day? {
        let (year, month) = today.month == 12 ? (today.year + 1, 1) : (today.year, today.month + 1)
        guard DateComponents(year: year, month: month, day: day).isValidDate(in: calendar) else { return nil }
        return Day(year: year, month: month, day: day)
    }

    private var endOfMonth: Day {
        let days = calendar.range(of: .day, in: .month, for: today.date(calendar: calendar, hour: 12))!.count
        return Day(year: today.year, month: today.month, day: days)
    }

    private func takeTime(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> (hour: Int, minute: Int)? {
        Self.take([
            (#"(今晚|明晚|上午|早上|早晨|中午|下午|傍晚|晚上)?\s*(\d{1,2})\s*[点點:：]\s*(半|\d{1,2}\s*分?)?"#, { g in
                guard let hour = g[2].int, hour <= 24 else { return nil }
                let minute = g[3] == "半" ? 30 : Int(g[3]?.filter(\.isNumber) ?? "") ?? 0
                guard minute < 60, g[1] != nil || g[3] != nil || g[0]!.contains("点") || g[0]!.contains("點") else { return nil }
                let isLate = ["下午", "傍晚", "晚上", "今晚", "明晚"].contains(g[1] ?? "") && hour < 12 || g[1] == "中午" && hour < 3
                return ((isLate ? hour + 12 : hour) % 24, minute)
            }),
            (#"(?i)(?:\b(?:at|by|@)\s*)?\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b"#, { g in
                guard let hour = g[1].int, (1...12).contains(hour) else { return nil }
                let minute = g[2].int ?? 0
                return minute < 60 ? (hour % 12 + (g[3]!.lowercased() == "pm" ? 12 : 0), minute) : nil
            }),
            (#"(?i)\bat\s+(\d{1,2})\b(?![:.\d])"#, { g in g[1].int.flatMap { $0 <= 23 ? ($0, 0) : nil } }),
            (#"(?i)\btonight\b|今晚"#, { _ in (20, 0) }),
            (#"明晚"#, { _ in (20, 0) }),
        ], as: .time, from: &text, into: &spans)
    }

    private static func englishWeekday(_ name: String?) -> Int? {
        ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(of: String((name ?? "").lowercased().prefix(3))).map { $0 + 1 }
    }

    private static func chineseWeekday(_ name: String?) -> Int? {
        ["日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7][name ?? ""]
    }

    private static func englishMonth(_ name: String?) -> Int? {
        ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
            .firstIndex(of: String((name ?? "").lowercased().prefix(3))).map { $0 + 1 }
    }

    private static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            assertionFailure("Bad pattern: \(pattern)")
            return []
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func groups(_ match: NSTextCheckingResult, in text: String) -> [String?] {
        (0..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : (text as NSString).substring(with: range)
        }
    }

    private static func take<Value>(
        _ rules: [(String, ([String?]) -> Value?)], as field: TaskDraft.Span.Field,
        from text: inout String, into spans: inout [TaskDraft.Span]
    ) -> Value? {
        for (pattern, build) in rules {
            guard let match = matches(pattern, in: text).first, let value = build(groups(match, in: text)) else { continue }
            take(match.range, as: field, from: &text, into: &spans)
            return value
        }
        return nil
    }

    private static func take(
        _ range: NSRange, as field: TaskDraft.Span.Field, from text: inout String, into spans: inout [TaskDraft.Span]
    ) {
        var range = range
        if field == .day || field == .time {
            let after = (text as NSString).substring(from: NSMaxRange(range))
            if let word = ["之前", "以前", "前"].first(where: { after.hasPrefix($0) }) { range.length += word.utf16.count }
        }
        let phrase = (text as NSString).substring(with: range)
        let leading = phrase.prefix { $0 == " " }.utf16.count
        let trimmed = phrase.trimmingCharacters(in: .whitespaces)
        spans.append(TaskDraft.Span(
            field: field,
            range: NSRange(location: range.location - 1 + leading, length: trimmed.utf16.count),
            text: trimmed
        ))
        blank(range, in: &text)
    }

    private static func blank(_ range: NSRange, in text: inout String) {
        text = (text as NSString).replacingCharacters(in: range, with: String(repeating: " ", count: range.length))
    }

    private static let readByNoRule = "\u{E000}"

    private static func mask(_ input: String, _ phrases: [String]) -> String {
        phrases.filter { !$0.isEmpty }.reduce(input) { text, phrase in
            text.replacingOccurrences(of: phrase, with: String(repeating: readByNoRule, count: phrase.utf16.count))
        }
    }

    private static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        result = result.trimmed
        let danglingEnd = #"(?i)[\s,，、]*\b(by|on|at|due|before)$"#
        result = result.replacingOccurrences(of: danglingEnd, with: "", options: .regularExpression)
        return result.trimmingCharacters(in: CharacterSet(charactersIn: " ,，、").union(.whitespacesAndNewlines))
    }
}
