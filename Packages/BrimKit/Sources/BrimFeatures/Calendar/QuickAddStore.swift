import Observation
import SwiftUI
import BrimCore

/// Quick add (your pick, 2026-11-23): what you type, the chips, the live preview, saving, and "✓ Added · Undo".
/// v2: it lives inside the island's Calendar tab. Settings → Calendar → Quick add, off by default.
/// v5 (your picks, 2026-12-11): no Reminder | Event switch. Brim guesses from your words and says why; Tab or a click
/// switches it, and Brim remembers the switch for that first word. The box clears and stays open after each add.
@Observable
public final class QuickAddStore {
    public enum Phase: Equatable {
        case typing
        case saving
        /// Saved: "✓ Added to Reminders · Today 5:00 PM" with Undo; the box is empty for the next one.
        case added(summary: String)
        case failed(String)
    }

    /// The form is in the Calendar tab (and the island holds the keyboard).
    public private(set) var isOpen = false
    /// Event or Reminder: guessed from your words until you switch it (Tab, or a click on the kind chip).
    public var kind: QuickAddKind {
        get { pickedKind ?? guess.kind }
        set {
            let old = kind
            pickedKind = newValue
            if newValue != old {
                pickedDestination = nil  // a list isn't a calendar
                choosingList = false
                if case .failed = phase { phase = .typing }
            }
        }
    }
    /// The kind you switched to; nil: Brim's guess.
    public private(set) var pickedKind: QuickAddKind?
    /// Brim's guess and its reason, from your words and the switches you taught it.
    public var guess: QuickAddGuess { QuickAddParser.guess(text, learned: learned) }

    /// Tab, or a click on the kind chip: the other kind.
    public func toggleKind() {
        guard phase == .typing, !text.isEmpty else { return }
        kind = kind == .event ? .reminder : .event
        Usage.note("quickAdd.switch")
    }

    /// "It's with Sam", or "You switched it": why, under the kind chip (which already says Event or Reminder).
    public var reasonLine: String? {
        guard draft != nil else { return nil }
        return pickedKind != nil ? "You switched it" : guess.because
    }

    static let tabHint = " · Tab switches"
    /// The line without "· Tab switches", for when the full one doesn't fit beside the Add button.
    public var previewShort: String { preview.hasSuffix(Self.tabHint) ? String(preview.dropLast(Self.tabHint.count)) : preview }

    /// Switches you taught it, by first word ("gym" → event), kept on this Mac only.
    @ObservationIgnored private var learned: [String: QuickAddKind] = [:]
    /// Where switches and the add count are kept; nil: in memory only (tests).
    @ObservationIgnored private let defaults: UserDefaults?
    static let learnedKey = "quickAdd.learnedKinds"
    static let addsKey = "quickAdd.adds"
    /// How many you've added: the examples show until 3.
    public private(set) var adds = 0
    /// "⌃⌥N", once that shortcut is yours: the empty box says it (set by the app).
    public var shortcutName: String?

    /// Taps to fill the empty box, so a first-timer sees what it understands.
    public static let examples = ["call mom 5pm", "lunch with Sam tomorrow 1pm", "dentist friday 4pm"]
    public var showsExamples: Bool { text.isEmpty && adds < 3 && editing == nil && !choosingList }

    public func useExample(_ example: String) {
        text = example
        Usage.note("quickAdd.example")
    }

    private func learn(from text: String, picked: QuickAddKind?) -> String? {
        guard let picked, let key = QuickAddParser.learnKey(text) else { return nil }
        let natural = QuickAddParser.guess(text).kind
        learned[key] = picked == natural ? nil : picked
        defaults?.set(learned.mapValues(\.rawValue), forKey: Self.learnedKey)
        guard picked != natural else { return nil }
        return "Next time “\(key)” starts as " + (picked == .event ? "an event" : "a reminder")
    }

    // MARK: The list chip (2026-12-11): where it goes, clickable

    /// A list or calendar you picked from the chip ("@Work" in your words wins).
    public private(set) var pickedDestination: String?
    /// The chip's row of your lists is showing.
    public private(set) var choosingList = false
    @ObservationIgnored private var defaultNames: [QuickAddKind: String?] = [:]

    /// The list chip: "@Work", or the one you picked, or your default ("Reminders", "Home").
    public var destinationLabel: String {
        if let named = draft?.destination ?? pickedDestination { return named }
        let kind = kind
        if defaultNames[kind] == nil { defaultNames[kind] = .some(service.defaultDestination(for: kind)) }
        return (defaultNames[kind] ?? nil) ?? (kind == .reminder ? "Reminders" : "Calendar")
    }

    public var listChoices: [String] {
        _ = namesRead
        return destinations(for: kind)
    }

    /// No access yet: the list row asks instead.
    public var listNeedsAccess: Bool { choosingList && listChoices.isEmpty }

    public func openList() {
        editing = nil
        choosingList.toggle()
    }

    public func pickList(_ name: String) {
        pickedDestination = name
        choosingList = false
        Usage.note("quickAdd.list")
    }
    /// Your calendar and list names for "@", read once each time the form opens (not on every key you type).
    @ObservationIgnored private var names: [QuickAddKind: [String]] = [:]

    private func destinations(for kind: QuickAddKind) -> [String] {
        if let known = names[kind] { return known }
        let read = service.destinations(for: kind)
        names[kind] = read
        return read
    }
    public var text = "" {
        didSet {
            if case .failed = phase { phase = .typing }
            // Typing the next one: "✓ Added" steps aside (Undo with it) and the form stays.
            if isAdded, !text.isEmpty { phase = .typing; closing?.cancel() }
        }
    }
    public var isAdded: Bool { if case .added = phase { true } else { false } }
    /// What you changed with the chips: wins over your words.
    public var picks = QuickAddPicks()
    public private(set) var phase: Phase = .typing

    /// After an add, the form closes if you type nothing for this long (⌃⌥N brings it back).
    @ObservationIgnored var undoWindow: Duration = .seconds(8)
    @ObservationIgnored private let service: any QuickAddService
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private var lastAdded: (id: String, kind: QuickAddKind)?
    /// What you'd typed, so Undo gives it back.
    @ObservationIgnored private var lastWords: (text: String, picks: QuickAddPicks, kind: QuickAddKind?, list: String?)?
    @ObservationIgnored private var closing: Task<Void, Never>?

    public init(service: any QuickAddService, now: @escaping () -> Date = Date.init,
                calendar: @escaping () -> Calendar = { Calendar.current }, defaults: UserDefaults? = .standard) {
        self.service = service
        self.now = now
        self.calendar = calendar
        self.defaults = defaults
        let stored = defaults?.dictionary(forKey: Self.learnedKey) as? [String: String] ?? [:]
        learned = stored.compactMapValues(QuickAddKind.init(rawValue:))
        adds = defaults?.integer(forKey: Self.addsKey) ?? 0
    }

    /// What Return would save; nil while there's nothing to call it.
    public var draft: QuickAddDraft? {
        let kind = kind
        let at = QuickAddParser.destination(in: text, names: destinations(for: kind))
        var draft = QuickAddParser.parse(at?.text ?? text, kind: kind, now: now(), calendar: calendar())?
            .applying(picks, now: now(), calendar: calendar())
        draft?.destination = at?.name ?? pickedDestination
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

    /// The line under the form: why it's an event or a reminder, what was added, or what went wrong.
    public var preview: String {
        switch phase {
        case .added(let summary): return "✓ " + summary
        case .failed(let message): return message
        case .saving: return "Adding…"
        case .typing:
            if accessRefused, mentionNeedsAccess || listNeedsAccess {
                return "Allow Brim in System Settings › Privacy › " + (kind == .reminder ? "Reminders" : "Calendars")
            }
            if text.isEmpty { return shortcutName.map { $0 + " opens this from any app" } ?? "Return adds · Esc closes" }
            guard draft != nil else { return "Add a few words to call it" }
            if service.needsAccess(for: kind) {
                return "First one: macOS asks to let Brim use " + (kind == .reminder ? "Reminders" : "Calendar")
            }
            return (reasonLine ?? kind.title) + Self.tabHint
        }
    }

    /// The Add button: "Add reminder ↩" / "Add event ↩".
    public var addLabel: String { draft == nil ? "Add" : "Add " + kind.title.lowercased() + " ↩" }

    /// "Today 5:00 PM", "Fri 28 Nov · all day", "no date": when, for the added line.
    func when(_ draft: QuickAddDraft) -> String {
        guard let day = draft.day else { return "no date" }
        guard let start = draft.start else { return dayName(day) + (draft.kind == .event ? " · all day" : "") }
        return dayName(day) + " " + start.formatted(Clock.style(calendar: calendar()))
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
        choosingList = false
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

    /// The preview's time chip, short enough for one row: "1:00 – 2:00 PM" (one AM/PM when both share it), "5:00 PM",
    /// or "All day" / "No time".
    public var shortTimeLabel: String {
        guard let draft = shape, let start = draft.start else { return kind == .event ? "All day" : "No time" }
        let style = Clock.style(calendar: calendar())
        let from = start.formatted(style)
        guard let end = draft.end else { return from }
        let to = end.formatted(style)
        // The words after the last digit ("PM", "pm", "p.m."): when both share them, say them once.
        func half(_ s: String) -> Substring { s[(s.lastIndex(where: \.isNumber).map(s.index(after:)) ?? s.endIndex)...] }
        let tail = half(from)
        guard tail.contains(where: \.isLetter), tail == half(to) else { return from + " – " + to }
        return String(from.dropLast(tail.count)) + " – " + to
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
        choosingList = false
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
        phase = .typing
        text = ""
        pickedKind = nil
        pickedDestination = nil
        choosingList = false
        names = [:]
        defaultNames = [:]
        accessRefused = false
        picks = QuickAddPicks()
        editing = nil
        lastAdded = nil
        lastWords = nil
        isOpen = true
        Usage.note("quickAdd.open")
    }

    public func close() {
        closing?.cancel()
        editing = nil
        choosingList = false
        isOpen = false
    }

    /// Esc: closes what's open inside the form first (a picker, the list row), then the form.
    public func escape() {
        if editing != nil { doneEditing() } else if choosingList { choosingList = false } else { close() }
    }

    /// Return, or Add. The box clears for the next one and the form stays (v5).
    public func submit() async {
        guard phase == .typing, let draft else { return }
        editing = nil
        choosingList = false
        phase = .saving
        let place = destinationLabel
        do {
            let id = try await service.add(draft)
            lastAdded = (id, draft.kind)
            lastWords = (text, picks, pickedKind, pickedDestination)
            let note = learn(from: text, picked: pickedKind)
            adds += 1
            defaults?.set(adds, forKey: Self.addsKey)
            text = ""
            picks = QuickAddPicks()
            pickedKind = nil
            pickedDestination = nil
            phase = .added(summary: note.map { "Added. " + $0 } ?? "Added to \(place) · " + when(draft))
            AccessibilityNotification.Announcement("Added to \(place)").post()
            Usage.note("quickAdd.\(draft.kind.rawValue)")
            if lastWords?.picks.isEmpty == false { Usage.note("quickAdd.chips") }
            closing = Task { [weak self, undoWindow] in
                try? await Task.sleep(for: undoWindow)
                guard !Task.isCancelled, let self, self.isAdded, self.text.isEmpty else { return }
                self.close()
            }
        } catch let error as QuickAddError {
            phase = .failed(error.message)
        } catch {
            phase = .failed(QuickAddError.failed.message)
        }
    }

    /// Deletes only what was just added, and gives your words back to fix.
    public func undo() async {
        guard isAdded, let added = lastAdded else { return }
        closing?.cancel()
        lastAdded = nil
        await service.remove(identifier: added.id)
        if let words = lastWords {
            text = words.text
            picks = words.picks
            pickedKind = words.kind
            pickedDestination = words.list
        }
        lastWords = nil
        phase = .typing
        Usage.note("quickAdd.undo")
    }

    /// "✓ Added to…" clicked: the item in Reminders or Calendar, and the form steps away.
    public func openAdded() {
        guard isAdded, let added = lastAdded else { return }
        service.open(identifier: added.id, kind: added.kind)
        Usage.note("quickAdd.openAdded")
        close()
    }
}

