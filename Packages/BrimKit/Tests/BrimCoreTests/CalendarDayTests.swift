import Foundation
import Testing
@testable import BrimCore

/// Calendar v2 (2026-11-25): the ‹ Today › arrows, the corner's "TUE 24 NOV" and the day swipe.
struct CalendarDayTests {
    /// Your time zone, so a "day" is the day it is for you.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }
    private let english = Locale(identifier: "en_GB")
    /// Your Mac's region: it would write "Thu, Nov 26"; Brim keeps "Thu 26 Nov" (your pick).
    private let american = Locale(identifier: "en_US")

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func event(_ id: String, _ start: Date, hours: Double = 1, allDay: Bool = false, declined: Bool = false) -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: start, end: start.addingTimeInterval(hours * 3600), isAllDay: allDay, declined: declined)
    }

    @Test func aDayHoldsItsTimedEventsInOrder() {
        let events = [
            event("late", at(26, 18)),
            event("early", at(26, 9)),
            event("overnight", at(25, 23), hours: 2),        // runs into the 26th: shows on both days
            event("all day", at(26, 0), hours: 24, allDay: true),
            event("declined", at(26, 11), declined: true),
            event("next day", at(27, 0, 0)),                 // starts at the 27th's midnight: not the 26th
            event("day before", at(25, 10)),
        ]
        #expect(CalendarRules.dayAgenda(in: events, day: at(26, 15), calendar: calendar).map(\.id) == ["overnight", "early", "late"])
        #expect(CalendarRules.dayAgenda(in: events, day: at(25, 1), calendar: calendar).map(\.id) == ["day before", "overnight"])
        #expect(CalendarRules.dayAgenda(in: [], day: at(26, 15), calendar: calendar).isEmpty)
    }

    @Test func theDayRowNamesTheDay() {
        let now = at(24, 0, 20)
        #expect(CalendarRules.dayLabel(at(24, 23), today: now, calendar: calendar, locale: english) == "Today")
        // Tomorrow and Yesterday show their dates (your pick); VoiceOver still hears the word.
        #expect(CalendarRules.dayLabel(at(25, 0), today: now, calendar: calendar, locale: english) == "Wed 25 Nov")
        #expect(CalendarRules.dayLabel(at(23, 23, 59), today: now, calendar: calendar, locale: english) == "Mon 23 Nov")
        #expect(CalendarRules.daySpoken(at(25, 9), today: now, calendar: calendar, locale: english) == "Tomorrow, Wed 25 Nov")
        #expect(CalendarRules.daySpoken(at(23, 9), today: now, calendar: calendar, locale: english) == "Yesterday, Mon 23 Nov")
        #expect(CalendarRules.daySpoken(at(24, 9), today: now, calendar: calendar, locale: english) == "Today, Tue 24 Nov")
        #expect(CalendarRules.dayLabel(at(26, 9), today: now, calendar: calendar, locale: english) == "Thu 26 Nov")
        #expect(CalendarRules.dayLabel(at(2, 9, month: 1, year: 2027), today: now, calendar: calendar, locale: english) == "Sat 2 Jan")
        #expect(CalendarRules.dayLabel(at(26, 9), today: now, calendar: calendar, locale: american) == "Thu 26 Nov")
    }

    /// Weekday, day, month, always in that order: "WED 25 NOV" (your pick: the month, no week number).
    @Test func theCornerShowsTheDayAndTheMonth() {
        #expect(CalendarRules.cornerDate(at(24, 0, 20), calendar: calendar, locale: english) == "TUE 24 NOV")
        #expect(CalendarRules.cornerDate(at(25, 23, 59), calendar: calendar, locale: american) == "WED 25 NOV")
        #expect(CalendarRules.cornerDate(at(1, 9, month: 1, year: 2027), calendar: calendar, locale: american) == "FRI 1 JAN")
        #expect(CalendarRules.cornerDate(at(30, 9, month: 9), calendar: calendar, locale: american) == "WED 30 SEP")
    }

    /// The end time instead of "until" (your pick): AM/PM said once when both share it.
    @Test func anEventReadsAsARange() {
        #expect(CalendarRules.timeRange("3:00\u{202F}PM", "4:00\u{202F}PM") == "3:00 – 4:00\u{202F}PM")
        #expect(CalendarRules.timeRange("8:00 AM", "9:00 AM") == "8:00 – 9:00 AM")
        #expect(CalendarRules.timeRange("11:00\u{202F}PM", "1:00\u{202F}AM") == "11:00\u{202F}PM – 1:00\u{202F}AM")
        #expect(CalendarRules.timeRange("11:30 AM", "12:30 PM") == "11:30 AM – 12:30 PM")
        #expect(CalendarRules.timeRange("15:00", "16:00") == "15:00 – 16:00")              // 24-hour: no suffix
    }

    /// Fingers left: the next day; right: the day before. A small slow nudge does nothing.
    @Test func aSidewaysSwipeStepsOneDay() {
        #expect(CalendarRules.daySwipe(dx: -60, speed: 0) == 1)
        #expect(CalendarRules.daySwipe(dx: 60, speed: 0) == -1)
        #expect(CalendarRules.daySwipe(dx: -20, speed: -900) == 1)        // a quick flick
        #expect(CalendarRules.daySwipe(dx: 20, speed: 100) == 0)          // a slow nudge
        #expect(CalendarRules.daySwipe(dx: 0, speed: 0) == 0)             // cancelled
        #expect(CalendarRules.daySwipe(dx: -300, speed: -3000) == 1)      // never more than one day
    }
}
