import Observation
import SwiftUI
import BrimCore

/// Quick add (your pick, 2026-11-23): what you type, the chips, the live preview, saving, and the 4 s
/// "✓ Added · Undo". v2: it lives inside the island's Calendar tab. Settings → Calendar → Quick add, off by default.
@Observable
public final class QuickAddStore {
    public enum Phase: Equatable {
        case typing
        case saving
        /// Saved: "✓ Added" with Undo, then the form closes.
        case added(summary: String)
        case failed(String)
    }

    /// The form is in the Calendar tab (and the island holds the keyboard).
    public private(set) var isOpen = false
    /// Event or Reminder: guessed from your words (a time range or a length is an event) until you click one
    /// (Quick add v4, 2026-11-25: one click fewer most times).
    public var kind: QuickAddKind {
        get { pickedKind ?? QuickAddParser.suggestedKind(text) }
        set {
            let old = kind
            pickedKind = newValue
            if newValue != old, case .failed = phase { phase = .typing }
        }
    }
    /// The kind you clicked; nil: Brim's guess.
    public private(set) var pickedKind: QuickAddKind?
    /// Your calendar and list names for "@", read once each time the form opens (not on every key you type).
    @ObservationIgnored private var names: [QuickAddKind: [String]] = [:]

    private func destinations(for kind: QuickAddKind) -> [String] {
        if let known = names[kind] { return known }
        let read = service.destinations(for: kind)
        names[kind] = read
        return read
    }
    public var text = "" {
        didSet { if case .failed = phase { phase = .typing } }
    }
    /// What you changed with the chips: wins over your words.
    public var picks = QuickAddPicks()
    public private(set) var phase: Phase = .typing

    /// How long "✓ Added · Undo" stays before the form closes.
    @ObservationIgnored var undoWindow: Duration = .seconds(4)
    @ObservationIgnored private let service: any QuickAddService
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private var lastAdded: String?
    @ObservationIgnored private var closing: Task<Void, Never>?

    public init(service: any QuickAddService, now: @escaping () -> Date = Date.init,
                calendar: @escaping () -> Calendar = { Calendar.current }) {
        self.service = service
        self.now = now
        self.calendar = calendar
    }

    /// What Return would save; nil while there's nothing to call it.
    public var draft: QuickAddDraft? {
        let kind = kind
        let at = QuickAddParser.destination(in: text, names: destinations(for: kind))
        var draft = QuickAddParser.parse(at?.text ?? text, kind: kind, now: now(), calendar: calendar())?
            .applying(picks, now: now(), calendar: calendar())
        draft?.destination = at?.name
        return draft
    }

    // MARK: "@" list (your report, 2026-11-26: nothing showed after "@")

    /// The "@word" you're typing at the end: what follows the @ ("" for a lone "@"); nil when you aren't typing one.
    private var mentionTyped: String? {
        guard phase == .typing, editing == nil, let last = text.last, !last.isWhitespace,
              let word = text.split(whereSeparator: \.isWhitespace).last, word.hasPrefix("@") else { return nil }
        return QuickAddParser.squash(word.dropFirst())
    }

    /// The list under the text while you type "@…": the calendars (events) or lists (reminders) it could mean.
    /// Empty once what you typed is a whole name, so Return saves instead of completing.
    public var mentionMatches: [String] {
        guard let typed = mentionTyped else { return [] }
        _ = namesRead
        let names = destinations(for: kind)
        if !typed.isEmpty, names.contains(where: { QuickAddParser.squash($0) == typed }) { return [] }
        return Array(names.filter { QuickAddParser.squash($0).hasPrefix(typed) }.prefix(4))
    }

    /// "@" typed, but Brim may not see your lists yet: the list shows one "Allow" row instead.
    public var mentionNeedsAccess: Bool {
        _ = namesRead
        return mentionTyped != nil && destinations(for: kind).isEmpty
    }
    /// Bumped when the names may have changed (access given), so the list redraws.
    private var namesRead = 0
    /// You clicked Allow and macOS said no (or asked before): where to change it.
    public private(set) var accessRefused = false

    /// A name from the list: it replaces your "@wo" with "@WorkProjects " (spaces dropped so it stays one word).
    public func pickMention(_ name: String) {
        guard mentionTyped != nil, let at = text.lastIndex(of: "@") else { return }
        text = String(text[..<at]) + "@" + name.filter { !$0.isWhitespace } + " "
        Usage.note("quickAdd.at")
    }

    /// Return while the list shows: the first name, like Tab in a search field. False: no list, save as usual.
    public func completeMention() -> Bool {
        guard let first = mentionMatches.first else { return false }
        pickMention(first)
        return true
    }

    public func allowDestinations() async {
        let kind = kind
        if await service.allowDestinations(for: kind) {
            names[kind] = nil
            accessRefused = false
            namesRead += 1  // read the names again and redraw the list
        } else {
            accessRefused = true
        }
    }

    /// The chips' view of what you've set: the draft, or before you've typed a title, the same with a stand-in one,
    /// so Day and Add time work (and show what you picked) from the start (polish, 2026-11-26: they looked off).
    var shape: QuickAddDraft? {
        if let draft { return draft }
        let kind = kind
        let at = QuickAddParser.destination(in: text, names: destinations(for: kind))
        return QuickAddParser.parse((at?.text ?? text) + " x", kind: kind, now: now(), calendar: calendar())?
            .applying(picks, now: now(), calendar: calendar())
    }

    /// The line under the form.
    public var preview: String {
        switch phase {
        case .added(let summary): return "✓ Added · " + summary
        case .failed(let message): return message
        case .saving: return "Adding…"
        case .typing:
            if accessRefused, mentionNeedsAccess, phase == .typing {
                return "Allow Brim in System Settings › Privacy › " + (kind == .reminder ? "Reminders" : "Calendars")
            }
            // Not "Try: call mom 5pm" again (the box already says it): the two tricks that save clicks.
            guard let draft else { return text.isEmpty ? "1-2pm makes an event · @ picks a calendar" : "Add a few words to call it" }
            return draft.summary(now: now(), calendar: calendar())
        }
    }

    // MARK: Chips and pickers (v3)

    /// The picker open under the text: the month grid, or the time wheels for the start or the end.
    public enum Editor: Equatable { case date, start, end }
    public private(set) var editing: Editor?
    /// The month the grid shows (its first day).
    public private(set) var shownMonth = Date()

    /// The form's real height, measured as it draws (fix 2026-11-23: fixed numbers were too small and the island cut
    /// off Done, so you couldn't leave the pickers).
    public var measuredHeight: CGFloat?

    /// The form's height for what's open (the island sizes to it): what was measured, or a first guess until then.
    public var formHeight: CGFloat {
        if let measuredHeight { return measuredHeight }
        switch editing {
        case nil: return 140
        case .date?: return 280
        case .start?, .end?: return 250
        }
    }

    public func dayName(_ day: Date) -> String {
        let c = calendar()
        if c.isDate(day, inSameDayAs: now()) { return "Today" }
        if let tomorrow = c.date(byAdding: .day, value: 1, to: now()), c.isDate(day, inSameDayAs: tomorrow) { return "Tomorrow" }
        return day.formatted(Date.FormatStyle(calendar: c, timeZone: c.timeZone).weekday(.abbreviated).day().month(.abbreviated))
    }

    /// The Day chip's label.
    public var dayLabel: String {
        guard let draft = shape else { return "Day" }
        guard let day = draft.day else { return "No date" }
        return dayName(day)
    }

    /// The quick days above the grid: Today, Tomorrow, the coming Saturday, next Monday.
    public var quickDays: [(label: String, day: Date)] {
        let c = calendar()
        let today = c.startOfDay(for: now())
        func next(_ weekday: Int, after: Int) -> Date? {
            guard let from = c.date(byAdding: .day, value: after, to: today) else { return nil }
            return c.nextDate(after: from, matching: DateComponents(weekday: weekday), matchingPolicy: .nextTime)
        }
        var days: [(String, Date)] = [("Today", today)]
        if let tomorrow = c.date(byAdding: .day, value: 1, to: today) { days.append(("Tomorrow", tomorrow)) }
        if let saturday = next(7, after: 1) { days.append(("Weekend", saturday)) }
        if let monday = next(2, after: 1) { days.append(("Next week", monday)) }
        return days
    }

    /// The grid's rows of 7, from the week your Mac starts on; nil before the 1st and after the last day.
    public var monthCells: [Date?] {
        let c = calendar()
        guard let range = c.range(of: .day, in: .month, for: shownMonth) else { return [] }
        let first = c.component(.weekday, from: shownMonth)
        let lead = (first - c.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead)
        for day in range { cells.append(c.date(byAdding: .day, value: day - 1, to: shownMonth)) }
        while cells.count % 7 != 0 { cells.append(nil) }  // only the rows this month needs (5 or 6)
        return cells
    }

    /// The weekday initials over the grid, in your Mac's order.
    public var weekdayInitials: [String] {
        let c = calendar()
        let symbols = c.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[(c.firstWeekday - 1 + $0) % 7] }
    }

    public var monthTitle: String {
        shownMonth.formatted(Date.FormatStyle(calendar: calendar(), timeZone: calendar().timeZone).month(.wide).year())
    }

    public func isPast(_ day: Date) -> Bool { day < calendar().startOfDay(for: now()) }

    public func isToday(_ day: Date) -> Bool { calendar().isDate(day, inSameDayAs: now()) }

    public func isPicked(_ day: Date) -> Bool {
        guard let picked = shape?.day else { return false }
        return calendar().isDate(day, inSameDayAs: picked)
    }

    public func openDate() {
        let c = calendar()
        let day = shape?.day ?? now()
        shownMonth = c.date(from: c.dateComponents([.year, .month], from: day)) ?? day
        editing = .date
    }

    public func moveMonth(by months: Int) {
        if let moved = calendar().date(byAdding: .month, value: months, to: shownMonth) { shownMonth = moved }
    }

    public func pick(day: Date) {
        picks.day = .on(calendar().startOfDay(for: day))
        editing = nil
    }

    public func pickNoDate() {
        picks.day = QuickAddPicks.Day.none
        picks.noTime = true
        picks.startMinutes = nil
        editing = nil
    }

    /// The Time chip: "3:00 PM – 4:00 PM" (events) or "5:00 PM"; nil: no time.
    public var timeLabel: String? {
        guard let draft = shape, let start = draft.start else { return nil }
        let style = Clock.style(calendar: calendar())
        guard let end = draft.end else { return start.formatted(style) }
        return start.formatted(style) + " – " + end.formatted(style)
    }

    public func label(for editor: Editor) -> String {
        let style = Clock.style(calendar: calendar())
        switch editor {
        case .start: return "Starts " + (shape?.start?.formatted(style) ?? "")
        case .end: return "Ends " + (shape?.end?.formatted(style) ?? "")
        case .date: return dayLabel
        }
    }

    /// Opens the wheels; with no time yet, the next whole hour first.
    public func openTime(_ editor: Editor = .start) {
        if shape?.start == nil {
            let c = calendar()
            let next = c.nextDate(after: now(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? now()
            picks.noTime = false
            picks.startMinutes = QuickAddDraft.minutes(of: next, calendar: c)
        }
        editing = editor
    }

    /// What the wheels show for the start or the end.
    public func wheel(for editor: Editor) -> WheelTime {
        let c = calendar()
        let date = editor == .end ? shape?.end : shape?.start
        return WheelTime(minutes: date.map { QuickAddDraft.minutes(of: $0, calendar: c) } ?? 9 * 60)
    }

    public func setWheel(_ time: WheelTime, for editor: Editor) {
        picks.noTime = false
        if editor == .end {
            picks.endMinutes = time.minutes
        } else {
            // A new start keeps the length unless you picked an end too (then the end stays where you put it).
            picks.startMinutes = time.minutes
        }
    }

    public func removeTime() {
        picks.noTime = true
        picks.startMinutes = nil
        picks.endMinutes = nil
        editing = nil
    }

    public func doneEditing() { editing = nil }

    // MARK: Open, save, undo

    public func open() {
        closing?.cancel()
        text = ""
        pickedKind = nil
        names = [:]
        accessRefused = false
        picks = QuickAddPicks()
        editing = nil
        phase = .typing
        lastAdded = nil
        isOpen = true
        Usage.note("quickAdd.open")
    }

    public func close() {
        closing?.cancel()
        editing = nil
        isOpen = false
    }

    /// Return, or Add.
    public func submit() async {
        guard phase == .typing, let draft else { return }
        editing = nil
        phase = .saving
        do {
            lastAdded = try await service.add(draft)
            phase = .added(summary: draft.summary(now: now(), calendar: calendar()))
            Usage.note("quickAdd.\(draft.kind.rawValue)")
            if !picks.isEmpty { Usage.note("quickAdd.chips") }
            closing = Task { [weak self, undoWindow] in
                try? await Task.sleep(for: undoWindow)
                guard !Task.isCancelled else { return }
                self?.close()
            }
        } catch let error as QuickAddError {
            phase = .failed(error.message)
        } catch {
            phase = .failed(QuickAddError.failed.message)
        }
    }

    /// Deletes only what was just added, and gives your words back to fix.
    public func undo() async {
        guard case .added = phase, let id = lastAdded else { return }
        closing?.cancel()
        lastAdded = nil
        await service.remove(identifier: id)
        phase = .typing
        Usage.note("quickAdd.undo")
    }
}

