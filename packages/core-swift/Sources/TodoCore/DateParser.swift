import Foundation

/// Natural-language capture for the "add a task" field, in English and Chinese:
/// "Submit report by Friday 3pm #work", "周五下午3点交报告".
public struct DateParser {
    public var calendar: Calendar
    public var now: Date

    public init(now: Date = Date(), calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
    }

    private var today: Day { Day(now, calendar: calendar) }

    /// `ignoring` holds phrases the person has said are not dates; they stay in the title.
    public func parse(_ input: String, removeRecognizedText: Bool = true, ignoring: [String] = []) -> TaskDraft {
        // Matched text is blanked out at its own length, so every range stays a range in `input`.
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
        let cleaned = Self.clean(remainder)
        if cleaned.isEmpty {
            // The whole title was date words ("tomorrow"): treat it as a title, not as a command.
            return TaskDraft(title: input.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        result.title = removeRecognizedText ? cleaned : input.trimmingCharacters(in: .whitespacesAndNewlines)
        result.spans = spans.sorted { $0.range.location < $1.range.location }
        return result
    }

    // MARK: Categories

    private func takeCategories(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> [String] {
        var found: [String] = []
        for match in Self.matches(#"(?<=\s)#([\p{L}\p{N}_-]+)"#, in: text).reversed() {
            found.insert(Self.group(match, 1, in: text)!, at: 0)
            Self.take(match.range, as: .category, from: &text, into: &spans)
        }
        return found
    }

    // MARK: Recurrence

    private func takeRecurrence(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> Recurrence? {
        let rules: [(String, (NSTextCheckingResult, String) -> Recurrence?)] = [
            (#"(?i)\bevery\s+weekday\b|工作日"#, { _, _ in .weekdaysOnly }),
            (#"(?i)\bevery\s+day\b|\bdaily\b|每天"#, { _, _ in .daily }),
            (#"(?i)\bevery\s+week\b|\bweekly\b|每周(?![一二三四五六日天])"#, { _, _ in .weekly }),
            (#"(?i)\bevery\s+month\b|\bmonthly\b|每月"#, { _, _ in .monthly }),
            (#"(?i)\bevery\s+year\b|\byearly\b|每年"#, { _, _ in .yearly }),
            (#"(?i)\bevery\s+(\d+)\s+(day|week|month|year)s?\b"#, { match, text in
                guard let count = Self.group(match, 1, in: text).flatMap(Int.init),
                      let unit = Self.group(match, 2, in: text).flatMap({ RecurrenceUnit(rawValue: $0.lowercased()) })
                else { return nil }
                return Recurrence(unit: unit, interval: count)
            }),
            (#"(?i)\bevery\s+(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b"#, { match, text in
                Self.group(match, 1, in: text).flatMap { Self.englishWeekday($0) }
                    .map { Recurrence(unit: .week, weekdays: [$0]) }
            }),
            (#"每(?:周|星期)([一二三四五六日天])"#, { match, text in
                Self.group(match, 1, in: text).flatMap { Self.chineseWeekday($0) }
                    .map { Recurrence(unit: .week, weekdays: [$0]) }
            }),
        ]
        for (pattern, build) in rules {
            guard let match = Self.matches(pattern, in: text).first, let rule = build(match, text) else { continue }
            Self.take(match.range, as: .recurrence, from: &text, into: &spans)
            return rule
        }
        return nil
    }

    // MARK: Days

    private static let leadIn = #"(?i)(?:\b(?:by|on|due|due on|before)\s+)?"#

    private func takeDay(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> Day? {
        // Each rule pairs a pattern with how to read it. Order matters: the most specific comes first.
        let rules: [(String, (NSTextCheckingResult, String) -> Day?)] = [
            (Self.leadIn + #"\bnext\s+(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b"#, { match, text in
                Self.group(match, 1, in: text).flatMap { Self.englishWeekday($0) }.map { self.weekdayNextWeek($0) }
            }),
            (#"下(?:周|星期|礼拜)([一二三四五六日天])"#, { match, text in
                Self.group(match, 1, in: text).flatMap { Self.chineseWeekday($0) }.map { self.weekdayNextWeek($0) }
            }),
            (#"(?i)\bnext\s+weekend\b|下(?:周|星期|礼拜)末"#, { _, _ in self.weekdayNextWeek(7) }),
            (#"(?i)\bnext\s+week\b|下周|下星期|下礼拜"#, { _, _ in self.today.adding(days: 7, calendar: self.calendar) }),
            (#"(?i)\bday\s+after\s+tomorrow\b|大后天"#, { match, text in
                let matched = (text as NSString).substring(with: match.range)
                return self.today.adding(days: matched == "大后天" ? 3 : 2, calendar: self.calendar)
            }),
            (#"后天"#, { _, _ in self.today.adding(days: 2, calendar: self.calendar) }),
            (Self.leadIn + #"\b(?:tomorrow|tmrw)\b(?!['’])|明天|明日"#, { _, _ in self.today.adding(days: 1, calendar: self.calendar) }),
            (Self.leadIn + #"\btoday\b(?!['’])|今天|今日"#, { _, _ in self.today }),
            (#"(?i)\bin\s+(\d+)\s+days?\b|(\d+)\s*天后"#, { match, text in
                let count = Self.group(match, 1, in: text) ?? Self.group(match, 2, in: text)
                return count.flatMap(Int.init).map { self.today.adding(days: $0, calendar: self.calendar) }
            }),
            (#"(?i)\bin\s+(\d+)\s+weeks?\b|(\d+)\s*周后"#, { match, text in
                let count = Self.group(match, 1, in: text) ?? Self.group(match, 2, in: text)
                return count.flatMap(Int.init).map { self.today.adding(days: 7 * $0, calendar: self.calendar) }
            }),
            (#"下个?月\s*(\d{1,2})\s*[日号]"#, { match, text in
                Self.group(match, 1, in: text).flatMap(Int.init).flatMap { self.nextMonth(day: $0) }
            }),
            (#"(?i)\bnext\s+month\b|下个?月"#, { _, _ in self.nextMonth(day: 1) }),
            (#"(?i)\bend\s+of\s+(?:the\s+)?month\b|月底|月末"#, { _, _ in self.endOfMonth }),
            (#"(?i)\b(?:this\s+)?weekend\b|周末"#, { _, _ in
                [1, 7].contains(self.today.weekday(calendar: self.calendar)) ? self.today : self.upcomingWeekday(7)
            }),
            (#"(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]"#, { match, text in
                guard let month = Self.group(match, 1, in: text).flatMap(Int.init),
                      let day = Self.group(match, 2, in: text).flatMap(Int.init) else { return nil }
                return self.upcoming(month: month, day: day)
            }),
            (Self.leadIn + #"(?<![\d/.])(\d{1,2})/(\d{1,2})(?![\d/])"#, { match, text in
                guard let month = Self.group(match, 1, in: text).flatMap(Int.init),
                      let day = Self.group(match, 2, in: text).flatMap(Int.init) else { return nil }
                return self.upcoming(month: month, day: day)
            }),
            (#"(?<![\d月])(\d{1,2})\s*[日号](?!\d)"#, { match, text in
                Self.group(match, 1, in: text).flatMap(Int.init).flatMap { self.upcoming(dayOfMonth: $0) }
            }),
            (Self.leadIn + #"\bthe\s+(\d{1,2})(?:st|nd|rd|th)\b"#, { match, text in
                Self.group(match, 1, in: text).flatMap(Int.init).flatMap { self.upcoming(dayOfMonth: $0) }
            }),
            (Self.leadIn + #"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b"#, { match, text in
                guard let month = Self.group(match, 1, in: text).flatMap({ Self.englishMonth($0) }),
                      let day = Self.group(match, 2, in: text).flatMap(Int.init) else { return nil }
                return self.upcoming(month: month, day: day)
            }),
            (Self.leadIn + #"\b(\d{1,2})(?:st|nd|rd|th)?\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b"#, { match, text in
                guard let month = Self.group(match, 2, in: text).flatMap({ Self.englishMonth($0) }),
                      let day = Self.group(match, 1, in: text).flatMap(Int.init) else { return nil }
                return self.upcoming(month: month, day: day)
            }),
            (Self.leadIn + #"\b(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b(?!['’])"#, { match, text in
                Self.group(match, 1, in: text).flatMap { Self.englishWeekday($0) }.map { self.upcomingWeekday($0) }
            }),
            // Short names need a lead-in: "sat with John" is not a date, "by sat" is.
            (#"(?i)\b(?:by|on|due)\s+(sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)\b"#, { match, text in
                Self.group(match, 1, in: text).flatMap { Self.englishWeekday($0) }.map { self.upcomingWeekday($0) }
            }),
            (#"(?:周|星期|礼拜)([一二三四五六日天])"#, { match, text in
                Self.group(match, 1, in: text).flatMap { Self.chineseWeekday($0) }.map { self.upcomingWeekday($0) }
            }),
        ]
        for (pattern, build) in rules {
            guard let match = Self.matches(pattern, in: text).first, let day = build(match, text) else { continue }
            Self.take(match.range, as: .day, from: &text, into: &spans)
            return day
        }
        // "tonight" and "今晚" name both a day and a time, so they stay for takeTime to read.
        if !Self.matches(#"(?i)\btonight\b|今晚"#, in: text).isEmpty { return today }
        if !Self.matches(#"明晚"#, in: text).isEmpty { return today.adding(days: 1, calendar: calendar) }
        return nil
    }

    /// The next time `weekday` comes round; today's weekday means a week from now.
    private func upcomingWeekday(_ weekday: Int) -> Day {
        let delta = (weekday - today.weekday(calendar: calendar) + 7) % 7
        return today.adding(days: delta == 0 ? 7 : delta, calendar: calendar)
    }

    /// `weekday` in the calendar week after this one, honouring the locale's first day of week.
    private func weekdayNextWeek(_ weekday: Int) -> Day {
        let first = calendar.firstWeekday
        let currentOffset = (today.weekday(calendar: calendar) - first + 7) % 7
        let targetOffset = (weekday - first + 7) % 7
        return today.adding(days: 7 - currentOffset + targetOffset, calendar: calendar)
    }

    /// The month/day this year, or next year if it has already passed. Nil for impossible dates like Feb 30.
    private func upcoming(month: Int, day: Int) -> Day? {
        for year in [today.year, today.year + 1] {
            let components = DateComponents(year: year, month: month, day: day)
            guard components.isValidDate(in: calendar) else { continue }
            let candidate = Day(year: year, month: month, day: day)
            if candidate >= today { return candidate }
        }
        return nil
    }

    /// Day `day` of this month, or of the next month that has one if it has gone by.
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

    // MARK: Time

    private func takeTime(_ text: inout String, _ spans: inout [TaskDraft.Span]) -> (hour: Int, minute: Int)? {
        // Chinese with a period word, or a bare 点: 下午3点半, 晚上8点30分, 3点
        if let match = Self.matches(#"(今晚|明晚|上午|早上|早晨|中午|下午|傍晚|晚上)?\s*(\d{1,2})\s*[点點:：]\s*(半|\d{1,2}\s*分?)?"#, in: text).first,
           let hour = Self.group(match, 2, in: text).flatMap(Int.init) {
            let period = Self.group(match, 1, in: text)
            let minuteText = Self.group(match, 3, in: text)
            let minute = minuteText == "半" ? 30 : Int(minuteText?.filter(\.isNumber) ?? "") ?? 0
            let raw = (text as NSString).substring(with: match.range)
            // A bare "12:30" also lands here. Accept it; reject numbers that are not clock times.
            if hour <= 24, minute < 60, period != nil || raw.contains("点") || raw.contains("點") || minuteText != nil {
                var resolved = hour
                switch period {
                case "下午", "傍晚", "晚上", "今晚", "明晚":
                    if hour < 12 { resolved = hour + 12 }
                case "中午":
                    if hour < 3 { resolved = hour + 12 }
                default:
                    break
                }
                Self.take(match.range, as: .time, from: &text, into: &spans)
                return (resolved % 24, minute)
            }
        }
        // English: 3pm, 3:30 pm, at 6
        let leadIn = #"(?i)(?:\b(?:at|by|@)\s*)?"#
        if let match = Self.matches(leadIn + #"\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b"#, in: text).first,
           var hour = Self.group(match, 1, in: text).flatMap(Int.init), (1...12).contains(hour) {
            let minute = Self.group(match, 2, in: text).flatMap(Int.init) ?? 0
            let isPM = Self.group(match, 3, in: text)?.lowercased() == "pm"
            guard minute < 60 else { return nil }
            hour = hour % 12 + (isPM ? 12 : 0)
            Self.take(match.range, as: .time, from: &text, into: &spans)
            return (hour, minute)
        }
        if let match = Self.matches(#"(?i)\bat\s+(\d{1,2})\b(?![:.\d])"#, in: text).first,
           let hour = Self.group(match, 1, in: text).flatMap(Int.init), hour <= 23 {
            Self.take(match.range, as: .time, from: &text, into: &spans)
            return (hour, 0)
        }
        if let match = Self.matches(#"(?i)\btonight\b|今晚"#, in: text).first {
            Self.take(match.range, as: .time, from: &text, into: &spans)
            return (20, 0)
        }
        if let match = Self.matches(#"明晚"#, in: text).first {
            Self.take(match.range, as: .time, from: &text, into: &spans)
            return (20, 0)
        }
        return nil
    }

    // MARK: Vocabulary

    private static func englishWeekday(_ name: String) -> Int? {
        let order = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        return order.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
    }

    private static func chineseWeekday(_ name: String) -> Int? {
        ["日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7][name]
    }

    private static func englishMonth(_ name: String) -> Int? {
        let order = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        return order.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
    }

    // MARK: Text helpers

    private static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            assertionFailure("Bad pattern: \(pattern)")
            return []
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < match.numberOfRanges else { return nil }
        let range = match.range(at: index)
        guard range.location != NSNotFound else { return nil }
        return (text as NSString).substring(with: range)
    }

    /// Notes where a detail came from and blanks it out, so later rules do not read it again.
    private static func take(
        _ range: NSRange, as field: TaskDraft.Span.Field, from text: inout String, into spans: inout [TaskDraft.Span]
    ) {
        var range = range
        // "月底前", "下周三之前": the before-word only makes sense with the date it follows.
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

    /// Spaces of the same length, so the words on either side stay apart and positions stay put.
    private static func blank(_ range: NSRange, in text: inout String) {
        text = (text as NSString).replacingCharacters(in: range, with: String(repeating: " ", count: range.length))
    }

    /// Hides phrases at their own length, behind a character no rule reads.
    private static func mask(_ input: String, _ phrases: [String]) -> String {
        phrases.filter { !$0.isEmpty }.reduce(input) { text, phrase in
            text.replacingOccurrences(of: phrase, with: String(repeating: "\u{E000}", count: phrase.utf16.count))
        }
    }

    /// Tidies what removal leaves behind: double spaces and dangling connectors ("Report by").
    private static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        let danglingEnd = #"(?i)[\s,，、]*\b(by|on|at|due|before)$"#
        result = result.replacingOccurrences(of: danglingEnd, with: "", options: .regularExpression)
        return result.trimmingCharacters(in: CharacterSet(charactersIn: " ,，、").union(.whitespacesAndNewlines))
    }
}
