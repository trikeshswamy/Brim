import AppKit
import SwiftUI
import BrimCore

/// The Calendar tab (decision 7, 2026-09-30): the time and date with the gear, then today's agenda: ended events
/// dimmed, the current one "now · until 17:00", the rest counting down, Join where there's a meeting link.
/// Three rows show; more scroll, starting at the next event.
struct CalendarTabView: View {
    let actions: IslandActions
    var calendar: CalendarStore?
    /// Settings → Calendar → Show your next event.
    var showsEvent = false
    /// Settings → Calendar → Quick add: the + beside the gear.
    var showsQuickAdd = false
    /// Its form takes the agenda's place while open.
    var quickAdd: QuickAddStore?
    /// Settings → Calendar → New calendar layout (Calendar v2): the time, + and ⚙ move to the tab row's corners
    /// (`CalendarCorners`), and a ‹ Today › row takes the header's place.
    var newLayout = false
    @Environment(\.offscreenRender) private var offscreenRender
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandUnderNotch) private var underNotch
    /// Calendar v2: how far the list sits off to the side (following your fingers, or springing in).
    @State private var slide: CGFloat = 0
    /// Calendar v2: the ‹ or › arrow's twitch as the day changes (negative: the left one).
    @State private var arrowKick: CGFloat = 0

    var body: some View {
        if newLayout { dayLayout } else { headerLayout }
    }

    /// Calendar v2, layout B (your pick, 2026-11-25): the red date sits in the tab row's corner; under it a 22 pt clock
    /// on the left and ‹ day › on the right; then that day's events (28 + 6 above the list, 10 below). Away from today
    /// the day's name is lit and the clock dims, so it's clear which day the list shows. A two-finger swipe moves the
    /// list with your fingers, then it springs into the next or previous day.
    private var dayLayout: some View {
        VStack(alignment: .leading, spacing: underNotch ? 2 : 6) {
            if let quickAdd, quickAdd.isOpen {
                QuickAddForm(store: quickAdd)
                    .padding(.top, 10)
                    .transition(.opacity)
            } else {
                HStack(spacing: 0) {
                    if underNotch {
                        // Layout A, one line (your pick, 2026-12-10: the date over the clock cut the third event): the
                        // clock, then the red date on its baseline. Another day names itself in the stepper's capsule,
                        // so the date steps aside there and the row never crowds.
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            BigClock(dimmed: canBrowse && (calendar?.dayOffset ?? 0) != 0)
                            if (calendar?.dayOffset ?? 0) == 0 {
                                CalendarCorners(actions: actions, part: .date)
                            }
                        }
                        .padding(.leading, CalendarCorners.leading - 18)
                    } else {
                        BigClock(dimmed: canBrowse && (calendar?.dayOffset ?? 0) != 0)
                            .padding(.leading, CalendarCorners.leading - 18)
                    }
                    Spacer(minLength: 8)
                    if underNotch {
                        // + ⚙ beside ‹ ›: every action of the page in one row, on the right.
                        CalendarCorners(actions: actions, showsQuickAdd: showsQuickAdd, quickAdd: quickAdd, part: .buttons)
                            .padding(.trailing, 2)
                    }
                    if canBrowse, let calendar {
                        DayStepper(calendar: calendar, kick: arrowKick, step: { step($0, haptic: false) })
                            .padding(.trailing, CalendarCorners.trailing - 18)
                    }
                }
                .frame(height: underNotch ? IslandMetrics.notchCalendarHeader : 28)
                if canBrowse, let calendar {
                    Group {
                        if calendar.dayItems.isEmpty {
                            Text(calendar.dayOffset == 0 ? "Nothing else today" : "No events")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                        } else {
                            agenda(calendar, events: calendar.dayItems, isToday: calendar.dayOffset == 0,
                                   height: IslandMetrics.dayAgendaHeight(underNotch: underNotch), large: true)
                        }
                    }
                    .offset(x: slide)
                    .opacity(DayPaging.opacity(slide))
                } else {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(height: 32)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, underNotch ? IslandMetrics.notchPageTop : 0)  // under a notch: 8 pt under the camera row
        .padding(.bottom, underNotch ? 2 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // No clip here: the island's own shape clips the sliding list (every look), and Quick add stays untouched.
        .onSidewaysPaging(changed: { dx in
            guard canBrowse, quickAdd?.isOpen != true, !reduceMotion else { return }
            slide = DayPaging.follow(dx)
        }, ended: { dx, speed in
            let days = CalendarRules.daySwipe(dx: dx, speed: speed)
            guard canBrowse, quickAdd?.isOpen != true, days != 0 else {
                withAnimation(DayPaging.settle) { slide = 0 }
                return
            }
            step(days, haptic: true)
            Usage.note("calendar.swipeDay")
        })
        // Every open starts on today.
        .onDisappear {
            calendar?.showToday()
            slide = 0
        }
    }

    /// The calendar is on and readable: the day row and the swipe work.
    private var canBrowse: Bool { showsEvent && calendar?.availability == .ready }

    /// One day back (-1), forward (+1), or back to today (0): the new day's list comes in from the side you're heading
    /// to and settles with a small bounce, and that side's arrow twitches. Reduce Motion: it just changes.
    private func step(_ days: Int, haptic: Bool) {
        guard let calendar else { return }
        let before = calendar.dayOffset
        if days == 0 { calendar.showToday() } else { calendar.moveDay(by: days) }
        let moved = calendar.dayOffset - before
        guard moved != 0 else {
            withAnimation(DayPaging.settle) { slide = 0 }
            return
        }
        if haptic { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        guard !reduceMotion, !offscreenRender else {
            slide = 0
            return
        }
        var jump = Transaction()
        jump.disablesAnimations = true
        withTransaction(jump) {
            slide = moved > 0 ? DayPaging.entry : -DayPaging.entry
            arrowKick = moved > 0 ? DayPaging.kick : -DayPaging.kick
        }
        // Next run of the loop, so SwiftUI draws the jump before springing back.
        DispatchQueue.main.async {
            withAnimation(DayPaging.bounce) {
                slide = 0
                arrowKick = 0
            }
        }
    }

    private var headerLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                // Redraws once a minute, only while this tab is on screen. Your menu bar is hidden, so the clock
                // lives here.
                TimelineView(.everyMinute) { context in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Clock.time(context.date))
                            .font(.system(size: 20, weight: .semibold).monospacedDigit())
                        // "Tue 24 Nov" (was "Tuesday, November 24"): fits the 340 pt island beside + and ⚙.
                        Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if showsQuickAdd, quickAdd?.isOpen != true {
                    Button(action: actions.quickAdd) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Add a reminder or an event")
                    .accessibilityLabel("Add a reminder or an event")
                }
                Button(action: actions.openSettings) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }
            .frame(height: 26)
            if let quickAdd, quickAdd.isOpen {
                QuickAddForm(store: quickAdd)
                    .transition(.opacity)
            } else if showsEvent, let calendar, !calendar.agenda.isEmpty {
                agenda(calendar, events: calendar.agenda, isToday: true, height: IslandMetrics.agendaHeight)
            } else {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(height: 32)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func agenda(_ calendar: CalendarStore, events: [CalendarEvent], isToday: Bool, height: CGFloat,
                        large: Bool = false) -> some View {
        // Calendar v2 (your pick, 2026-11-25, from Droppy): the title, then "3:00 – 4:00 PM" under it, no time column;
        // today's current event adds "· now" (no countdown: the end time took its place, 2026-11-25).
        let next = large && isToday ? calendar.next?.id : nil
        let rows = VStack(spacing: large ? AgendaLayout.gap : 6) {
            ForEach(events) { event in
                AgendaRow(event: event, isToday: isToday, large: large, isNext: event.id == next,
                          pending: large && calendar.pendingDelete?.id == event.id,
                          onDelete: large && event.canDelete ? { calendar.delete(event) } : nil,
                          pendingDone: calendar.pendingIsDone,
                          onTick: large && event.isReminder && event.canDelete ? { calendar.complete(event) } : nil,
                          onUndo: calendar.undoDelete)
                    .id(event.id)
            }
        }
        // Three fit in the tab's one height and a fourth peeks; Calendar v2 fades the bottom when more scroll.
        // The open Calendar measures its rows (a wrapped title makes one taller): all of them if they fit, else the
        // scrolling list with the fade.
        if large && !offscreenRender {
            ViewThatFits(in: .vertical) {
                rows
                scrollingAgenda(rows, calendar: calendar, events: events, isToday: isToday, height: height)
            }
            .frame(height: height, alignment: .top)
        } else {
            plainAgenda(rows, calendar: calendar, events: events, isToday: isToday, height: height, large: large)
        }
    }

    private func scrollingAgenda(_ rows: some View, calendar: CalendarStore, events: [CalendarEvent], isToday: Bool,
                                 height: CGFloat) -> some View {
        ScrollViewReader { reader in
            ScrollView(.vertical, showsIndicators: false) { rows }
                .frame(height: height)
                .onAppear {
                    if isToday, let next = events.first(where: { $0.end > .now }) { reader.scrollTo(next.id, anchor: .top) }
                }
        }
        .id(calendar.dayOffset)
        .mask { AgendaLayout.fade }
    }

    @ViewBuilder
    private func plainAgenda(_ rows: some View, calendar: CalendarStore, events: [CalendarEvent], isToday: Bool,
                             height: CGFloat, large: Bool) -> some View {
        let overflows = large ? AgendaLayout.height(rows: events.count) > height : events.count > 3
        if overflows && !offscreenRender {
            ScrollViewReader { reader in
                ScrollView(.vertical, showsIndicators: false) { rows }
                    .frame(height: height)
                    .onAppear {
                        // Today starts at the next event, not at this morning's; other days at their first.
                        if isToday, let next = events.first(where: { $0.end > .now }) { reader.scrollTo(next.id, anchor: .top) }
                    }
            }
            // A new day starts at its top.
            .id(calendar.dayOffset)
            .mask { if large { AgendaLayout.fade } else { Rectangle() } }
        } else if overflows {
            // Snapshots (no ScrollView): the same window onto the list.
            rows.frame(height: height, alignment: .top).clipped()
                .mask { if large { AgendaLayout.fade } else { Rectangle() } }
        } else {
            rows
        }
    }

    private var message: String {
        guard showsEvent else { return "Calendar is off: Settings → Calendar" }
        switch calendar?.availability {
        // `.starting` = macOS hasn't asked yet (see CalendarStore.message): it needs your OK, so say how.
        case .needsPermission?, .starting?: return "Allow Calendar access in Settings → Calendar"
        case .unavailable?: return "Calendar unavailable"
        default: return "Nothing else today"
        }
    }
}

/// One event: time, the calendar's colour, title, and "ended", "now · until 17:00" or "in 36 min"; Join while it's
/// still to come or running. A click on the event opens it in Apple's Calendar app (your question, 2026-10-05).
private struct AgendaRow: View {
    let event: CalendarEvent
    /// Another day (Calendar v2's arrows): no countdown and no Join, just when it ends.
    var isToday = true
    /// Calendar v2's bigger type: time 13, title 14, detail 12 (was 12 / 13 / 11).
    var large = false
    /// Calendar v2: today's next or current event, whose range also says "now" while it runs.
    var isNext = false
    /// Calendar v2's 🗑 (2026-11-25): just deleted, so the row reads "Deleted · Undo" for 5 s.
    var pending = false
    /// The 🗑, shown while the pointer is on the row; nil: not yours to delete (invitees, a read-only calendar).
    var onDelete: (() -> Void)?
    /// Pending, and it's a tick (a reminder done), not a delete: "Done" instead of "Deleted".
    var pendingDone = false
    /// A reminder's ring: click to tick it done (Undo for 5 s).
    var onTick: (() -> Void)?
    var onUndo: () -> Void = {}
    @Environment(\.openURL) private var openURL
    @State private var hovering = false

    var body: some View {
        if pending { deletedRow } else { eventRow }
    }

    /// Nothing is deleted yet: Undo just keeps it (CalendarStore.delete).
    private var deletedRow: some View {
        HStack(spacing: 9) {
            if pendingDone {
                // Click the ticked ring again to undo, right where you ticked it (your ask, 2026-11-26: Undo was at
                // the far right, so you had to move the pointer across).
                Button(action: onUndo) { tickedRing.frame(width: 22, height: 28).contentShape(Rectangle()).frame(width: 3) }
                    .buttonStyle(.plain)
                    .help("Not done (Undo)")
                    .accessibilityLabel("Mark \(event.title) as not done")
            } else {
                marker.opacity(0.35)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(.system(size: 14, weight: .semibold)).strikethrough().lineLimit(1)
                Text(pendingDone ? "Done" : "Deleted").font(.system(size: 12))
            }
            .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Button("Undo", action: onUndo)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10).frame(height: 22)
                .background(Capsule().fill(Color.white.opacity(0.14)))
                .contentShape(Capsule())
                .help("Keep it")
        }
        .frame(height: AgendaLayout.fullRow)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.title), \(pendingDone ? "done" : "deleted")")
        .accessibilityAction(named: "Undo", onUndo)
    }

    private var eventRow: some View {
        TimelineView(.everyMinute) { context in
            let ended = event.end <= context.date
            HStack(spacing: 9) {
                // A reminder's ring is its own button, outside the row's: the row's is off for reminders (no Calendar
                // link), and a button inside an off button is off too (your report 2026-11-26: the tick did nothing).
                if onTick != nil { marker }
                Button {
                    if let url = event.openURL {
                        Usage.note("calendar.openEvent")
                        openURL(url)
                    }
                } label: {
                    HStack(spacing: 9) {
                        // Calendar v2 has no time column: the range sits under the title, and titles get the room.
                        if !large {
                            // Wide enough for "12:30 PM" on one line (your Mac uses 12-hour time; 44 pt wrapped "PM").
                            Text(Clock.time(event.start))
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(width: 62, alignment: .leading)
                        }
                        if onTick == nil { marker }
                        VStack(alignment: .leading, spacing: large ? 0 : 1) {
                            // The open Calendar wraps a long title onto a second line (your trial pick, 2026-12-10).
                            Text(event.title).font(.system(size: large ? 14 : 13, weight: .semibold))
                                .lineLimit(large ? 2 : 1)
                                .fixedSize(horizontal: false, vertical: large)
                            Text(large ? range(ended: ended, now: context.date) : detail(ended: ended, now: context.date))
                                .font(.system(size: large ? 12 : 11).monospacedDigit())
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // A reminder has no Calendar link, but its row stays bright: an off button greys its whole label
                // (your screenshot 2026-11-26: "Book Massage" due 9 PM looked like an ended event). A click does nothing.
                .disabled(event.openURL == nil && !event.isReminder)
                .help(event.isReminder ? "" : "Open in Calendar")
                // Join stays its own button, beside the event's.
                if isToday, !ended, let url = event.meetingURL {
                    JoinButton(small: true) { openURL(url) }
                }
                // Always there (so nothing shifts), seen only under the pointer; VoiceOver always has it.
                if let onDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(hovering)
                    .help("Delete (Undo for 5 s)")
                    .accessibilityLabel("Delete \(event.title)")
                }
            }
            .frame(minHeight: AgendaLayout.fullRow, maxHeight: large ? nil : AgendaLayout.fullRow)
            .opacity(ended && !event.isReminder ? 0.45 : 1)  // a reminder past its time isn't done: it stays bright
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            if let onTick { Button("Mark as done", action: onTick) }
            if let onDelete { Button("Delete", action: onDelete) }
        }
    }

    /// Calendar v2: "3:00 – 4:00 PM", plus "· now" while it's running. No "in 2 h 37 min" countdown: the end time
    /// replaces it (your round-5 feedback, 2026-11-25).
    /// An event's colour bar, or for a reminder a ring like Apple's Reminders (same 3 pt slot, so titles line up).
    @ViewBuilder
    private var marker: some View {
        if event.isReminder, let onTick {
            // Click to tick it done, like Apple's Reminders; the hit area is bigger than the ring.
            Button(action: onTick) {
                Circle().strokeBorder(Color(event.color), lineWidth: 1.5).frame(width: 11, height: 11)
                    .frame(width: 22, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: 3)
            .help("Mark as done (Undo for 5 s)")
            .accessibilityLabel("Mark \(event.title) as done")
        } else if event.isReminder {
            Circle().strokeBorder(Color(event.color), lineWidth: 1.5).frame(width: 9, height: 9).frame(width: 3)
        } else {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(event.color)).frame(width: 3, height: 28)
        }
    }

    /// The ring once ticked: filled in the list's colour, with a check.
    private var tickedRing: some View {
        ZStack {
            Circle().fill(Color(event.color)).frame(width: 11, height: 11)
            Image(systemName: "checkmark").font(.system(size: 6.5, weight: .heavy)).foregroundStyle(.black)
        }
        .frame(width: 3)
    }

    private func range(ended: Bool, now: Date) -> String {
        if event.isReminder { return event.isAllDay ? "Reminder" : "Reminder · " + Clock.time(event.start) }
        let range = CalendarRules.timeRange(event.start, event.end)
        guard isToday, isNext, !ended, event.start <= now else { return range }
        return range + " · now"
    }

    private func detail(ended: Bool, now: Date) -> String {
        if ended { return "ended" }
        if !isToday { return "until \(Clock.time(event.end))" }
        if event.start <= now { return "now · until \(Clock.time(event.end))" }
        return CalendarRules.countdown(to: event.start, now: now)
    }
}

/// Calendar v2's list sizes (2026-11-25): every event two lines (title, then its time range), 32 pt, 4 apart.
enum AgendaLayout {
    static let fullRow: CGFloat = 32
    static let gap: CGFloat = 4
    /// The list's height for `rows` events.
    static func height(rows: Int) -> CGFloat {
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * fullRow + CGFloat(rows - 1) * gap
    }
    /// More below: the last 14 pt fade out instead of a row cut in half.
    static var fade: some View {
        VStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
        }
    }
}

/// Calendar v2's list motion, pure so it's tested: the list follows your fingers with growing resistance (it never
/// slides more than 60 pt), fades a little as it goes, and the new day springs in from 50 pt with a small bounce.
enum DayPaging {
    static let reach: CGFloat = 60
    static let entry: CGFloat = 50
    static let kick: CGFloat = 5
    /// Fingers moved `dx` points (right +): where the list sits.
    static func follow(_ dx: Double) -> CGFloat { reach * CGFloat(tanh(dx / 140)) }
    static func opacity(_ slide: CGFloat) -> Double { 1 - min(Double(abs(slide)) / 150, 0.5) }
    /// The new day's landing: a little overshoot, then still.
    static let bounce = Animation.spring(response: 0.36, dampingFraction: 0.62)
    /// A swipe too small to change the day: back to rest without a wobble.
    static let settle = Animation.spring(response: 0.3, dampingFraction: 0.9)
}

/// Calendar v2's 22 pt clock, under the red date (layout B). Dims while the list shows another day.
struct BigClock: View {
    var dimmed = false
    static let size: CGFloat = 22

    var body: some View {
        // Redraws once a minute, only while the tab is on screen. Your menu bar is hidden, so the clock lives here.
        TimelineView(.everyMinute) { context in
            Text(Clock.time(context.date))
                .font(.system(size: Self.size, weight: .semibold).monospacedDigit())
                .foregroundStyle(dimmed ? Color.secondary : Color.primary)
                .lineLimit(1)
                .fixedSize()
        }
        .animation(.easeInOut(duration: 0.2), value: dimmed)
    }
}

/// Calendar v2's day row, on the right under + and ⚙. On today just ‹ › (the red date already says which day: your
/// pick, 2026-11-25, "crowded"); away from today the day's name appears between them in a lit capsule, and a click on
/// it goes back to today.
struct DayStepper: View {
    let calendar: CalendarStore
    /// The arrow's twitch as the day changes (negative: the left one).
    var kick: CGFloat = 0
    /// One day back (-1), forward (+1), or back to today (0).
    var step: (Int) -> Void = { _ in }
    static let nameWidth: CGFloat = 96
    static let width: CGFloat = 28 + 4 + nameWidth + 4 + 28
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            arrow("chevron.left", by: -1, name: "Previous day")
                .offset(x: min(kick, 0))
            TimelineView(.everyMinute) { context in
                let label = CalendarRules.dayLabel(calendar.shownDay, today: context.date)
                let away = calendar.dayOffset != 0
                if away {
                    Button { step(0) } label: {
                        // Droppy's blur-and-roll (your queue, 2026-11-25): the digits roll the way you stepped and
                        // blur as they pass, ~0.35 s; Reduce Motion: a plain fade.
                        Text(label)
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(calendar.dayOffset)))
                            .animation(.snappy(duration: 0.35), value: calendar.dayOffset)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.horizontal, 6)
                            .frame(width: Self.nameWidth, height: 24)
                            .background(Color.primary.opacity(0.18), in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Back to today")
                    .accessibilityLabel("Showing \(CalendarRules.daySpoken(calendar.shownDay, today: context.date)). Back to today")
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                } else {
                    // Nothing to see on today, but VoiceOver still hears which day the list shows.
                    Color.clear.frame(width: 2, height: 24)
                        .accessibilityElement()
                        .accessibilityLabel("Showing \(CalendarRules.daySpoken(calendar.shownDay, today: context.date))")
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: calendar.dayOffset != 0)
            arrow("chevron.right", by: 1, name: "Next day")
                .offset(x: max(kick, 0))
        }
        .frame(height: 26)
    }

    private func arrow(_ symbol: String, by days: Int, name: String) -> some View {
        Button { step(days) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 24)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// Calendar v2's corners in the tab row, level with the tabs: today's red "WED 25 NOV" on the left, + (Quick add)
/// and ⚙ on the right (layout B, your pick 2026-11-25; the clock sits under the date, in the page).
struct CalendarCorners: View {
    /// Clear of the 30 pt rounded corner in Black Pill and Glass (your try, 2026-11-25: at 18 in the time touched it).
    static let leading: CGFloat = 24
    static let trailing: CGFloat = 20
    /// The tab capsule's top and height: the corners share its middle line.
    static let top: CGFloat = 6
    static let rowHeight: CGFloat = 22
    static let dateSize: CGFloat = 11
    let actions: IslandActions
    var showsQuickAdd = false
    var quickAdd: QuickAddStore?

    /// Layout A under a notch (your pick, 2026-12-10): the page shows the date over the clock and + ⚙ beside ‹ ›, so
    /// each half is drawn on its own there.
    enum Part { case both, date, buttons }
    var part = Part.both

    var body: some View {
        switch part {
        case .both:
            HStack(alignment: .center) {
                date
                Spacer(minLength: 0)
                buttons
            }
            .frame(height: Self.rowHeight)
            .padding(.leading, Self.leading)
            .padding(.trailing, Self.trailing)
        case .date: date
        case .buttons: buttons.frame(height: Self.rowHeight)
        }
    }

    private var date: some View {
            TimelineView(.everyMinute) { context in
                Text(CalendarRules.cornerDate(context.date))
                    .font(.system(size: Self.dateSize, weight: .semibold))
                    .contentTransition(.numericText())  // at midnight the day rolls over instead of jumping
                    .animation(.snappy(duration: 0.35), value: CalendarRules.cornerDate(context.date))
                    .foregroundStyle(Color.red)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel(Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide)))
            }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            if showsQuickAdd, quickAdd?.isOpen != true {
                cornerButton("plus", size: 13, name: "Add a reminder or an event", action: actions.quickAdd)
            }
            cornerButton("gearshape.fill", size: 12, name: "Settings", action: actions.openSettings)
        }
    }

    private func cornerButton(_ symbol: String, size: CGFloat, name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: Self.rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// The Music tab with nothing playing.
/// The Now Playing helper keeps stopping (it restarts itself, waiting longer each time, up to a minute): say so, and
/// offer Retry, instead of a quiet "Nothing playing" (PRD F2: helper unavailable → message + Retry).
struct NowPlayingUnavailableView: View {
    let reason: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Brim can't see what's playing")
                .font(.system(size: 13, weight: .semibold))
            Text(reason)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Button("Retry", action: retry)
                .controlSize(.small)
                .padding(.top, 2)
        }
        .padding(.horizontal, 28)
    }
}

/// With nothing playing, the Sound button keeps each app's level one click away (your 1.0 list, 2026-12-14: the
/// per-app sliders went away once nothing played). It opens the same Sound page as the player's output button.
struct MusicEmptyView: View {
    @Environment(AudioOutputsStore.self) private var outputs: AudioOutputsStore?
    @State private var showingSound = false

    var body: some View {
        ZStack {
            if showingSound, let outputs, let apps = outputs.apps {
                SoundPage(outputs: outputs, apps: apps) { showingSound = false }
                    .padding(16)
                    .transition(.opacity)
            } else if showingSound, let outputs {
                OutputList(store: outputs) { showingSound = false }
                    .padding(16)
                    .transition(.opacity)
            } else {
                empty.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showingSound)
    }

    private var empty: some View {
        VStack(spacing: 4) {
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("Nothing playing")
                .font(.system(size: 13, weight: .semibold))
            Text("Play something in Spotify, Music or your browser.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if outputs != nil {
                Button { showingSound = true } label: {
                    Label("Sound", systemImage: "speaker.wave.2")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .padding(.top, 7)
                .accessibilityLabel("Sound: each app's level and the output")
            }
        }
    }
}
