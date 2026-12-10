import Foundation

/// A calendar's colour in sRGB (0…1), for the event's bar and the reminder's dot.
public struct CalendarColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let fallback = CalendarColor(red: 0.25, green: 0.55, blue: 1)
}

/// One event from your calendars, reduced to what the island shows (F8).
public struct CalendarEvent: Equatable, Sendable, Identifiable {
    /// The calendar's identifier plus the start: repeating events share one identifier, and a moved event
    /// gets a new id (so it reminds you again at its new time).
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// You declined it: never shown, never reminds you (PRD F8).
    public var declined: Bool
    public var color: CalendarColor
    /// Zoom, Meet, Teams or FaceTime: the Join button.
    public var meetingURL: URL?
    /// Where a click on the event goes: the event itself in Apple's Calendar app (your question, 2026-10-05).
    public var openURL: URL?
    /// Which of your calendars it's in (`CalendarSource.id`): Settings → Calendar can switch a calendar off.
    public var calendarID: String?
    /// Calendar v2's 🗑 (your pick, 2026-11-25): only your own events, in a calendar you can change, with nobody
    /// invited (deleting one of those would cancel it for everyone; that stays in Apple's Calendar app).
    public var canDelete: Bool
    /// A Reminders item due that day (Calendar v2, 2026-11-26: so reminders can be deleted too); start = end = due.
    /// Only the day list shows these: they never count as your next event and never remind you.
    public var isReminder: Bool

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, declined: Bool = false,
                color: CalendarColor = .fallback, meetingURL: URL? = nil, openURL: URL? = nil, calendarID: String? = nil,
                canDelete: Bool = false, isReminder: Bool = false) {
        self.isReminder = isReminder
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.declined = declined
        self.color = color
        self.meetingURL = meetingURL
        self.openURL = openURL
        self.calendarID = calendarID
        self.canDelete = canDelete
    }

    /// Apple's Calendar app showing one event, from the event's calendar item identifier: `ical://ekevent/<id>`, the
    /// link MeetingBar uses too. Calendar opens on that event's day with the event selected.
    public static func calendarAppURL(itemID: String) -> URL? {
        guard !itemID.isEmpty, let path = itemID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return nil
        }
        return URL(string: "ical://ekevent/" + path)
    }
}

/// One of your calendars (iCloud, Google, Holidays, Birthdays…), to switch on or off in Settings → Calendar
/// (0.18.2; on the MVP checklist since P-4).
public struct CalendarSource: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// The account it belongs to ("iCloud", your Gmail address, "Other").
    public var account: String
    public var color: CalendarColor

    public init(id: String, title: String, account: String, color: CalendarColor) {
        self.id = id
        self.title = title
        self.account = account
        self.color = color
    }
}

/// Finds a Zoom, Meet, Teams or FaceTime link in an event's URL, location or notes (PRD F8: Join).
public enum MeetingLink {
    static let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "facetime.apple.com"]

    public static func find(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) where !text.isEmpty {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = match.url, url.scheme?.hasPrefix("http") == true,
                      let host = url.host?.lowercased() else { continue }
                if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }
}

/// Which event the island shows, what its countdown says, and when the next reminder is due. Pure, so tested.
public enum CalendarRules {
    /// The reminder comes 5 minutes before the start (PRD F8).
    public static let reminderLead: TimeInterval = 5 * 60

    /// Events from the calendars you left on (Settings → Calendar). An event Brim can't place stays.
    public static func visible(_ events: [CalendarEvent], hidden: Set<String>) -> [CalendarEvent] {
        guard !hidden.isEmpty else { return events }
        return events.filter { event in event.calendarID.map { !hidden.contains($0) } ?? true }
    }

    /// Timed and not declined: the only events Brim shows or reminds you of (all-day ones never alert).
    static func counts(_ event: CalendarEvent) -> Bool { !event.isAllDay && !event.declined }

    /// The open island's event: the first one today that hasn't ended (one in progress stays until it ends).
    public static func next(in events: [CalendarEvent], now: Date, calendar: Calendar = .current) -> CalendarEvent? {
        events.filter { counts($0) && $0.end > now && ($0.start <= now || calendar.isDate($0.start, inSameDayAs: now)) }
            .min { $0.start < $1.start }
    }

    /// The Calendar tab's agenda (decision 7): today's timed events you haven't declined, in order, the ones that
    /// ended included (dimmed there), plus one still running from yesterday.
    public static func agenda(in events: [CalendarEvent], now: Date, calendar: Calendar = .current) -> [CalendarEvent] {
        events.filter { counts($0) && (calendar.isDate($0.start, inSameDayAs: now) || ($0.start <= now && $0.end > now)) }
            .sorted { $0.start < $1.start }
    }

    /// "in 5 min", "in 1 h 20 min", or "now" once it has started. Rounds up, so a reminder a few
    /// milliseconds late still says "in 5 min".
    public static func countdown(to start: Date, now: Date) -> String {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        guard minutes > 0 else { return "now" }
        guard minutes >= 60 else { return "in \(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "in \(hours) h" : "in \(hours) h \(rest) min"
    }

    /// Calendar v2's ‹ › arrows: one day's timed events you haven't declined, in order, including ones that started the
    /// day before and run into it.
    public static func dayAgenda(in events: [CalendarEvent], day: Date, calendar: Calendar = .current) -> [CalendarEvent] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return events.filter { counts($0) && $0.start < end && $0.end > start }.sorted { $0.start < $1.start }
    }

    /// The day row's name: "Today", otherwise the date, "Thu 26 Nov" (your pick, 2026-11-25: Tomorrow and Yesterday
    /// show their dates too; the corner already says today's).
    public static func dayLabel(_ day: Date, today: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        calendar.isDate(day, inSameDayAs: today) ? "Today" : shortDate(day, calendar: calendar, locale: locale)
    }

    /// What VoiceOver says for the day row: "Tomorrow, Thu 26 Nov" (the relative word still helps when it's heard).
    public static func daySpoken(_ day: Date, today: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let a = calendar.startOfDay(for: today), b = calendar.startOfDay(for: day)
        let date = shortDate(day, calendar: calendar, locale: locale)
        switch calendar.dateComponents([.day], from: a, to: b).day ?? 0 {
        case 0: return "Today, \(date)"
        case 1: return "Tomorrow, \(date)"
        case -1: return "Yesterday, \(date)"
        default: return date
        }
    }

    /// The Calendar corner's red line under the time: "WED 25 NOV" (your pick, 2026-11-25: the month, no week number).
    public static func cornerDate(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        shortDate(date, calendar: calendar, locale: locale).uppercased(with: locale)
    }

    /// "Wed 25 Nov": always weekday, day, month, in that order and without commas (your pick), whatever the Mac's
    /// region would order them ("Wed, Nov 25" in the US). The words are the region's language.
    static func shortDate(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        func part(_ style: Date.FormatStyle) -> String { date.formatted(style) }
        let base = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let weekday = part(base.weekday(.abbreviated)).trimmingCharacters(in: .punctuationCharacters)
        let month = part(base.month(.abbreviated)).trimmingCharacters(in: .punctuationCharacters)
        return "\(weekday) \(calendar.component(.day, from: date)) \(month)"
    }

    /// An event's time as a range, AM/PM said once when both share it: "3:00 – 4:00 PM", "11:00 PM – 1:00 AM",
    /// "15:00 – 16:00" (Calendar v2, your pick 2026-11-25: the end time instead of "until").
    @MainActor
    public static func timeRange(_ start: Date, _ end: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        timeRange(Clock.time(start, calendar: calendar), Clock.time(end, calendar: calendar))
    }

    static func timeRange(_ start: String, _ end: String) -> String {
        let gaps: Set<Character> = [" ", "\u{202F}", "\u{00A0}"]
        if let i = start.lastIndex(where: { gaps.contains($0) }), let j = end.lastIndex(where: { gaps.contains($0) }) {
            let a = start[start.index(after: i)...], b = end[end.index(after: j)...]
            if a == b, !a.isEmpty, a.allSatisfy({ !$0.isNumber }) { return String(start[..<i]) + " – " + end }
        }
        return start + " – " + end
    }

    /// A two-finger swipe on the Calendar's events (2026-11-25): fingers left = the next day, right = the day before,
    /// like Apple's Calendar. `dx` is how far the fingers moved (points, right +), `speed` their speed as they lifted.
    /// A short slow nudge does nothing.
    public static func daySwipe(dx: Double, speed: Double) -> Int {
        guard abs(dx) >= 40 || (abs(dx) >= 12 && abs(speed) >= 400) else { return 0 }
        return dx < 0 ? 1 : -1
    }

    /// The next reminder: 5 minutes before each upcoming event, soonest first, skipping ones already shown.
    /// An event already inside those 5 minutes (just added, or Brim just started) reminds you straight away.
    public static func nextReminder(in events: [CalendarEvent], now: Date, shown: Set<String>) -> (event: CalendarEvent, at: Date)? {
        events.filter { counts($0) && $0.start > now && !shown.contains($0.id) }
            .map { (event: $0, at: max($0.start.addingTimeInterval(-reminderLead), now)) }
            .min { $0.at < $1.at }
    }
}

/// Your calendars: EventKit (live) or a fake (tests).
@MainActor
public protocol CalendarService: AnyObject {
    var availability: Availability { get }
    /// Asks macOS the first time; afterwards returns the answer you gave.
    func requestAccess() async -> Bool
    /// Today's events, plus any still running from yesterday, from every calendar.
    func eventsToday() -> [CalendarEvent]
    /// One whole day's events (Calendar v2's ‹ › arrows), including ones running into it from the day before.
    func events(on day: Date) -> [CalendarEvent]
    /// Your calendars, for Settings → Calendar (empty without access).
    func calendars() -> [CalendarSource]
    /// Something changed: an event, the day, the time zone, or the Mac woke up.
    var changes: AsyncStream<Void> { get }
    func start()
    /// Deletes this one event (a repeating event: only this time). False when it couldn't (then it's still there).
    func delete(_ event: CalendarEvent) async -> Bool
    /// Reminders due that day and not done yet (none without Reminders access; it never asks).
    func reminders(on day: Date) async -> [CalendarEvent]
    /// Ticks a reminder done in Apple's Reminders. False when it couldn't (then it stays as it was).
    func complete(_ reminder: CalendarEvent) async -> Bool
}

public extension CalendarService {
    /// Services without Reminders (fakes, the site capture).
    func reminders(on day: Date) async -> [CalendarEvent] { [] }
    func complete(_ reminder: CalendarEvent) async -> Bool { false }

    /// Services that can't change your calendars (the site capture): nothing is deleted.
    func delete(_ event: CalendarEvent) async -> Bool { false }

    /// Services that only know today (fakes, the site capture): today's events on today, nothing on other days.
    func events(on day: Date) -> [CalendarEvent] {
        Calendar.current.isDateInToday(day) ? eventsToday() : []
    }
}
