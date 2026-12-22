import AppKit
import EventKit
import Foundation
import BrimCore
import os

/// Quick add's saving (2026-11-23), through Apple's EventKit: into your default Reminders list or calendar, the ones
/// Siri uses. It only adds; Undo deletes only the item it just made (by its identifier). Reminders asks macOS once,
/// the first time you save one; events use the Calendar access Brim already has (or ask, the first time).
public final class EventKitQuickAdd: QuickAddService {
    private let store = EKEventStore()

    public init() {}

    public func add(_ draft: QuickAddDraft) async throws -> String {
        switch draft.kind {
        case .reminder: try await addReminder(draft)
        case .event: try await addEvent(draft)
        }
    }

    public func remove(identifier: String) async {
        guard let item = store.calendarItem(withIdentifier: identifier) else { return }
        do {
            if let reminder = item as? EKReminder {
                try store.remove(reminder, commit: true)
            } else if let event = item as? EKEvent {
                try store.remove(event, span: .thisEvent, commit: true)
            }
        } catch {
            Log.app.error("Quick add: undo failed (\(String(describing: error), privacy: .public))")
        }
    }

    /// "@" picks from these: the calendars or lists you can add to, by name (none until access is given).
    public func destinations(for kind: QuickAddKind) -> [String] {
        let type: EKEntityType = kind == .reminder ? .reminder : .event
        guard EKEventStore.authorizationStatus(for: type) == .fullAccess else { return [] }
        return store.calendars(for: type).filter(\.allowsContentModifications).map(\.title).sorted()
    }

    public func allowDestinations(for kind: QuickAddKind) async -> Bool { await access(kind) }

    public func defaultDestination(for kind: QuickAddKind) -> String? {
        let type: EKEntityType = kind == .reminder ? .reminder : .event
        guard EKEventStore.authorizationStatus(for: type) == .fullAccess else { return nil }
        return (kind == .reminder ? store.defaultCalendarForNewReminders() : store.defaultCalendarForNewEvents)?.title
    }

    public func needsAccess(for kind: QuickAddKind) -> Bool {
        EKEventStore.authorizationStatus(for: kind == .reminder ? .reminder : .event) == .notDetermined
    }

    /// Calendar: `ical://ekevent/<id>` (the link the agenda's rows use). Reminders: its own link to one reminder;
    /// if macOS doesn't take it, Reminders opens on its own.
    public func open(identifier: String, kind: QuickAddKind) {
        let url: URL? = switch kind {
        case .event: CalendarEvent.calendarAppURL(itemID: identifier)
        case .reminder: identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            .flatMap { URL(string: "x-apple-reminderkit://REMCDReminder/" + $0) }
        }
        if let url, NSWorkspace.shared.open(url) { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind == .reminder ? "com.apple.reminders" : "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// "@Work" when it named one, else your default (the one Siri uses).
    private func target(_ draft: QuickAddDraft, type: EKEntityType, fallback: EKCalendar?) -> EKCalendar? {
        guard let name = draft.destination else { return fallback }
        return store.calendars(for: type).first { $0.title == name && $0.allowsContentModifications } ?? fallback
    }

    private func addReminder(_ draft: QuickAddDraft) async throws -> String {
        guard await access(.reminder) else { throw QuickAddError.noAccess(.reminder) }
        guard let list = target(draft, type: .reminder, fallback: store.defaultCalendarForNewReminders()) else {
            throw QuickAddError.noList(.reminder)
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = draft.title
        reminder.calendar = list
        let calendar = Calendar.current
        if let start = draft.start {
            reminder.dueDateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: start)
            reminder.addAlarm(EKAlarm(absoluteDate: start))  // so "call mom 5pm" actually reminds you at 5
        } else if let day = draft.day {
            reminder.dueDateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        }
        do {
            try store.save(reminder, commit: true)
        } catch {
            Log.app.error("Quick add: reminder not saved (\(String(describing: error), privacy: .public))")
            throw QuickAddError.failed
        }
        return reminder.calendarItemIdentifier
    }

    private func addEvent(_ draft: QuickAddDraft) async throws -> String {
        guard await access(.event) else { throw QuickAddError.noAccess(.event) }
        guard let calendar = target(draft, type: .event, fallback: store.defaultCalendarForNewEvents) else {
            throw QuickAddError.noList(.event)
        }
        let event = EKEvent(eventStore: store)
        event.title = draft.title
        event.calendar = calendar
        if let start = draft.start {
            event.startDate = start
            event.endDate = draft.end ?? start.addingTimeInterval(QuickAddParser.defaultEventLength)
        } else {
            let day = draft.day ?? Calendar.current.startOfDay(for: .now)
            event.isAllDay = true
            event.startDate = day
            event.endDate = day
        }
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            Log.app.error("Quick add: event not saved (\(String(describing: error), privacy: .public))")
            throw QuickAddError.failed
        }
        return event.calendarItemIdentifier
    }

    /// Full access (Reminders: asked the first time you save one; macOS remembers your answer).
    private func access(_ kind: QuickAddKind) async -> Bool {
        let type: EKEntityType = kind == .reminder ? .reminder : .event
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: return true
        case .notDetermined: break
        default: return false
        }
        let granted: Bool
        do {
            granted = kind == .reminder ? try await store.requestFullAccessToReminders()
                                        : try await store.requestFullAccessToEvents()
        } catch {
            return false
        }
        if granted { store.reset() }  // pick up the default list or calendar now that Brim may see it
        return granted
    }
}
