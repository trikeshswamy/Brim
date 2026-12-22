import Foundation
import Testing
@testable import BrimCore
@testable import BrimFeatures

final class FakeQuickAdd: QuickAddService {
    var saved: [QuickAddDraft] = []
    var removed: [String] = []
    var error: QuickAddError?

    func add(_ draft: QuickAddDraft) async throws -> String {
        if let error { throw error }
        saved.append(draft)
        return "id-\(saved.count)"
    }

    func remove(identifier: String) async { removed.append(identifier) }
    var names: [String] = []
    var nameReads = 0
    func destinations(for kind: QuickAddKind) -> [String] {
        nameReads += 1
        return allowed ? names : []
    }
    var allowed = true
    var allowAnswer = true
    func allowDestinations(for kind: QuickAddKind) async -> Bool {
        allowed = allowAnswer
        return allowAnswer
    }
    var notAsked = false
    func needsAccess(for kind: QuickAddKind) -> Bool { notAsked }
    var opened: [(String, QuickAddKind)] = []
    func open(identifier: String, kind: QuickAddKind) { opened.append((identifier, kind)) }
}

/// Quick add's box (2026-11-23): it saves what the preview says, Undo removes only that, and it never touches your
/// real lists in tests.
struct QuickAddStoreTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }()

    func store(_ service: FakeQuickAdd, defaults: UserDefaults? = nil) -> QuickAddStore {
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 14))!
        let store = QuickAddStore(service: service, now: { now }, calendar: { [calendar] in calendar }, defaults: defaults)
        store.undoWindow = .seconds(60)
        return store
    }

    @Test func savesWhatThePreviewSays() async {
        let service = FakeQuickAdd()
        let box = store(service)
        box.open()
        box.text = "call mom 5pm"
        #expect(box.preview == "“call” is a to-do · Tab switches")
        #expect(box.previewShort == "“call” is a to-do")
        #expect(box.addLabel == "Add reminder ↩")
        await box.submit()
        #expect(service.saved.map(\.title) == ["call mom"])
        #expect(box.preview.hasPrefix("✓ Added to Reminders · Today 5:00"))
        // v5: the box is empty and the form stays for the next one.
        #expect(box.isOpen && box.text.isEmpty && box.isAdded)
        box.text = "b"
        #expect(box.phase == .typing)                  // typing the next one: "✓ Added" steps aside
    }

    @Test func undoRemovesOnlyWhatItAdded() async {
        let service = FakeQuickAdd()
        let box = store(service)
        box.open()
        box.kind = .event
        box.text = "standup 3-4pm"
        await box.submit()
        await box.undo()
        #expect(service.removed == ["id-1"])
        #expect(box.phase == .typing)
        #expect(box.text == "standup 3-4pm")   // your words back, to fix
        await box.undo()                        // a second Undo does nothing
        #expect(service.removed == ["id-1"])
    }

    @Test func nothingToSaveOrRefused() async {
        let service = FakeQuickAdd()
        let box = store(service)
        box.open()
        box.text = "5pm"
        await box.submit()
        #expect(service.saved.isEmpty)
        service.error = .noAccess(.reminder)
        box.text = "buy milk"
        await box.submit()
        #expect(box.phase == .failed(QuickAddError.noAccess(.reminder).message))
        box.text = "buy milk now"   // typing again clears the message
        #expect(box.phase == .typing)
    }

    /// v3 (your mockups, 2026-11-23): the wheels can't land on the wrong half of the day, and the grid picks a day.
    @Test func wheelsAndGrid() {
        let box = store(FakeQuickAdd())
        box.open()
        box.kind = .event
        box.text = "test standup"
        box.openTime(.start)                                   // no time yet: the next whole hour (3 PM at 2 PM)
        #expect(box.editing == .start)
        #expect(box.wheel(for: .start) == WheelTime(hour: 3, minute: 0, pm: true))
        box.setWheel(WheelTime(hour: 3, minute: 30, pm: true), for: .start)
        box.setWheel(WheelTime(hour: 5, minute: 0, pm: true), for: .end)
        #expect(box.timeLabel?.contains("3:30") == true && box.timeLabel?.contains("5:00") == true)
        box.openDate()
        #expect(box.monthCells.count % 7 == 0 && box.monthCells.count <= 42 && box.weekdayInitials.count == 7)
        #expect(box.quickDays.map(\.label) == ["Today", "Tomorrow", "Weekend", "Next week"])
        let friday = box.monthCells.compactMap { $0 }.first { calendar.component(.day, from: $0) == 27 }!
        box.pick(day: friday)
        #expect(box.editing == nil)
        let draft = box.draft!
        #expect(calendar.component(.day, from: draft.start!) == 27 && calendar.component(.hour, from: draft.start!) == 15)
        #expect(box.formHeight == 140)   // a first guess until the form measures itself
    }

    /// Settings → General → Clock (2026-11-23): 12 or 24 hours everywhere, Match macOS by default.
    @Test func clockFormat() throws {
        let suite = "QuickAddStoreTests.clock.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); Clock.format = .system }
        let settings = IslandSettings(defaults: defaults)
        #expect(settings.clockFormat == .system)
        let us = Locale(identifier: "en_US")
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 21, minute: 4))!
        settings.clockFormat = .twentyFourHour
        #expect(date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Clock.locale(base: us),
                                                calendar: calendar, timeZone: calendar.timeZone)) == "21:04")
        #expect(Clock.uses24Hour())
        settings.clockFormat = .twelveHour
        #expect(!Clock.uses24Hour())
        #expect(IslandSettings(defaults: defaults).clockFormat == .twelveHour)   // remembered
        #expect(SettingsSearch.results(for: "24-hour").map(\.title) == ["Clock"])
    }

    @Test func theSwitchStartsOffAndIsFindable() throws {
        let suite = "QuickAddStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(IslandSettings(defaults: defaults).quickAdd == false)
        #expect(SettingsSearch.results(for: "reminder").map(\.title).contains("Quick add"))
    }

    // MARK: v4 (2026-11-25): one click fewer

    @Test func theKindFollowsYourWordsUntilYouClickOne() {
        let box = store(FakeQuickAdd())
        box.open()
        box.text = "call mom 5pm"
        #expect(box.kind == .reminder)
        box.text = "lunch with sam 1-2pm"
        #expect(box.kind == .event)                    // a range: an event, no click needed
        #expect(box.preview.hasPrefix("It has an end time"))
        box.kind = .reminder                           // your click wins
        box.text = "lunch with sam 1-3pm"
        #expect(box.kind == .reminder)
        box.open()                                     // a new one guesses again
        box.text = "standup 3-4pm"
        #expect(box.kind == .event)
    }

    @Test func atSavesIntoThatCalendar() async {
        let service = FakeQuickAdd()
        service.names = ["Home", "Work"]
        let box = store(service)
        box.open()
        box.text = "review 3-4pm @work"
        #expect(box.destinationLabel == "Work")
        await box.submit()
        #expect(service.saved.first?.title == "review")
        #expect(service.saved.first?.destination == "Work")
        #expect(service.nameReads <= 2)                // read once per kind, not on every key
    }

    @Test func atShowsYourCalendarsToClick() async {
        // Your report (2026-11-26): nothing showed after "@".
        let service = FakeQuickAdd()
        service.names = ["Family", "Home", "Work Projects"]
        let box = store(service)
        box.open()
        box.text = "lunch 1-2pm @"
        #expect(box.mentionMatches == ["Family", "Home", "Work Projects"])
        box.text = "lunch 1-2pm @wo"
        #expect(box.mentionMatches == ["Work Projects"])
        #expect(box.completeMention())                 // Return picks the first
        #expect(box.text == "lunch 1-2pm @WorkProjects ")
        #expect(box.mentionMatches.isEmpty)            // a space after it: the list goes
        #expect(!box.completeMention())                // so the next Return saves
        await box.submit()
        #expect(service.saved.first?.destination == "Work Projects")
        box.open()
        box.text = "x @home"
        #expect(box.mentionMatches.isEmpty)            // already a whole name: Return saves
    }

    @Test func atWithoutAccessOffersAllow() async {
        let service = FakeQuickAdd()
        service.names = ["Errands"]
        service.allowed = false
        let box = store(service)
        box.open()
        box.text = "milk @"
        #expect(box.mentionNeedsAccess)
        service.allowAnswer = false
        await box.allowDestinations()
        #expect(box.preview.contains("System Settings"))
        service.allowAnswer = true
        await box.allowDestinations()
        #expect(!box.mentionNeedsAccess)
        #expect(box.mentionMatches == ["Errands"])
    }

    @Test func dayAndTimeWorkBeforeYouType() {
        let box = store(FakeQuickAdd())
        box.open()
        let before = box.dayLabel
        box.text = "call mom"
        #expect(before == box.dayLabel)                // the same day you'd get by typing (was "Day", half strength)
        box.text = ""
        box.openTime(.start)
        #expect(box.timeLabel != nil)                  // the wheels' time shows straight away
        box.text = "call mom"
        #expect(box.draft?.start != nil)               // and it's kept once you type
    }

    @Test func theEmptyHintIsNotTheBoxsOwnExample() {
        let box = store(FakeQuickAdd())
        box.open()
        #expect(!box.preview.contains("call mom"))     // the box already shows "call mom 5pm"
    }

    // MARK: v5 (your mockups, 2026-12-11): guess, say why, Tab switches, Brim remembers

    @Test func tabSwitchesAndBrimRemembersTheWord() async throws {
        let suite = "QuickAddStoreTests.learn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = FakeQuickAdd()
        let box = store(service, defaults: defaults)
        box.open()
        box.text = "pottery 6pm"
        #expect(box.kind == .reminder)
        box.toggleKind()                               // Tab
        #expect(box.kind == .event)
        #expect(box.preview == "You switched it · Tab switches")
        await box.submit()
        #expect(service.saved.last?.kind == .event)
        #expect(box.preview == "✓ Added. Next time “pottery” starts as an event")
        // Another day, a new Brim: the word is remembered (on this Mac only).
        let later = store(service, defaults: defaults)
        later.open()
        later.text = "pottery tomorrow 7pm"
        #expect(later.kind == .event)
        #expect(later.preview.hasPrefix("You switched “pottery” before"))
        // Switching back to Brim's own guess forgets it.
        later.toggleKind()
        await later.submit()
        later.text = "pottery 8pm"
        #expect(later.kind == .reminder)
    }

    @Test func tabWithNothingTypedDoesNothing() {
        let box = store(FakeQuickAdd())
        box.open()
        box.toggleKind()
        #expect(box.pickedKind == nil)
    }

    @Test func undoGivesBackYourWordsAndYourSwitch() async {
        let service = FakeQuickAdd()
        let box = store(service)
        box.open()
        box.text = "yoga 7am"
        box.toggleKind()                               // yoga guesses event; switched to reminder
        #expect(box.kind == .reminder)
        await box.submit()
        #expect(box.text.isEmpty)
        await box.undo()
        #expect(box.text == "yoga 7am" && box.kind == .reminder && service.removed == ["id-1"])
    }

    @Test func examplesShowForYourFirstThree() async {
        let service = FakeQuickAdd()
        let box = store(service)
        box.open()
        #expect(box.showsExamples)
        box.useExample(QuickAddStore.examples[1])
        #expect(box.kind == .event && !box.showsExamples)
        for line in ["a 5pm", "b 6pm", "c 7pm"] {
            box.text = line
            await box.submit()
        }
        #expect(box.adds == 3 && !box.showsExamples)   // then the empty box shows the preview row instead
    }

    @Test func theEmptyBoxTeachesTheShortcut() {
        let box = store(FakeQuickAdd())
        box.open()
        #expect(box.preview == "Return adds · Esc closes")
        box.shortcutName = "⌃⌥N"
        #expect(box.preview == "⌃⌥N opens this from any app")
    }

    @Test func theListChipPicksWhereItGoes() async {
        let service = FakeQuickAdd()
        service.names = ["Errands", "Home"]
        let box = store(service)
        box.open()
        box.text = "milk"
        #expect(box.destinationLabel == "Reminders")   // no default name from macOS: the app's name
        box.openList()
        #expect(box.choosingList && box.listChoices == ["Errands", "Home"])
        box.pickList("Errands")
        #expect(!box.choosingList && box.destinationLabel == "Errands")
        await box.submit()
        #expect(service.saved.last?.destination == "Errands")
        #expect(box.preview.hasPrefix("✓ Added to Errands · "))
        box.text = "milk"
        box.pickList("Home")
        box.kind = .event                              // a list isn't a calendar: back to the default
        #expect(box.destinationLabel == "Calendar")
    }

    @Test func theListChipAsksForAccessFirst() {
        let service = FakeQuickAdd()
        service.names = ["Errands"]
        service.allowed = false
        let box = store(service)
        box.open()
        box.text = "milk"
        box.openList()
        #expect(box.listNeedsAccess)
    }

    @Test func theFirstAddSaysMacOSWillAsk() {
        let service = FakeQuickAdd()
        service.notAsked = true
        let box = store(service)
        box.open()
        box.text = "call mom"
        #expect(box.preview == "First one: macOS asks to let Brim use Reminders")
    }

    @Test func clickingAddedOpensIt() async {
        let service = FakeQuickAdd()
        let box = store(service)
        box.open()
        box.text = "standup 3-4pm"
        await box.submit()
        box.openAdded()
        #expect(service.opened.map(\.0) == ["id-1"] && service.opened.first?.1 == .event)
        #expect(!box.isOpen)
    }

    @Test func aShortTimeForTheRow() {
        let box = store(FakeQuickAdd())
        box.open()
        box.text = "sync 1-2pm"
        let short = box.shortTimeLabel.lowercased()
        #expect(short.hasPrefix("1:00") && short.components(separatedBy: "pm").count == 2)   // one PM
        box.text = "sync 11am-1pm"
        #expect(box.shortTimeLabel.lowercased().contains("am") && box.shortTimeLabel.lowercased().contains("pm"))
        box.text = "milk"
        #expect(box.shortTimeLabel == "No time")
        box.kind = .event
        #expect(box.shortTimeLabel == "All day")
    }

    @Test func escStepsBackOneThingAtATime() {
        let service = FakeQuickAdd()
        service.names = ["Home"]
        let box = store(service)
        box.open()
        box.text = "milk"
        box.openList()
        box.escape()
        #expect(box.isOpen && !box.choosingList)
        box.openDate()
        box.escape()
        #expect(box.isOpen && box.editing == nil)
        box.escape()
        #expect(!box.isOpen)
    }
}
