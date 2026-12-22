import Foundation

/// Quick add (your pick, 2026-11-23): Calendar tab → + → Reminder | Event → "call mom 5pm" → Return.
public enum QuickAddKind: String, Equatable, Sendable, CaseIterable {
    case reminder
    case event

    public var title: String { self == .reminder ? "Reminder" : "Event" }
}

/// What will be saved: read from your words by `QuickAddParser`, shown as the preview before you press Return.
public struct QuickAddDraft: Equatable, Sendable {
    public var kind: QuickAddKind
    /// Your words without the date and time ("call mom").
    public var title: String
    /// The day (midnight) it's on; nil: a reminder with no date.
    public var day: Date?
    /// The start; nil: no time (an all-day event, or a reminder due that day).
    public var start: Date?
    /// Events with a time: the end (1 h after the start unless you said otherwise).
    public var end: Date?
    /// "5pm" had passed today, so it moved to tomorrow (the preview says so by its date).
    public var movedToTomorrow = false
    /// "@Work": the calendar or Reminders list it goes in (its name as macOS spells it); nil: your default one.
    public var destination: String?

    public var isAllDay: Bool { kind == .event && start == nil }
}

/// Reads a day and a time out of a short line, on your Mac only. Its own small reader instead of macOS's
/// NSDataDetector: that one can't be given a clock, so its answers (and tests) would change with the day it runs.
/// Understands: 5pm · 5 pm · 5:30 p.m. · 5:30pm · 17:00 · noon · 3-4pm · 3pm–4:30pm · today · tonight · tomorrow · monday…sunday
/// · 28 nov · nov 28 2026 · 28/11 · 2026-12-03 · the 30th · day after tomorrow · in 3 days · next week · this weekend
/// (also "next friday", "mon") · 5 dec · dec 5 · "for 30 min" / "for 2h" / "for 1.5 hours".
public enum QuickAddParser {
    public static let defaultEventLength: TimeInterval = 3600
    /// "tonight" with no time.
    static let tonightHour = 20

    /// Nil when there's nothing left to call it (only a date, or nothing typed).
    public static func parse(_ text: String, kind: QuickAddKind, now: Date, calendar: Calendar) -> QuickAddDraft? {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var used = Set<Int>()

        // 1. The time: a range first ("3-4pm", "3pm - 4pm"), then a single time.
        var startMinutes: Int?
        var endMinutes: Int?
        var lengthMinutes: Int?
        joinSpaced(&words)
        // "in 2 hours", "in 30 min", "in an hour" (2026-12-11): from now, so it never moves to tomorrow.
        var fromNow: Date?
        for i in words.indices where fromNow == nil {
            if let found = relativeTime(words, at: i, now: now) {
                fromNow = found.date
                startMinutes = QuickAddDraft.minutes(of: found.date, calendar: calendar)
                used.formUnion(found.indices)
            }
        }
        for (i, word) in words.enumerated() where startMinutes == nil {
            if let range = timeRange(word) {
                (startMinutes, endMinutes) = range
                used.insert(i)
            } else if let minutes = time(word) {
                startMinutes = minutes
                used.insert(i)
            } else if lower(word) == "at", i + 1 < words.count, let minutes = hourOnly(words[i + 1]) {
                // "at 5": an hour without am/pm only counts after "at". Before 8 it's the afternoon (no 3 a.m. calls).
                startMinutes = minutes
                used.formUnion([i, i + 1])
            }
        }
        // 2. A length: "for 30 min", "for 2h", "for 1.5 hours".
        for (i, word) in words.enumerated() where lower(word) == "for" && !used.contains(i) && i + 1 < words.count {
            let unit = i + 2 < words.count ? words[i + 2] : nil
            if let minutes = length(words[i + 1], unit: unit) {
                lengthMinutes = minutes.value
                used.formUnion(minutes.usedUnit ? [i, i + 1, i + 2] : [i, i + 1])
                break
            }
        }
        // 3. The day.
        let today = calendar.startOfDay(for: now)
        var day: Date? = fromNow.map { calendar.startOfDay(for: $0) }
        var explicitDay = fromNow != nil
        for (i, word) in words.enumerated() where day == nil && !used.contains(i) {
            let w = lower(word)
            // "day after tomorrow", "in 3 days", "next week", "this weekend" (your ask, 2026-11-26: type the date in
            // the box). Before the single words, so "tomorrow" doesn't take "day after tomorrow".
            if let relative = relativeDay(words, at: i, today: today, calendar: calendar) {
                day = relative.day
                used.formUnion(relative.indices)
                explicitDay = true
                continue
            }
            switch w {
            case "today":
                day = today; used.insert(i)
            case "tonight":
                day = today; used.insert(i)
                if startMinutes == nil { startMinutes = tonightHour * 60 }
            case "tomorrow", "tmrw", "tmr":
                day = calendar.date(byAdding: .day, value: 1, to: today); used.insert(i)
            default:
                if let weekday = weekday(w) {
                    let isNext = i > 0 && lower(words[i - 1]) == "next"
                    day = nextDate(weekday: weekday, from: today, calendar: calendar, skippingToday: isNext)
                    used.insert(i)
                    if isNext { used.insert(i - 1) }
                } else if let date = monthDay(words, at: i, today: today, calendar: calendar)
                            ?? numericDate(w, at: i, today: today, calendar: calendar)
                            ?? ordinalDay(words, at: i, today: today, calendar: calendar) {
                    day = date.day
                    used.formUnion(date.indices)
                }
            }
            if day != nil { explicitDay = true }
        }

        // 4. What's left is the title, without the "at", "on", "by"… that led into a date or time.
        let leading: Set<String> = ["at", "on", "by", "from", "@"]
        for i in used.sorted() where i > 0 && !used.contains(i - 1) && leading.contains(lower(words[i - 1])) {
            used.insert(i - 1)
        }
        var titleWords = words.enumerated().filter { !used.contains($0.offset) }.map(\.element)
        let connectors: Set<String> = ["at", "on", "by", "from", "for", "-", "–", ",", "@"]
        while let last = titleWords.last, connectors.contains(lower(last)) { titleWords.removeLast() }
        while let first = titleWords.first, connectors.contains(lower(first)) { titleWords.removeFirst() }
        let title = titleWords.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !title.isEmpty else { return nil }

        // 5. Put it together.
        var draft = QuickAddDraft(kind: kind, title: title)
        if startMinutes != nil, day == nil { day = today }
        if kind == .event, day == nil { day = today }  // an event always has a day: all-day today
        // A reminder with no day typed is due today, all day (your pick, 2026-11-26: "milk" never showed anywhere).
        // The Day chip's "No date" still makes one with no date.
        if kind == .reminder, day == nil { day = today }
        draft.day = day
        guard let day, let startMinutes else { return draft }
        var start = day.addingTimeInterval(TimeInterval(startMinutes * 60))
        // A time already gone today, with no day said: tomorrow.
        if !explicitDay, start < now {
            start = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            draft.day = calendar.date(byAdding: .day, value: 1, to: day)
            draft.movedToTomorrow = true
        }
        draft.start = start
        if kind == .event {
            if let endMinutes {
                var end = start.addingTimeInterval(TimeInterval((endMinutes - startMinutes) * 60))
                if end <= start { end = end.addingTimeInterval(24 * 3600) }  // "11pm-1am"
                draft.end = end
            } else {
                draft.end = start.addingTimeInterval(lengthMinutes.map { TimeInterval($0 * 60) } ?? defaultEventLength)
            }
        }
        return draft
    }

    // MARK: Quick add v4 (your pick, 2026-11-25): fewer clicks

    /// Event or Reminder, guessed from your words until you switch it (Tab or a click). See `guess`.
    public static func suggestedKind(_ text: String) -> QuickAddKind { guess(text).kind }

    /// Quick add v5 (your pick, 2026-12-11): the kind guessed from your words, with the reason the form shows. In
    /// order: a word you switched before; an end time ("1-2pm", "for 30 min"); a to-do verb first ("call", "pay");
    /// a birthday or anniversary (all day); "with Sam"; somewhere to be ("dentist", "lunch"); a deadline ("by
    /// friday"); else a reminder. Rules, not a model: instant, offline, the same answer every time.
    public static func guess(_ text: String, learned: [String: QuickAddKind] = [:]) -> QuickAddGuess {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        joinSpaced(&words)
        let plain = words.map { lower($0).replacingOccurrences(of: "’s", with: "").replacingOccurrences(of: "'s", with: "") }
        if let key = learnKey(text), let kind = learned[key] { return QuickAddGuess(kind: kind, reason: .learned(key)) }
        if words.contains(where: { timeRange($0) != nil }) { return QuickAddGuess(kind: .event, reason: .endTime) }
        for (i, word) in plain.enumerated() where word == "for" && i + 1 < words.count {
            if length(words[i + 1], unit: i + 2 < words.count ? words[i + 2] : nil) != nil {
                return QuickAddGuess(kind: .event, reason: .endTime)
            }
        }
        if let first = plain.first(where: { !$0.isEmpty }), toDoVerbs.contains(first) {
            return QuickAddGuess(kind: .reminder, reason: .toDo(first))
        }
        if let occasion = plain.first(where: { occasions.contains($0) }) {
            return QuickAddGuess(kind: .event, reason: .occasion(occasion))
        }
        for (i, word) in plain.enumerated() where word == "with" && i + 1 < words.count {
            let next = words[i + 1].trimmingCharacters(in: .punctuationCharacters)
            if next.first?.isUppercase == true || people.contains(plain[i + 1]) {
                return QuickAddGuess(kind: .event, reason: .with(next.prefix(1).uppercased() + next.dropFirst()))
            }
        }
        if let place = plain.first(where: { places.contains($0) }) {
            return QuickAddGuess(kind: .event, reason: .place(place))
        }
        if let by = plain.firstIndex(of: "by"), by + 1 < plain.count { return QuickAddGuess(kind: .reminder, reason: .deadline) }
        return QuickAddGuess(kind: .reminder, reason: .nothing)
    }

    /// The word a switch is remembered by: the first plain word ("gym" in "gym 6pm"), not a time, a day or an @list.
    public static func learnKey(_ text: String) -> String? {
        let skip: Set<String> = ["today", "tonight", "tomorrow", "tmrw", "tmr", "next", "this", "in", "at", "on", "by",
                                 "the", "a", "an", "my"]
        for word in text.split(whereSeparator: \.isWhitespace).map(String.init) {
            let w = lower(word)
            guard !w.hasPrefix("@"), !w.isEmpty, w.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" || $0 == "-" }) else { continue }
            if skip.contains(w) || weekday(w) != nil || time(w) != nil { continue }
            return w
        }
        return nil
    }

    /// First words that mean a to-do: a reminder ("call mom 5pm", "book the dentist").
    static let toDoVerbs: Set<String> = [
        "call", "phone", "ring", "text", "email", "mail", "message", "ping", "reply", "respond", "ask", "tell",
        "buy", "get", "order", "pay", "send", "pick", "collect", "return", "renew", "submit", "file", "book",
        "schedule", "finish", "fix", "clean", "wash", "water", "feed", "take", "bring", "remind", "check",
        "review", "read", "write", "print", "sign", "cancel", "update", "upload", "download", "charge", "refill",
        "post", "ship", "follow", "prepare", "prep", "study", "do", "make", "plan", "pack", "drop", "transfer",
        "backup", "install", "clear", "sort", "fill", "register", "apply", "confirm", "invite"]
    /// A day to mark: an all-day event ("Sam's birthday dec 5").
    static let occasions: Set<String> = ["birthday", "bday", "b'day", "anniversary", "holiday", "vacation", "festival"]
    /// Somewhere to be at a time: an event ("dentist friday 4pm", "lunch tomorrow 1pm").
    static let places: Set<String> = [
        "lunch", "dinner", "breakfast", "brunch", "coffee", "drinks", "dentist", "doctor", "dr", "appointment", "appt",
        "interview", "class", "lecture", "exam", "flight", "meeting", "meet", "party", "sync", "standup", "stand-up",
        "1:1", "1on1", "one-on-one", "session", "movie", "concert", "match", "wedding", "haircut", "therapy",
        "checkup", "check-up", "workshop", "webinar", "demo", "conference", "seminar", "gym", "yoga", "workout",
        "practice", "rehearsal", "game", "date", "tuition", "training", "trip", "visit"]
    /// "with mom": people Brim knows without a capital letter.
    static let people: Set<String> = ["mom", "mum", "dad", "team", "friends", "family", "boss", "client", "manager",
                                      "everyone"]

    /// "@work" picks a calendar or list (Droppy's pattern): the first of `names` that starts with what follows the @,
    /// ignoring case and spaces ("@workp" → "Work Projects"). Returns that name and your words without the @word;
    /// nil when there's no @word or nothing matches (then the @word stays part of the title, so you see it).
    public static func destination(in text: String, names: [String]) -> (name: String, text: String)? {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let i = words.firstIndex(where: { $0.hasPrefix("@") && $0.count > 1 }) else { return nil }
        let wanted = squash(String(words[i].dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: ",.;!?")))
        guard !wanted.isEmpty, let name = names.first(where: { squash($0).hasPrefix(wanted) }) else { return nil }
        words.remove(at: i)
        return (name, words.joined(separator: " "))
    }

    /// "Work Projects" → "workprojects": how "@" compares names (case and spaces don't matter).
    public static func squash(_ s: some StringProtocol) -> String { s.lowercased().filter { !$0.isWhitespace } }

    // MARK: Pieces

    private static func lower(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.;!?"))
    }

    /// Times typed the way people type them, with spaces ("9 pm", "9-10 pm", "3pm - 4pm"), read as one word.
    private static func joinSpaced(_ words: inout [String]) {
        joinSpacedHalves(&words)
        joinSpacedRanges(&words)
    }

    /// "9 pm", "9:30 a.m.", "9-10 pm" (your question, 2026-11-26: why "9pm" had to be typed without a space): the
    /// am/pm joins the number before it, only when the two then read as a time ("I am" stays as is).
    private static func joinSpacedHalves(_ words: inout [String]) {
        var i = 1
        while i < words.count {
            let half = lower(words[i]).replacingOccurrences(of: ".", with: "")
            if ["am", "pm"].contains(half), words[i - 1].last?.isNumber == true {
                let joined = words[i - 1] + half
                if time(joined) != nil || timeRange(joined) != nil {
                    // Keep punctuation after it ("9 pm," → "9pm,") so the title around it reads the same.
                    let tail = String(words[i].reversed().prefix { ",;!?".contains($0) }.reversed())
                    words[i - 1] = joined + tail
                    words.remove(at: i)
                    continue
                }
            }
            i += 1
        }
    }

    /// "3pm - 4pm" / "3 - 4pm" typed with spaces: joined into one word, so the range reader sees it.
    private static func joinSpacedRanges(_ words: inout [String]) {
        var i = 0
        while i + 2 < words.count {
            if ["-", "–", "to"].contains(lower(words[i + 1])), timeRange(words[i] + "-" + words[i + 2]) != nil,
               (time(words[i]) != nil || hourOnly(words[i]) != nil || bareHour(words[i]) != nil) {
                words[i] = words[i] + "-" + words[i + 2]
                words.removeSubrange(i + 1...i + 2)
            }
            i += 1
        }
    }

    /// "5pm", "5:30pm", "5.30pm", "17:00", "noon". Minutes after midnight.
    static func time(_ word: String) -> Int? {
        let w = lower(word)
        if w == "noon" || w == "midday" { return 12 * 60 }
        var digits = w
        var half: String?
        for suffix in ["am", "pm", "a", "p"] where w.hasSuffix(suffix) {
            half = suffix.hasPrefix("a") ? "am" : "pm"
            digits = String(w.dropLast(suffix.count))
            break
        }
        let parts = digits.split(whereSeparator: { $0 == ":" || $0 == "." }).map(String.init)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]) else { return nil }
        let minute = parts.count == 2 ? Int(parts[1]) ?? -1 : 0
        guard (0...59).contains(minute), parts.count == 2 ? parts[1].count == 2 : true else { return nil }
        if let half {
            guard (1...12).contains(hour) else { return nil }
            let h = hour % 12 + (half == "pm" ? 12 : 0)
            return h * 60 + minute
        }
        // No am/pm: only a 24-hour time with minutes ("17:00"); a bare "5" is a number, not a time.
        guard parts.count == 2, (0...23).contains(hour) else { return nil }
        return hour * 60 + minute
    }

    /// "5" after "at": 1–7 → afternoon, 8–11 → morning, 12 → noon, 13–23 as is.
    private static func hourOnly(_ word: String) -> Int? {
        if let t = time(word) { return t }
        guard let hour = bareHour(word) else { return nil }
        if hour <= 7 { return (hour + 12) * 60 }
        return hour * 60
    }

    private static func bareHour(_ word: String) -> Int? {
        let w = lower(word)
        guard !w.isEmpty, w.allSatisfy(\.isNumber), let hour = Int(w), (1...23).contains(hour) else { return nil }
        return hour
    }

    /// "3-4pm", "3pm-4pm", "10:30-11am", "11-1pm", "15:00-16:30".
    static func timeRange(_ word: String) -> (Int, Int)? {
        let parts = lower(word).split(whereSeparator: { $0 == "-" || $0 == "–" }).map(String.init)
        guard parts.count == 2, let end = time(parts[1]) else { return nil }
        if let start = time(parts[0]) { return (start, end) }
        // The start without am/pm takes the end's: "3-4pm" is 3pm-4pm; "11-1pm" would start after it ends, so 11am.
        let endHalf = parts[1].hasSuffix("am") || parts[1].hasSuffix("a") ? "am" : parts[1].hasSuffix("pm") || parts[1].hasSuffix("p") ? "pm" : nil
        guard let endHalf, let start = time(parts[0] + endHalf) else { return nil }
        if start >= end, endHalf == "pm", let morning = time(parts[0] + "am") { return (morning, end) }
        return (start, end)
    }

    /// "30 min", "2h", "1.5 hours", "90m". Whether the unit was a word of its own.
    private static func length(_ word: String, unit: String?) -> (value: Int, usedUnit: Bool)? {
        let w = lower(word)
        let units: [(String, Double)] = [("hours", 60), ("hour", 60), ("hrs", 60), ("hr", 60), ("h", 60),
                                         ("minutes", 1), ("minute", 1), ("mins", 1), ("min", 1), ("m", 1)]
        for (name, factor) in units where w.hasSuffix(name) {
            if let n = Double(w.dropLast(name.count)), n > 0 { return (Int((n * factor).rounded()), false) }
        }
        guard let n = Double(w), n > 0, let unit else { return nil }
        let u = lower(unit)
        for (name, factor) in units where u == name { return (Int((n * factor).rounded()), true) }
        return nil
    }

    /// 1 = Sunday … 7 = Saturday, like `Calendar`.
    private static func weekday(_ w: String) -> Int? {
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let i = names.firstIndex(of: w) { return i + 1 }
        let short = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        if let i = short.firstIndex(of: w) { return i + 1 }
        if ["tues"].contains(w) { return 3 }
        if ["thur", "thurs"].contains(w) { return 5 }
        return nil
    }

    /// That weekday's next date: today if it's today (unless "next"), else the coming one.
    private static func nextDate(weekday: Int, from today: Date, calendar: Calendar, skippingToday: Bool) -> Date? {
        let current = calendar.component(.weekday, from: today)
        var ahead = (weekday - current + 7) % 7
        if ahead == 0, skippingToday { ahead = 7 }
        return calendar.date(byAdding: .day, value: ahead, to: today)
    }

    /// "5 dec" or "dec 5" (also "december 5th"): this year, or next year if it has passed.
    private static func monthDay(_ words: [String], at i: Int, today: Date, calendar: Calendar)
        -> (day: Date, indices: [Int])? {
        func month(_ w: String) -> Int? {
            let names = ["january", "february", "march", "april", "may", "june", "july", "august", "september",
                         "october", "november", "december"]
            if let m = names.firstIndex(of: w) { return m + 1 }
            if w.count >= 3, let m = names.firstIndex(where: { $0.hasPrefix(w) }) { return m + 1 }
            return nil
        }
        func dayNumber(_ w: String) -> Int? {
            let digits = w.replacingOccurrences(of: "st", with: "").replacingOccurrences(of: "nd", with: "")
                .replacingOccurrences(of: "rd", with: "").replacingOccurrences(of: "th", with: "")
            guard let n = Int(digits), (1...31).contains(n) else { return nil }
            return n
        }
        let w = lower(words[i])
        var pair: (month: Int, day: Int, indices: [Int])?
        if let m = month(w), w.count >= 3, i + 1 < words.count, let d = dayNumber(lower(words[i + 1])) {
            pair = (m, d, [i, i + 1])
        } else if let d = dayNumber(w), i + 1 < words.count, lower(words[i + 1]).count >= 3,
                  let m = month(lower(words[i + 1])) {
            pair = (m, d, [i, i + 1])
        }
        guard var pair else { return nil }
        // "3 dec 2026", "dec 3, 2026": the year you typed, never moved on.
        var year: Int?
        if let after = pair.indices.last.map({ $0 + 1 }), after < words.count, let y = Int(lower(words[after])),
           (2000...2100).contains(y) {
            year = y
            pair.indices.append(after)
        }
        return day(year: year, month: pair.month, day: pair.day, indices: pair.indices, today: today, calendar: calendar)
    }

    /// That date (or next year's, when no year was typed and it has passed); nil for a date that doesn't exist.
    private static func day(year: Int?, month: Int, day: Int, indices: [Int], today: Date, calendar: Calendar)
        -> (day: Date, indices: [Int])? {
        var parts = calendar.dateComponents([.year], from: today)
        if let year { parts.year = year }
        parts.month = month
        parts.day = day
        guard var date = calendar.date(from: parts), calendar.component(.day, from: date) == day else { return nil }
        if year == nil, date < today, let next = calendar.date(byAdding: .year, value: 1, to: date) { date = next }
        return (date, indices)
    }

    /// "28/11" or "11/28" in your Mac's order (day first in India), "28/11/2026", and "2026-12-03".
    private static func numericDate(_ w: String, at i: Int, today: Date, calendar: Calendar) -> (day: Date, indices: [Int])? {
        if w.contains("-") {
            let parts = w.split(separator: "-").map(String.init)
            guard parts.count == 3, parts[0].count == 4, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2])
            else { return nil }
            return day(year: y, month: m, day: d, indices: [i], today: today, calendar: calendar)
        }
        let parts = w.split(separator: "/").map(String.init)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let a = Int(parts[0]), let b = Int(parts[1]) else { return nil }
        var year = parts.count == 3 ? Int(parts[2]) : nil
        if let y = year, y < 100 { year = 2000 + y }
        let template = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: calendar.locale ?? .current) ?? "d/M"
        let dayFirst = (template.firstIndex(of: "d") ?? template.startIndex) < (template.firstIndex(of: "M") ?? template.endIndex)
        let (d, m) = dayFirst ? (a, b) : (b, a)
        guard (1...12).contains(m) else { return nil }
        return day(year: year, month: m, day: d, indices: [i], today: today, calendar: calendar)
    }

    /// "28th", "the 30th", "on the 1st": that day of this month, or of next month once it has passed.
    private static func ordinalDay(_ words: [String], at i: Int, today: Date, calendar: Calendar) -> (day: Date, indices: [Int])? {
        let w = lower(words[i])
        guard let suffix = ["st", "nd", "rd", "th"].first(where: { w.hasSuffix($0) }),
              let n = Int(w.dropLast(suffix.count)), (1...31).contains(n) else { return nil }
        var indices = [i]
        if i > 0, lower(words[i - 1]) == "the" { indices.append(i - 1) }
        var parts = calendar.dateComponents([.year, .month], from: today)
        for _ in 0..<12 {  // the next month that has that day (the 31st skips short months)
            parts.day = n
            if let date = calendar.date(from: parts), calendar.component(.day, from: date) == n, date >= today {
                return (date, indices)
            }
            parts.month = (parts.month ?? 1) + 1
        }
        return nil
    }

    /// "day after tomorrow", "in 3 days", "in 2 weeks", "next week" (its first day), "this weekend" / "weekend" (Saturday).
    private static func relativeDay(_ words: [String], at i: Int, today: Date, calendar: Calendar) -> (day: Date, indices: [Int])? {
        func word(_ k: Int) -> String? { k < words.count ? lower(words[k]) : nil }
        let w = lower(words[i])
        if w == "day", word(i + 1) == "after", ["tomorrow", "tmrw", "tmr"].contains(word(i + 2) ?? "") {
            return calendar.date(byAdding: .day, value: 2, to: today).map { ($0, [i, i + 1, i + 2]) }
        }
        if w == "in", let n = word(i + 1).flatMap({ Int($0) }), (1...365).contains(n), let unit = word(i + 2) {
            if ["day", "days"].contains(unit) { return calendar.date(byAdding: .day, value: n, to: today).map { ($0, [i, i + 1, i + 2]) } }
            if ["week", "weeks"].contains(unit) { return calendar.date(byAdding: .day, value: 7 * n, to: today).map { ($0, [i, i + 1, i + 2]) } }
        }
        if w == "next", word(i + 1) == "week" {
            let start = nextDate(weekday: calendar.firstWeekday, from: today, calendar: calendar, skippingToday: true)
            return start.map { ($0, [i, i + 1]) }
        }
        if w == "weekend" || (w == "this" && word(i + 1) == "weekend") {
            let indices = w == "this" ? [i, i + 1] : [i]
            return nextDate(weekday: 7, from: today, calendar: calendar, skippingToday: false).map { ($0, indices) }
        }
        return nil
    }

    /// "in 2 hours", "in 30 min", "in 90m", "in an hour", "in half an hour": that moment, to the minute.
    private static func relativeTime(_ words: [String], at i: Int, now: Date) -> (date: Date, indices: [Int])? {
        func word(_ k: Int) -> String? { k < words.count ? lower(words[k]) : nil }
        guard lower(words[i]) == "in", let next = word(i + 1) else { return nil }
        var minutes: Int?
        var indices = [i]
        if ["an", "a"].contains(next), ["hour", "hr"].contains(word(i + 2) ?? "") {
            minutes = 60; indices += [i + 1, i + 2]
        } else if next == "half", ["an", "a"].contains(word(i + 2) ?? ""), ["hour", "hr"].contains(word(i + 3) ?? "") {
            minutes = 30; indices += [i + 1, i + 2, i + 3]
        } else if let found = length(words[i + 1], unit: i + 2 < words.count ? words[i + 2] : nil) {
            minutes = found.value
            indices += found.usedUnit ? [i + 1, i + 2] : [i + 1]
        }
        guard let minutes, minutes <= 24 * 60 else { return nil }
        let at = now.addingTimeInterval(TimeInterval(minutes * 60))
        return (Date(timeIntervalSinceReferenceDate: (at.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60), indices)
    }
}

/// Why quick add guessed Reminder or Event: shown under the box ("Event, because it's with Sam").
public struct QuickAddGuess: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// You switched a line starting with this word before.
        case learned(String)
        case endTime
        case toDo(String)
        case occasion(String)
        case with(String)
        case place(String)
        case deadline
        case nothing
    }

    public var kind: QuickAddKind
    public var reason: Reason

    public init(kind: QuickAddKind, reason: Reason) {
        self.kind = kind
        self.reason = reason
    }

    /// "It's with Sam": why, in plain words under the kind chip (Brim's copy style: one line, if this → you get this).
    public var because: String {
        switch reason {
        case .learned(let word): "You switched “\(word)” before"
        case .endTime: "It has an end time"
        case .toDo(let word): "“\(word)” is a to-do"
        case .occasion(let word): "A \(word == "bday" || word == "b'day" ? "birthday" : word) is a day to mark"
        case .with(let name): "It’s with \(name)"
        case .place(let word): "“\(word)” is somewhere to be"
        case .deadline: "It has a deadline"
        case .nothing: "Nothing says it’s an event"
        }
    }
}

extension QuickAddDraft {
    /// The preview: "Reminder · Today 5:00 PM", "Event · Tue 25 Nov, 10:00–11:00 AM", "Event · Fri 28 Nov · all day".
    @MainActor
    public func summary(now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        var c = calendar
        c.locale = locale
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: Clock.locale(base: locale), calendar: c,
                                    timeZone: c.timeZone)
        func dayName(_ day: Date) -> String {
            if c.isDate(day, inSameDayAs: now) { return "Today" }
            if let tomorrow = c.date(byAdding: .day, value: 1, to: now), c.isDate(day, inSameDayAs: tomorrow) { return "Tomorrow" }
            return day.formatted(Date.FormatStyle(locale: locale, calendar: c, timeZone: c.timeZone)
                .weekday(.abbreviated).day().month(.abbreviated))
        }
        var text = kind.title
        guard let day else { return text + " · no date" }
        text += " · " + dayName(day)
        if let start {
            text += " " + start.formatted(time)
            if let end { text += "–" + end.formatted(time) }
        } else if kind == .event {
            text += " · all day"
        }
        if let destination { text += " · " + destination }
        return text
    }
}

/// Saves to Reminders or Calendar. A protocol, so the store's tests never touch your real lists.
@MainActor
public protocol QuickAddService: AnyObject {
    /// Saves it; the new item's identifier (for Undo).
    func add(_ draft: QuickAddDraft) async throws -> String
    /// Deletes only the item Quick add just made.
    func remove(identifier: String) async
    /// The calendars (events) or Reminders lists (reminders) "@" can pick, by name.
    func destinations(for kind: QuickAddKind) -> [String]
    /// Asks macOS for access, so "@" can list them (the list's "Allow" row); true once Brim may see them.
    func allowDestinations(for kind: QuickAddKind) async -> Bool
    /// Your default list or calendar's name (the one Siri uses), for the list chip; nil before access.
    func defaultDestination(for kind: QuickAddKind) -> String?
    /// macOS hasn't asked yet: the first add will ask (the form says so first).
    func needsAccess(for kind: QuickAddKind) -> Bool
    /// "✓ Added to…" clicked: that item in Reminders or Calendar.
    func open(identifier: String, kind: QuickAddKind)
}

public extension QuickAddService {
    /// Services without lists (tests, the site capture): "@" never matches, your default one is used.
    func destinations(for kind: QuickAddKind) -> [String] { [] }
    func allowDestinations(for kind: QuickAddKind) async -> Bool { false }
    func defaultDestination(for kind: QuickAddKind) -> String? { nil }
    func needsAccess(for kind: QuickAddKind) -> Bool { false }
    func open(identifier: String, kind: QuickAddKind) {}
}

public enum QuickAddError: Error, Equatable {
    /// You said no to Reminders or Calendar (macOS asks once).
    case noAccess(QuickAddKind)
    /// No default list or calendar to put it in.
    case noList(QuickAddKind)
    case failed

    public var message: String {
        switch self {
        case .noAccess(.reminder): "Brim can't add to Reminders: allow it in System Settings → Privacy → Reminders"
        case .noAccess(.event): "Brim can't add to Calendar: allow it in Settings → Calendar"
        case .noList(.reminder): "No Reminders list to add to"
        case .noList(.event): "No calendar to add to"
        case .failed: "Couldn't add it. Try again."
        }
    }
}

/// What you changed with the chips under the text (Quick add v2–v3, 2026-11-23). A chip you touched wins over your
/// words; one you didn't keeps what the words say.
public struct QuickAddPicks: Equatable, Sendable {
    public enum Day: Equatable, Sendable {
        /// A reminder with no date.
        case none
        /// That day (midnight).
        case on(Date)
    }

    public var day: Day?
    /// The start, in minutes after midnight (the time wheels).
    public var startMinutes: Int?
    /// Events: the end, in minutes after midnight (the Ends wheels).
    public var endMinutes: Int?
    /// No time: an all-day event, or a reminder due that day.
    public var noTime = false

    public init(day: Day? = nil, startMinutes: Int? = nil, endMinutes: Int? = nil, noTime: Bool = false) {
        self.day = day
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.noTime = noTime
    }

    public var isEmpty: Bool { self == QuickAddPicks() }
}

extension QuickAddDraft {
    /// The draft with your chips applied. Moving the start keeps the event's length (like Apple Calendar). An end you
    /// picked before the start is the next morning when that makes a night event of up to 12 h (11 PM → 1 AM, your
    /// report 2026-11-25: it used to save 11 PM → midnight); otherwise (you moved the start past your end) start + 1 h.
    public func applying(_ picks: QuickAddPicks, now: Date, calendar: Calendar) -> QuickAddDraft {
        guard !picks.isEmpty else { return self }
        var draft = self
        let parsedLength = start.flatMap { s in end.map { $0.timeIntervalSince(s) } }
        let today = calendar.startOfDay(for: now)
        // The day.
        switch picks.day {
        case .none?: draft.day = nil
        case .on(let day)?: draft.day = calendar.startOfDay(for: day)
        case nil: break
        }
        if picks.day != nil || picks.startMinutes != nil { draft.movedToTomorrow = false }
        // The start.
        var startMinutes = start.map { Self.minutes(of: $0, calendar: calendar) }
        if picks.noTime { startMinutes = nil } else if let picked = picks.startMinutes { startMinutes = picked }
        if let startMinutes {
            let day = draft.day ?? today
            draft.day = day
            draft.start = day.addingTimeInterval(TimeInterval(startMinutes * 60))
        } else {
            draft.start = nil
        }
        if kind == .event, draft.day == nil { draft.day = today }  // an event always has a day
        // The end.
        if kind == .event, let start = draft.start {
            var end = start.addingTimeInterval(parsedLength ?? QuickAddParser.defaultEventLength)
            if let endMinutes = picks.endMinutes, let day = draft.day {
                end = day.addingTimeInterval(TimeInterval(endMinutes * 60))
                if end <= start {
                    let overnight = end.addingTimeInterval(24 * 3600)
                    end = overnight.timeIntervalSince(start) <= 12 * 3600
                        ? overnight : start.addingTimeInterval(QuickAddParser.defaultEventLength)
                }
            }
            draft.end = end
        } else {
            draft.end = nil
        }
        return draft
    }

    public static func minutes(of date: Date, calendar: Calendar) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
}

/// The time wheels' columns (your picks 2026-11-23: hour, every minute, AM/PM; 0–23 and no AM/PM in 24-hour).
public struct WheelTime: Equatable, Sendable {
    /// 1…12
    public var hour: Int
    /// 0…59
    public var minute: Int
    public var pm: Bool

    /// Every minute (your ask, 2026-11-23: 0–59 on a looping wheel; was 5-minute steps).
    public static let minuteStep = 1

    /// From minutes after midnight (rounded to `minuteStep`).
    public init(minutes: Int) {
        let rounded = ((minutes + Self.minuteStep / 2) / Self.minuteStep * Self.minuteStep) % (24 * 60)
        let h24 = rounded / 60
        hour = h24 % 12 == 0 ? 12 : h24 % 12
        minute = rounded % 60
        pm = h24 >= 12
    }

    public init(hour: Int, minute: Int, pm: Bool) {
        self.hour = hour
        self.minute = minute
        self.pm = pm
    }

    public var minutes: Int { ((hour % 12) + (pm ? 12 : 0)) * 60 + minute }

    /// The 12-hour wheel scrolled from row `fromRow` to row `toRow` (its rows are 1…12 repeated, row r showing hour
    /// r % 12 + 1): how many times it passed between 11 and 12. Each pass flips AM/PM, like iOS (your report,
    /// 2026-11-25: 11 PM → 1 stayed PM). Passing 12 → 1 doesn't flip; a fast flick past several 12s flips each time.
    public static func halfDayTurns(fromRow: Int, toRow: Int) -> Int {
        func twelves(through row: Int) -> Int { row < 11 ? 0 : (row - 11) / 12 + 1 }
        return twelves(through: max(fromRow, toRow)) - twelves(through: min(fromRow, toRow))
    }
}
