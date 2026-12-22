import Foundation
import Testing
@testable import BrimCore

/// Quick add's reader (2026-11-23), on one fixed clock: Monday 23 Nov 2026, 2:00 PM in India.
struct QuickAddParserTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }()
    var now: Date { at(23, 14, 0) }

    /// A time on a day of Nov 2026 (or another month).
    func at(_ day: Int, _ hour: Int, _ minute: Int, month: Int = 11) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func parse(_ text: String, _ kind: QuickAddKind = .reminder) -> QuickAddDraft? {
        QuickAddParser.parse(text, kind: kind, now: now, calendar: calendar)
    }

    @Test func aReminderWithATime() throws {
        let d = try #require(parse("call mom 5pm"))
        #expect(d.title == "call mom")
        #expect(d.start == at(23, 17, 0))
        #expect(d.end == nil)
        #expect(try #require(parse("call mom at 5pm")).title == "call mom")
        #expect(try #require(parse("meet at 5pm with sam")).title == "meet with sam")
        #expect(try #require(parse("17:30 train")).start == at(23, 17, 30))
        #expect(try #require(parse("at 5 call sam")).start == at(23, 17, 0))   // a bare hour after "at": afternoon
        #expect(try #require(parse("pay rent tonight")).start == at(23, 20, 0))
    }

    @Test func aSpaceBeforeAmPmIsFine() throws {
        // Your question (2026-11-26): "9 pm" left "pm" in the title.
        let one = try #require(parse("call mom 9 pm"))
        #expect(one.title == "call mom" && one.start == at(23, 21, 0))
        let range = try #require(parse("test 9-10 pm", .event))
        #expect(range.title == "test" && range.start == at(23, 21, 0) && range.end == at(23, 22, 0))
        let spaced = try #require(parse("gym 9 - 10 pm", .event))
        #expect(spaced.title == "gym" && spaced.end == at(23, 22, 0))
        #expect(try #require(parse("train 5:30 p.m.")).start == at(23, 17, 30))
        #expect(try #require(parse("walk 7 AM")).start == at(24, 7, 0))
        #expect(QuickAddParser.suggestedKind("test 9-10 pm") == .event)
        // Not a time: left alone.
        #expect(try #require(parse("tell them I am ready")).title == "tell them I am ready")
    }

    @Test func datesTypedInTheBox() throws {
        // Your ask (2026-11-26): type the date with the rest. Today here is Mon 23 Nov 2026, India (day first).
        var india = calendar
        india.locale = Locale(identifier: "en_IN")
        func day(_ text: String) -> Date? { QuickAddParser.parse(text, kind: .event, now: now, calendar: india)?.day }
        func title(_ text: String) -> String? { QuickAddParser.parse(text, kind: .event, now: now, calendar: india)?.title }
        #expect(day("dinner 28/11 8pm") == at(28, 0, 0))
        #expect(day("dinner 3/12/2026 8pm") == at(3, 0, 0, month: 12))
        #expect(day("dinner 2026-12-03 8pm") == at(3, 0, 0, month: 12))
        #expect(day("dinner 3 dec 2026 7pm") == at(3, 0, 0, month: 12))
        #expect(title("dinner 3 dec 2026 7pm") == "dinner")                 // the year isn't left in the title
        #expect(day("dinner 28th 8pm") == at(28, 0, 0))
        #expect(day("dinner on the 30th") == at(30, 0, 0))
        #expect(title("dinner on the 30th") == "dinner")
        #expect(day("dinner on the 2nd") == at(2, 0, 0, month: 12))         // the 2nd has passed: next month's
        #expect(day("dinner day after tomorrow 7pm") == at(25, 0, 0))
        #expect(title("dinner day after tomorrow 7pm") == "dinner")
        #expect(day("dinner in 3 days") == at(26, 0, 0))
        #expect(day("trip in 2 weeks") == at(7, 0, 0, month: 12))
        #expect(day("plan this weekend") == at(28, 0, 0))
        var us = calendar
        us.locale = Locale(identifier: "en_US")
        #expect(QuickAddParser.parse("dinner 11/28 8pm", kind: .event, now: now, calendar: us)?.day == at(28, 0, 0))
        #expect(title("call tom 5pm") == "call tom")                        // a name, not "tomorrow"
    }

    @Test func aReminderWithNoDayIsForToday() throws {
        let d = try #require(parse("buy milk"))
        #expect(d.day == at(23, 0, 0) && d.start == nil)                    // your pick: shows in Today
    }

    @Test func aTimeAlreadyGoneMovesToTomorrow() throws {
        let d = try #require(parse("call 9am"))
        #expect(d.start == at(24, 9, 0))
        #expect(d.movedToTomorrow)
        // You said the day: kept, even if it's gone.
        let said = try #require(parse("lunch monday 1pm"))
        #expect(said.start == at(23, 13, 0))
        #expect(!said.movedToTomorrow)
    }

    @Test func eventsGetAnEnd() throws {
        let d = try #require(parse("dentist tomorrow 10am", .event))
        #expect(d.start == at(24, 10, 0) && d.end == at(24, 11, 0))   // 1 hour, like Apple Calendar
        let range = try #require(parse("standup 3-4pm", .event))
        #expect(range.title == "standup")
        #expect(range.start == at(23, 15, 0) && range.end == at(23, 16, 0))
        let spaced = try #require(parse("call 3pm to 4:30pm", .event))
        #expect(spaced.title == "call")
        #expect(spaced.end == at(23, 16, 30))
        let length = try #require(parse("sync friday 2pm for 30 min", .event))
        #expect(length.title == "sync")
        #expect(length.start == at(27, 14, 0) && length.end == at(27, 14, 30))
        let hours = try #require(parse("deep work 4pm for 1.5h", .event))
        #expect(hours.end == at(23, 17, 30))
    }

    @Test func aRangeBeforeNoonEndingAfter() throws {
        let d = try #require(parse("review 11-1pm tomorrow", .event))
        #expect(d.start == at(24, 11, 0) && d.end == at(24, 13, 0))
    }

    @Test func noTime() throws {
        let reminder = try #require(parse("buy milk"))
        #expect(reminder.day == at(23, 0, 0) && reminder.start == nil)   // a reminder: due today (2026-11-26; was no date)
        let event = try #require(parse("buy milk", .event))
        #expect(event.isAllDay && event.day == at(23, 0, 0))             // an event: all day, today
        let gym = try #require(parse("gym friday", .event))
        #expect(gym.isAllDay && gym.day == at(27, 0, 0))
        #expect(try #require(parse("buy 2 apples")).title == "buy 2 apples")  // a number isn't a time
    }

    @Test func daysAndDates() throws {
        #expect(try #require(parse("standup next monday 10am")).start == at(30, 10, 0))
        #expect(try #require(parse("standup monday")).day == at(23, 0, 0))   // today is Monday
        let dec = try #require(parse("deadline 5 dec"))
        #expect(dec.title == "deadline" && dec.day == at(5, 0, 0, month: 12) && dec.start == nil)
        #expect(try #require(parse("deadline dec 5th")).day == at(5, 0, 0, month: 12))
        #expect(try #require(parse("decorate the room")).title == "decorate the room")
    }

    @Test func nothingToCallIt() {
        #expect(parse("") == nil)
        #expect(parse("5pm tomorrow") == nil)
        #expect(parse("   ") == nil)
    }

    @Test @MainActor func thePreviewSaysWhatWillBeSaved() throws {
        let english = Locale(identifier: "en_US")
        func summary(_ text: String, _ kind: QuickAddKind = .reminder) throws -> String {
            try #require(parse(text, kind)).summary(now: now, calendar: calendar, locale: english)
        }
        #expect(try summary("buy milk") != "Reminder · no date")             // due today now (2026-11-26)
        #expect(try summary("call mom 5pm") == "Reminder · Today 5:00\u{202F}PM")
        #expect(try summary("call 9am") == "Reminder · Tomorrow 9:00\u{202F}AM")
        #expect(try summary("gym friday", .event).hasSuffix("· all day"))
        #expect(try summary("standup 3-4pm", .event) == "Event · Today 3:00\u{202F}PM–4:00\u{202F}PM")
    }
}

/// Quick add v2 (2026-11-23): a chip you touched wins over your words.
struct QuickAddPicksTests {
    let base = QuickAddParserTests()
    func draft(_ text: String, _ kind: QuickAddKind = .event) -> QuickAddDraft {
        QuickAddParser.parse(text, kind: kind, now: base.now, calendar: base.calendar)!
    }
    func apply(_ d: QuickAddDraft, _ picks: QuickAddPicks) -> QuickAddDraft {
        d.applying(picks, now: base.now, calendar: base.calendar)
    }

    @Test func noChipsChangesNothing() {
        let d = draft("standup 3-4pm")
        #expect(apply(d, QuickAddPicks()) == d)
    }

    @Test func aPickedDayKeepsTheTimeAndLength() {
        let d = apply(draft("standup 3-4pm"), QuickAddPicks(day: .on(base.at(27, 0, 0))))
        #expect(d.start == base.at(27, 15, 0) && d.end == base.at(27, 16, 0))
    }

    @Test func aPickedStartKeepsTheLengthAndAnEndWins() {
        let moved = apply(draft("standup 3-4pm"), QuickAddPicks(startMinutes: 17 * 60))
        #expect(moved.start == base.at(23, 17, 0) && moved.end == base.at(23, 18, 0))
        let gym = apply(draft("gym friday"), QuickAddPicks(startMinutes: 7 * 60 + 30, endMinutes: 8 * 60 + 15))
        #expect(gym.start == base.at(27, 7, 30) && gym.end == base.at(27, 8, 15) && !gym.isAllDay)
        let backwards = apply(draft("standup 3-4pm"), QuickAddPicks(endMinutes: 14 * 60))
        #expect(backwards.end == base.at(23, 16, 0))   // an end far before the start (23 h): start + 1 h
    }

    /// Your report (2026-11-25): 11 PM → 1 AM on the wheels saved 11 PM → midnight. A night event up to 12 h ends
    /// the next morning; the same end as the start is still start + 1 h.
    @Test func aWheelEndPastMidnightIsTheNextMorning() {
        let night = apply(draft("party"), QuickAddPicks(startMinutes: 23 * 60, endMinutes: 60))
        #expect(night.start == base.at(23, 23, 0) && night.end == base.at(24, 1, 0))
        let shift = apply(draft("night shift"), QuickAddPicks(startMinutes: 22 * 60, endMinutes: 10 * 60))
        #expect(shift.end == base.at(24, 10, 0))                              // exactly 12 h: still overnight
        let same = apply(draft("party"), QuickAddPicks(startMinutes: 23 * 60, endMinutes: 23 * 60))
        #expect(same.end == base.at(24, 0, 0))                                // same as the start: + 1 h
    }

    /// The hour wheel's rows are 1…12 repeated; passing 11 ↔ 12 flips AM/PM, 12 ↔ 1 doesn't (like iOS).
    @Test func theHourWheelTurnsAMAndPMAt12() {
        // Row r shows r % 12 + 1: row 10 = 11, row 11 = 12, row 12 = 1.
        #expect(WheelTime.halfDayTurns(fromRow: 10, toRow: 11) == 1)       // 11 → 12
        #expect(WheelTime.halfDayTurns(fromRow: 11, toRow: 10) == 1)       // 12 → 11
        #expect(WheelTime.halfDayTurns(fromRow: 11, toRow: 12) == 0)       // 12 → 1
        #expect(WheelTime.halfDayTurns(fromRow: 12, toRow: 11) == 0)       // 1 → 12
        #expect(WheelTime.halfDayTurns(fromRow: 9, toRow: 12) == 1)        // 10 → 1, a quick scroll past 12
        #expect(WheelTime.halfDayTurns(fromRow: 10, toRow: 35) == 3)       // a long flick: 12 three times
        #expect(WheelTime.halfDayTurns(fromRow: 0, toRow: 5) == 0)         // 1 → 6
        #expect(WheelTime.halfDayTurns(fromRow: 250, toRow: 250) == 0)
        // 11 PM scrolled down to 1: AM.
        let elevenPM = WheelTime(hour: 11, minute: 0, pm: true)
        let flipped = WheelTime.halfDayTurns(fromRow: 250, toRow: 252) % 2 == 1   // row 250 = 11, 252 = 1
        #expect(WheelTime(hour: 1, minute: 0, pm: flipped ? !elevenPM.pm : elevenPM.pm).minutes == 60)
    }

    @Test func theWheelsKnowAMFromPM() {
        let w = WheelTime(minutes: 15 * 60 + 7)
        #expect(w.hour == 3 && w.minute == 7 && w.pm)                      // every minute (was 5-minute steps)
        #expect(WheelTime(minutes: 0) == WheelTime(hour: 12, minute: 0, pm: false))
        #expect(WheelTime(minutes: 12 * 60).pm && WheelTime(minutes: 12 * 60).hour == 12)
        #expect(WheelTime(hour: 3, minute: 0, pm: false).minutes == 180)   // 3 AM stays 3 AM…
        #expect(WheelTime(hour: 3, minute: 0, pm: true).minutes == 900)    // …and 3 PM is its own row
        #expect(WheelTime(minutes: 23 * 60 + 59).minutes == 23 * 60 + 59)   // 11:59 PM stays
    }

    @Test func allDayAndNoDate() {
        let allDay = apply(draft("standup 3-4pm"), QuickAddPicks(noTime: true))
        #expect(allDay.isAllDay && allDay.day == base.at(23, 0, 0) && allDay.end == nil)
        let reminder = apply(draft("call mom 5pm", .reminder), QuickAddPicks(day: QuickAddPicks.Day.none, noTime: true))
        #expect(reminder.day == nil && reminder.start == nil)
        let gone = apply(draft("call 9am", .reminder), QuickAddPicks(day: .on(base.at(23, 0, 0))))
        #expect(gone.start == base.at(23, 9, 0) && !gone.movedToTomorrow)  // you picked today: kept
    }

    // MARK: v4 (2026-11-25): fewer clicks

    @Test func aTimeRangeOrALengthIsAnEvent() {
        #expect(QuickAddParser.suggestedKind("lunch with sam 1-2pm") == .event)
        #expect(QuickAddParser.suggestedKind("standup 3pm - 3:15pm") == .event)
        #expect(QuickAddParser.suggestedKind("gym 6pm for 45 min") == .event)
        #expect(QuickAddParser.suggestedKind("call mom 5pm") == .reminder)
        #expect(QuickAddParser.suggestedKind("buy milk tomorrow") == .reminder)
        #expect(QuickAddParser.suggestedKind("") == .reminder)
    }

    @Test func atPicksACalendarByTheStartOfItsName() throws {
        let names = ["Home", "Work Projects", "Work"]
        let work = try #require(QuickAddParser.destination(in: "lunch 1-2pm @workp tomorrow", names: names))
        #expect(work.name == "Work Projects")                 // spaces and case ignored
        #expect(work.text == "lunch 1-2pm tomorrow")          // the @word leaves the title
        #expect(QuickAddParser.destination(in: "lunch @Work", names: names)?.name == "Work Projects")  // first match
        #expect(QuickAddParser.destination(in: "lunch @gym", names: names) == nil)   // no match: stays in the title
        #expect(QuickAddParser.destination(in: "email a@b", names: names) == nil)    // not an @word
        #expect(QuickAddParser.destination(in: "lunch @", names: names) == nil)
    }

    @MainActor @Test func thePreviewNamesThePickedCalendar() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        var d = try #require(QuickAddParser.parse("lunch 1-2pm", kind: .event, now: now, calendar: calendar))
        d.destination = "Work"
        #expect(d.summary(now: now, calendar: calendar, locale: Locale(identifier: "en_US")).hasSuffix("· Work"))
    }
}

extension QuickAddParserTests {
    // MARK: v5 (your pick, 2026-12-11): the guess and its reason

    @Test func guessesFromYourWordsAndSaysWhy() {
        func g(_ text: String) -> QuickAddGuess { QuickAddParser.guess(text) }
        #expect(g("call mom 5pm") == QuickAddGuess(kind: .reminder, reason: .toDo("call")))
        #expect(g("lunch with Sam tomorrow 1pm") == QuickAddGuess(kind: .event, reason: .with("Sam")))
        #expect(g("dentist friday 4pm") == QuickAddGuess(kind: .event, reason: .place("dentist")))
        #expect(g("pay rent by friday") == QuickAddGuess(kind: .reminder, reason: .toDo("pay")))
        #expect(g("rent due by friday") == QuickAddGuess(kind: .reminder, reason: .deadline))
        #expect(g("team sync 2-3pm") == QuickAddGuess(kind: .event, reason: .endTime))
        #expect(g("Sam's birthday dec 5") == QuickAddGuess(kind: .event, reason: .occasion("birthday")))
        #expect(g("book dentist appointment") == QuickAddGuess(kind: .reminder, reason: .toDo("book")))   // a to-do first
        #expect(g("email Sam with notes") == QuickAddGuess(kind: .reminder, reason: .toDo("email")))
        #expect(g("help with homework") == QuickAddGuess(kind: .reminder, reason: .nothing))   // not a person
        #expect(g("chat with mom") == QuickAddGuess(kind: .event, reason: .with("Mom")))
        #expect(g("gym 6pm") == QuickAddGuess(kind: .event, reason: .place("gym")))
        #expect(g("milk") == QuickAddGuess(kind: .reminder, reason: .nothing))
        #expect(g("pottery 6pm").kind == .reminder)
        #expect(QuickAddParser.guess("pottery 6pm", learned: ["pottery": .event]) == QuickAddGuess(kind: .event, reason: .learned("pottery")))
        #expect(g("lunch with Sam 1pm").because == "It’s with Sam")
        #expect(g("Sam's bday").because == "A birthday is a day to mark")
    }

    @Test func theWordASwitchIsRememberedBy() {
        #expect(QuickAddParser.learnKey("gym 6pm") == "gym")
        #expect(QuickAddParser.learnKey("tomorrow 5pm gym") == "gym")
        #expect(QuickAddParser.learnKey("5pm @work call") == "call")
        #expect(QuickAddParser.learnKey("6pm") == nil)
    }

    @Test func inTwoHours() throws {
        let now = at(23, 14, 10)
        func draft(_ text: String) -> QuickAddDraft? { QuickAddParser.parse(text, kind: .reminder, now: now, calendar: calendar) }
        let d = try #require(draft("stretch in 2 hours"))
        #expect(d.title == "stretch" && d.start == at(23, 16, 10) && !d.movedToTomorrow)
        #expect(try #require(draft("tea in 30 min")).start == at(23, 14, 40))
        #expect(try #require(draft("tea in 45m")).start == at(23, 14, 55))
        #expect(try #require(draft("call back in an hour")).start == at(23, 15, 10))
        #expect(try #require(draft("call back in half an hour")).start == at(23, 14, 40))
        #expect(try #require(draft("late check in 11 hours")).start == at(24, 1, 10))   // past midnight: tomorrow
        #expect(try #require(draft("trip in 3 days")).day == at(26, 0, 0))              // days still mean a day
        #expect(QuickAddParser.guess("stretch in 2 hours").kind == .reminder)
    }
}
