import AppKit
import Foundation
import SwiftUI
import Testing
@testable import BrimCore
@testable import BrimFeatures

/// Calendar v2 (2026-11-25): Settings → Calendar → New calendar layout, the ‹ Today › arrows, one island size.
@MainActor
@Suite(.serialized)
struct CalendarV2Tests {
    private func store(_ service: FakeCalendar, clock: MiddayClock) async -> CalendarStore {
        let (store, _) = calendarStore(service, clock: clock)
        store.remindersEnabled = false
        await store.setEnabled(true)
        return store
    }

    @Test func theArrowsShowOtherDaysAndComeBackToToday() async {
        let clock = MiddayClock()
        let now = clock.now
        let day: TimeInterval = 24 * 3600
        let service = FakeCalendar()
        service.events = [
            CalendarEvent(id: "today", title: "Lecture", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200)),
            CalendarEvent(id: "tomorrow", title: "Lab", start: now.addingTimeInterval(day), end: now.addingTimeInterval(day + 3600)),
            CalendarEvent(id: "yesterday", title: "Gym", start: now.addingTimeInterval(-day), end: now.addingTimeInterval(-day + 3600)),
        ]
        let store = await store(service, clock: clock)
        #expect(store.dayOffset == 0)
        #expect(store.dayEvents.map(\.id) == ["today"])          // today: the agenda itself
        let reads = service.dayReads
        #expect(reads == 0)                                       // today never reads a whole day

        store.moveDay(by: 1)
        #expect(store.dayEvents.map(\.id) == ["tomorrow"])
        #expect(Calendar.current.isDateInTomorrow(store.shownDay))
        store.moveDay(by: -2)
        #expect(store.dayEvents.map(\.id) == ["yesterday"])
        #expect(service.dayReads == 2)                            // one read per step, no polling

        store.showToday()
        #expect(store.dayOffset == 0)
        #expect(store.dayEvents.map(\.id) == ["today"])
        store.showToday()                                         // already today: nothing re-read
        #expect(service.dayReads == 2)
    }

    // MARK: 🗑 (2026-11-25)

    @Test func deleteWaitsForUndoThenDeletesOnlyThatEvent() async throws {
        let clock = MiddayClock()
        let now = clock.now
        let service = FakeCalendar()
        service.events = [
            CalendarEvent(id: "mine", title: "Lunch", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200),
                          canDelete: true),
            CalendarEvent(id: "meeting", title: "Sync", start: now.addingTimeInterval(9000), end: now.addingTimeInterval(9900)),
        ]
        let store = await store(service, clock: clock)
        store.deleteWindow = .milliseconds(50)

        store.delete(service.events[1])                 // invitees / read-only: never
        #expect(store.pendingDelete == nil)

        store.delete(service.events[0])
        #expect(store.pendingDelete?.id == "mine")
        #expect(service.deleted.isEmpty)                // nothing touched during Undo
        // Waits for the delete (up to 3 s: the whole suite runs at once and the main actor can be busy).
        for _ in 0..<60 where store.pendingDelete != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(service.deleted == ["mine"])
        #expect(store.pendingDelete == nil)
        #expect(store.agenda.map(\.id) == ["meeting"])
    }

    @Test func undoKeepsTheEvent() async throws {
        let clock = MiddayClock()
        let now = clock.now
        let service = FakeCalendar()
        service.events = [CalendarEvent(id: "mine", title: "Lunch", start: now.addingTimeInterval(3600),
                                        end: now.addingTimeInterval(7200), canDelete: true)]
        let store = await store(service, clock: clock)
        store.deleteWindow = .milliseconds(50)
        store.delete(service.events[0])
        store.undoDelete()
        try await Task.sleep(for: .milliseconds(300))
        #expect(service.deleted.isEmpty)
        #expect(store.pendingDelete == nil)
        #expect(store.agenda.map(\.id) == ["mine"])
    }

    @Test func remindersShowInTheDayListAndCanBeDeleted() async throws {
        // Your Left list (2026-11-26): Quick add makes reminders, so the list shows them and 🗑 deletes them too.
        let clock = MiddayClock()
        let now = clock.now
        let service = FakeCalendar()
        service.events = [CalendarEvent(id: "lunch", title: "Lunch", start: now.addingTimeInterval(3600),
                                        end: now.addingTimeInterval(7200))]
        service.reminderItems = [CalendarEvent(id: "reminder|milk", title: "Buy milk", start: now, end: now,
                                               isAllDay: true, canDelete: true, isReminder: true)]
        let store = await store(service, clock: clock)
        for _ in 0..<60 where store.dayReminders.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(store.dayItems.map(\.id) == ["reminder|milk", "lunch"])
        #expect(store.next?.id == "lunch")              // a reminder is never your "next event"
        store.deleteWindow = .milliseconds(50)
        store.delete(store.dayReminders[0])
        #expect(service.deleted.isEmpty)                // Undo first, as for events
        for _ in 0..<60 where !store.dayReminders.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(service.deleted == ["reminder|milk"])
        #expect(store.dayItems.map(\.id) == ["lunch"])
    }

    @Test func tickingAReminderWaitsForUndoThenMarksItDone() async throws {
        // Your ask (2026-11-26): tick the ring to strike a reminder.
        let clock = MiddayClock()
        let now = clock.now
        let service = FakeCalendar()
        service.reminderItems = [CalendarEvent(id: "reminder|milk", title: "Buy milk", start: now, end: now,
                                               isAllDay: true, canDelete: true, isReminder: true)]
        let store = await store(service, clock: clock)
        for _ in 0..<60 where store.dayReminders.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        store.deleteWindow = .milliseconds(50)
        store.complete(store.dayReminders[0])
        #expect(store.pendingIsDone && store.pendingDelete?.id == "reminder|milk")
        #expect(service.completed.isEmpty)              // Undo first
        store.undoDelete()
        try await Task.sleep(for: .milliseconds(200))
        #expect(service.completed.isEmpty && store.pendingDelete == nil)
        store.complete(store.dayReminders[0])
        for _ in 0..<60 where !store.dayReminders.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(service.completed == ["reminder|milk"] && service.deleted.isEmpty)  // ticked, not deleted
        #expect(store.dayItems.isEmpty)
    }

    @Test func otherDaysKeepSwitchedOffCalendarsHidden() async {
        let clock = MiddayClock()
        let tomorrow = clock.now.addingTimeInterval(24 * 3600)
        let service = FakeCalendar()
        service.events = [
            CalendarEvent(id: "holiday", title: "Holiday", start: tomorrow, end: tomorrow.addingTimeInterval(3600), calendarID: "holidays"),
            CalendarEvent(id: "lab", title: "Lab", start: tomorrow, end: tomorrow.addingTimeInterval(3600), calendarID: "work"),
        ]
        let store = await store(service, clock: clock)
        store.hiddenCalendars = ["holidays"]
        store.moveDay(by: 1)
        #expect(store.dayEvents.map(\.id) == ["lab"])
        store.hiddenCalendars = []                                // a change re-reads the day you're on
        #expect(store.dayEvents.map(\.id) == ["holiday", "lab"])
    }

    @Test func theArrowsStopAYearAway() async {
        let store = await store(FakeCalendar(), clock: MiddayClock())
        store.moveDay(by: 500)
        #expect(store.dayOffset == CalendarStore.dayRange.upperBound)
        store.moveDay(by: -1000)
        #expect(store.dayOffset == CalendarStore.dayRange.lowerBound)
    }

    @Test func withoutAccessOtherDaysAreEmpty() async {
        let service = FakeCalendar()
        service.availability = .needsPermission
        service.events = [CalendarEvent(id: "x", title: "X", start: .now.addingTimeInterval(86_400), end: .now.addingTimeInterval(90_000))]
        let store = await store(service, clock: MiddayClock())
        store.moveDay(by: 1)
        #expect(store.dayEvents.isEmpty)
        #expect(service.dayReads == 0)
    }

    @Test func theIslandKeepsItsOneSize() {
        for look in IslandAppearance.allCases {
            #expect(IslandMetrics.size(for: .expanded(.calendar), appearance: look, calendarNewLayout: true)
                    == CGSize(width: 340, height: 196), "\(look)")
        }
        // Quick add while you type: the same height. With the month grid open: only as tall as the form needs, with no
        // header row above it any more (6 pt instead of 42).
        #expect(IslandMetrics.size(for: .expanded(.calendar), appearance: .black, quickAddHeight: 110, calendarNewLayout: true).height == 196)
        #expect(IslandMetrics.size(for: .expanded(.calendar), appearance: .black, quickAddHeight: 265, calendarNewLayout: true).height
                == CGFloat(10 + 265 + 10 + 28))
        // Three 32 pt events (4 apart) fit under the clock row, and the 4th peeks in by 16 pt.
        #expect(IslandMetrics.dayAgendaHeight == 124)
        #expect(IslandMetrics.dayAgendaHeight - (3 * 32 + 3 * 4) == 16)
        #expect(IslandMetrics.dayAgendaHeight > 3 * 32 + 2 * 6 && IslandMetrics.dayAgendaHeight < 4 * 32 + 3 * 6)
    }

    /// Layout B (your pick, 2026-11-25): the red date sits in the tab row beside the tabs; the 22 pt clock and ‹ day ›
    /// share the row under it without touching; the date clears the 30 pt corner. Measured in the real fonts.
    @Test func layoutBFits() {
        let date = NSFont.systemFont(ofSize: CalendarCorners.dateSize, weight: .semibold)
        let widestDate = ["MON 30 MAR", "WED 30 NOV", "WED 30 SEP", "THU 28 AUG", "WED 28 MAY"]
            .map { ($0 as NSString).size(withAttributes: [.font: date]).width }.max() ?? 0
        let capsuleStart = (340 - BrimFeatures.TabBar.width(tabs: 3, compact: true)) / 2
        #expect(CalendarCorners.leading + widestDate + 4 <= capsuleStart, "date \(widestDate), tabs start at \(capsuleStart)")
        // + and ⚙ (2 × 24) clear the capsule on the right.
        #expect((340 + BrimFeatures.TabBar.width(tabs: 3, compact: true)) / 2 + 6 <= 340 - CalendarCorners.trailing - 48)
        // The clock row: the widest 22 pt time, then at least 12 pt, then ‹ day ›.
        let clock = NSFont.monospacedDigitSystemFont(ofSize: BigClock.size, weight: .semibold)
        let widestTime = ["12:59 AM", "10:58 PM", "23:58"].map { ($0 as NSString).size(withAttributes: [.font: clock]).width }.max() ?? 0
        #expect(CalendarCorners.leading + widestTime + 12 <= 340 - CalendarCorners.trailing - DayStepper.width, "time \(widestTime)")
        // The widest day name fits its capsule (6 pt each side).
        let name = NSFont.systemFont(ofSize: 14, weight: .semibold)
        let widestName = ["Wed 30 Sep", "Wed 30 Nov", "Mon 30 Mar", "Wed 28 May"]
            .map { ($0 as NSString).size(withAttributes: [.font: name]).width }.max() ?? 0
        #expect(widestName <= DayStepper.nameWidth - 12, "\(widestName)")
        // The date's top is ~10 pt down, where the 30 pt curve is ~7 pt in; the date starts 24 in.
        let dateTop = CalendarCorners.top + (CalendarCorners.rowHeight - 13) / 2
        let curveIn = 30 - (900 - pow(30 - dateTop, 2)).squareRoot()
        #expect(CalendarCorners.leading - curveIn >= 12)
    }

    /// Droppy-style rows (2026-11-25): title over its time range, 32 pt each. Three fit; a fourth peeks behind the fade.
    @Test func threeEventsFitAndTheFourthPeeks() {
        let room = IslandMetrics.dayAgendaHeight
        #expect(AgendaLayout.height(rows: 3) <= room)
        #expect(AgendaLayout.height(rows: 4) > room)
        #expect(room - AgendaLayout.height(rows: 3) - AgendaLayout.gap >= 12)   // the 4th shows at least 12 pt
        #expect(AgendaLayout.height(rows: 0) == 0)
    }

    /// The list follows your fingers with growing resistance, never more than 60 pt, and fades at most halfway.
    @Test func theListFollowsYourFingers() {
        #expect(DayPaging.follow(0) == 0)
        #expect(DayPaging.follow(-40) < 0 && DayPaging.follow(40) > 0)            // the same way as the fingers
        #expect(abs(DayPaging.follow(40)) < 40)                                    // with some resistance
        #expect(abs(DayPaging.follow(5000)) <= DayPaging.reach)                    // never past 60 pt
        #expect(DayPaging.opacity(0) == 1)
        #expect(DayPaging.opacity(DayPaging.reach) >= 0.5)
    }

    @Test func theNewLayoutIsAlwaysOn() throws {
        // Your call (2026-11-26): Calendar v2 is the Calendar tab, not a switch; an old saved "off" is ignored.
        let defaults = try #require(UserDefaults(suiteName: testSuiteName("CalendarV2Tests")))
        defaults.set(false, forKey: "calendar.newLayout")
        #expect(IslandSettings(defaults: defaults).calendarNewLayout == true)
        #expect(!SettingsSearch.results(for: "tomorrow").map(\.title).contains("New calendar layout"))
    }
}

/// The real Calendar v2 tab in all three looks, today and tomorrow, drawn by the real views (like
/// CalendarTabSnapshotTests). `BRIM_SNAPSHOTS=<folder> swift test --filter CalendarV2SnapshotTests` writes
/// calendar-v2.png.
@MainActor
struct CalendarV2SnapshotTests {
    nonisolated private static let folder = ProcessInfo.processInfo.environment["BRIM_SNAPSHOTS"]

    @Test(.enabled(if: folder != nil)) func renderCalendarV2() async throws {
        let out = URL(fileURLWithPath: try #require(Self.folder))
        let clock = MiddayClock()
        let now = clock.now
        let day: TimeInterval = 24 * 3600
        let service = FakeCalendar()
        service.events = [
            CalendarEvent(id: "a", title: "Operating Systems", start: now.addingTimeInterval(-3 * 3600), end: now.addingTimeInterval(-2 * 3600),
                          color: CalendarColor(red: 0.6, green: 0.35, blue: 0.9)),
            CalendarEvent(id: "b", title: "Library study block", start: now.addingTimeInterval(-20 * 60), end: now.addingTimeInterval(40 * 60),
                          color: CalendarColor(red: 0.95, green: 0.6, blue: 0.2)),
            CalendarEvent(id: "c", title: "Design Review · Weekly", start: now.addingTimeInterval(36 * 60), end: now.addingTimeInterval(96 * 60),
                          meetingURL: URL(string: "https://meet.google.com/abc-defg-hij")),
            CalendarEvent(id: "d", title: "Gym", start: now.addingTimeInterval(6 * 3600), end: now.addingTimeInterval(7 * 3600),
                          color: CalendarColor(red: 0.2, green: 0.8, blue: 0.4)),
            CalendarEvent(id: "t", title: "Networks lab", start: now.addingTimeInterval(day - 2 * 3600), end: now.addingTimeInterval(day),
                          color: CalendarColor(red: 0.2, green: 0.8, blue: 0.4),
                          meetingURL: URL(string: "https://meet.google.com/abc-defg-hij")),
        ]
        // Real events open in Apple's Calendar; without a link a row draws dimmed (a disabled button).
        service.events = service.events.map { var event = $0; event.openURL = URL(string: "ical://ekevent/\(event.id)"); return event }
        let (calendar, _) = calendarStore(service, clock: clock)
        calendar.remindersEnabled = false
        await calendar.setEnabled(true)

        func island(_ look: IslandAppearance) -> some View {
            let size = IslandMetrics.size(for: .expanded(.calendar), appearance: look, calendarNewLayout: true)
            return VStack(spacing: 0) {
                BrimFeatures.TabBar(selected: .calendar, onSelect: { _ in }, keepAwake: false, compact: true)
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: IslandMetrics.tabBarHeight, alignment: .top)
                    .overlay(alignment: .top) {
                        CalendarCorners(actions: .none, showsQuickAdd: true).padding(.top, CalendarCorners.top)
                    }
                CalendarTabView(actions: .none, calendar: calendar, showsEvent: true, newLayout: true)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(width: size.width, height: size.height)
            .modifier(IslandSurfaceStyle(appearance: look, cornerRadius: IslandMetrics.cornerRadius(for: .expanded(.calendar), appearance: look),
                                         shoulder: look == .black ? 6 : 0))
            .padding(.top, IslandMetrics.topGap(for: .expanded(.calendar), appearance: look))
            .frame(width: 400, height: 220, alignment: .top)
            .background(Color(red: 0.42, green: 0.35, blue: 0.30))
        }

        func png(_ name: String) throws {
            let view = VStack(spacing: 8) {
                island(.black)
                island(.blackPill)
                island(.liquidGlass)
            }
            .environment(\.colorScheme, .dark)
            .environment(\.offscreenRender, true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.nsImage)
            let tiff = try #require(image.tiffRepresentation)
            let rep = try #require(NSBitmapImageRep(data: tiff))
            let data = try #require(rep.representation(using: .png, properties: [:]))
            try data.write(to: out.appendingPathComponent(name))
        }
        try png("calendar-v2-today.png")
        calendar.moveDay(by: 1)
        try png("calendar-v2-tomorrow.png")
        calendar.moveDay(by: 1)
        try png("calendar-v2-empty-day.png")
    }
}
