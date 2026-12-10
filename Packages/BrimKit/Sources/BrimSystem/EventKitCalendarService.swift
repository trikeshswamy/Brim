import AppKit
import EventKit
import BrimCore
import os

/// Your calendars through EventKit (P-4, F8): every account the Calendar app has (on the test Mac, checked
/// 2026-09-30: 11 Google/CalDAV, 3 iCloud, 1 subscribed, birthdays).
///
/// Never polls: EventKit's change notification, the day changing, the time zone changing and waking up are
/// the only triggers. Needs Calendar access (asked once) and, with the hardened runtime, the calendars
/// entitlement; without it macOS refuses silently, with no prompt.
public final class EventKitCalendarService: CalendarService {
    public let changes: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation
    private let store = EKEventStore()
    private var observers: [NSObjectProtocol] = []

    public init() {
        (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Full access already given: Settings turns the calendar on at first only then, so no surprise prompt.
    public static var isAuthorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    public var availability: Availability {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .ready
        case .notDetermined: .starting
        case .denied, .restricted, .writeOnly: .needsPermission
        @unknown default: .unavailable(reason: "Calendar access is in a state Brim doesn't know.")
        }
    }

    public func requestAccess() async -> Bool {
        let granted = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            store.requestFullAccessToEvents { granted, _ in done.resume(returning: granted) }
        }
        if granted { store.reset() }  // a store made before access was given may not see the calendars yet
        return granted
    }

    public func eventsToday() -> [CalendarEvent] {
        guard Self.isAuthorized else { return [] }
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: Date())
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        // Includes events that started before today and are still running.
        let predicate = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
        return store.events(matching: predicate).map(Self.event)
    }

    public func events(on day: Date) -> [CalendarEvent] {
        guard Self.isAuthorized else { return [] }
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        let predicate = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
        return store.events(matching: predicate).map(Self.event)
    }

    public func calendars() -> [CalendarSource] {
        guard Self.isAuthorized else { return [] }
        return store.calendars(for: .event)
            .map { CalendarSource(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "Other",
                                  color: Self.color($0.cgColor)) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    public func start() {
        guard observers.isEmpty else { return }
        for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.continuation.yield(()) }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                                           object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.continuation.yield(()) }
        })
    }

    /// Calendar v2's 🗑: finds this exact time of the event (a repeating one has one identifier for every time) and
    /// deletes only it. Brim calls this 5 s after your click, once Undo is gone.
    public func reminders(on day: Date) async -> [CalendarEvent] {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return [] }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        // Due from this day's midnight to just before the next (EventKit's end is inclusive).
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: start, ending: end.addingTimeInterval(-1),
                                                              calendars: nil)
        return await withCheckedContinuation { continuation in
            // EventKit calls back on its own queue. @Sendable keeps this closure (and the mapping in it) off the main
            // actor: the package's default isolation made it main-only, and the check crashed Brim Dev ~1 s after
            // launch once Reminders was allowed (your report 2026-11-26: "I can't open it").
            store.fetchReminders(matching: predicate) { @Sendable found in
                continuation.resume(returning: Self.reminders(found, calendar: calendar))
            }
        }
    }

    /// Off the main actor, on EventKit's queue: the day's reminders as list rows, all-day ones first.
    nonisolated private static func reminders(_ found: [EKReminder]?, calendar: Calendar) -> [CalendarEvent] {
        var items: [CalendarEvent] = []
        for item in found ?? [] {
            if let row = reminder(item, calendar: calendar) { items.append(row) }
        }
        return items.sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
    }

    public func delete(_ event: CalendarEvent) async -> Bool {
        if event.isReminder { return deleteReminder(event) }
        guard Self.isAuthorized, event.canDelete,
              let itemID = event.id.split(separator: "|").first.map(String.init) else { return false }
        let predicate = store.predicateForEvents(withStart: event.start, end: max(event.end, event.start.addingTimeInterval(1)),
                                                 calendars: nil)
        guard let match = store.events(matching: predicate).first(where: {
            $0.calendarItemIdentifier == itemID && $0.startDate == event.start
        }), Self.deletable(match) else { return false }
        do {
            try store.remove(match, span: .thisEvent, commit: true)
            return true
        } catch {
            Log.app.error("Calendar: event not deleted (\(String(describing: error), privacy: .public))")
            return false
        }
    }

    public func complete(_ event: CalendarEvent) async -> Bool {
        guard event.isReminder, event.canDelete, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
              let itemID = event.id.split(separator: "|").last.map(String.init),
              let reminder = store.calendarItem(withIdentifier: itemID) as? EKReminder,
              reminder.calendar?.allowsContentModifications == true else { return false }
        reminder.isCompleted = true  // also sets its completion date, as ticking it in Reminders does
        do {
            try store.save(reminder, commit: true)
            return true
        } catch {
            Log.app.error("Calendar: reminder not ticked (\(String(describing: error), privacy: .public))")
            return false
        }
    }

    private func deleteReminder(_ event: CalendarEvent) -> Bool {
        guard event.canDelete, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
              let itemID = event.id.split(separator: "|").last.map(String.init),
              let reminder = store.calendarItem(withIdentifier: itemID) as? EKReminder,
              reminder.calendar?.allowsContentModifications == true else { return false }
        do {
            try store.remove(reminder, commit: true)
            return true
        } catch {
            Log.app.error("Calendar: reminder not deleted (\(String(describing: error), privacy: .public))")
            return false
        }
    }

    /// "reminder|<id>": due at its time, or that whole day when it has no time.
    nonisolated private static func reminder(_ reminder: EKReminder, calendar: Calendar) -> CalendarEvent? {
        guard let parts = reminder.dueDateComponents, let due = calendar.date(from: parts) else { return nil }
        let title = reminder.title ?? ""
        return CalendarEvent(id: "reminder|\(reminder.calendarItemIdentifier)", title: title.isEmpty ? "Reminder" : title,
                             start: due, end: due, isAllDay: parts.hour == nil, color: color(reminder.calendar?.cgColor),
                             calendarID: reminder.calendar?.calendarIdentifier,
                             canDelete: reminder.calendar?.allowsContentModifications == true, isReminder: true)
    }

    /// Yours to delete: a calendar you can change (not subscribed, not birthdays) and nobody invited.
    private static func deletable(_ event: EKEvent) -> Bool {
        guard let calendar = event.calendar, calendar.allowsContentModifications,
              calendar.type != .subscription, calendar.type != .birthday else { return false }
        return (event.attendees ?? []).isEmpty
    }

    private static func event(_ event: EKEvent) -> CalendarEvent {
        let declined = event.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined
        let title = event.title ?? ""
        return CalendarEvent(id: "\(event.calendarItemIdentifier)|\(event.startDate.timeIntervalSince1970)",
                             title: title.isEmpty ? "Event" : title, start: event.startDate, end: event.endDate,
                             isAllDay: event.isAllDay, declined: declined, color: color(event.calendar?.cgColor),
                             meetingURL: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]),
                             openURL: CalendarEvent.calendarAppURL(itemID: event.calendarItemIdentifier),
                             calendarID: event.calendar?.calendarIdentifier, canDelete: deletable(event))
    }

    nonisolated private static func color(_ cgColor: CGColor?) -> CalendarColor {
        guard let cgColor, let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let parts = cgColor.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
              parts.count >= 3 else { return .fallback }
        return CalendarColor(red: Double(parts[0]), green: Double(parts[1]), blue: Double(parts[2]))
    }
}
