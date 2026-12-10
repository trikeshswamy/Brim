import AppKit
import SwiftUI
import BrimCore

/// Quick add's form in the island's Calendar tab (v2: inside the island; v3, your mockups 2026-11-23: a month grid
/// for the day, scroll wheels for the time, Starts / Ends for events). Its height follows `store.formHeight`.
struct QuickAddForm: View {
    @Bindable var store: QuickAddStore
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {  // 6 (was 8): typing fits the tab's one height, 2026-11-24
            HStack(spacing: 4) {
                ForEach(QuickAddKind.allCases, id: \.self) { kind in
                    Button { store.kind = kind } label: {
                        Text(kind.title)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(store.kind == kind ? Color.white.opacity(0.16) : .clear))
                            .foregroundStyle(store.kind == kind ? .primary : .secondary)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.kind == kind ? .isSelected : [])
                }
                Spacer()
                // A picker open: No date (reminders) and Done take ✕'s place, top right like a Mac sheet, so the
                // rows under them fit the 360 pt island (2026-11-23). Esc still steps back.
                if store.editing != nil {
                    if store.editing == .date, store.kind == .reminder {
                        Button(action: store.pickNoDate) { Chip(text: "No date", on: store.dayLabel == "No date") }
                            .buttonStyle(.plain)
                    }
                    DoneButton(store: store)
                } else {
                    Button(action: store.close) {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Close (Esc)")
                    .accessibilityLabel("Close")
                }
            }
            TextField("call mom 5pm", text: $store.text)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                .focused($focused)
                .disabled(store.phase == .saving)
                .onSubmit {
                    if store.completeMention() { focused = true } else { Task { await store.submit() } }
                }
            switch store.editing {
            case nil where store.mentionNeedsAccess: allowRow
            case nil where !store.mentionMatches.isEmpty: mentionRow
            case nil: chips
            case .date?: DayPicker(store: store)
            case .start?, .end?: TimePicker(store: store)
            }
            footer
        }
        // Its own height, measured: the island grows to fit it, so nothing (Done) is ever cut off.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { store.measuredHeight = $0.rounded(.up) }
        .animation(.snappy(duration: 0.25), value: store.editing)
        .onKeyPress(.escape) {
            if store.editing != nil { store.doneEditing() } else { store.close() }
            return .handled
        }
        .task {
            // The island takes the keyboard as the form appears: focus once it's the key window.
            try? await Task.sleep(for: .milliseconds(80))
            focused = true
        }
        .onChange(of: store.phase) { _, phase in if phase == .typing { focused = true } }
    }

    private var chips: some View {
        HStack(spacing: 6) {
            Button(action: store.openDate) { Chip(text: store.dayLabel, symbol: "calendar") }
                .buttonStyle(.plain)
                .help("Pick a day")
            if let time = store.timeLabel {
                Button { store.openTime(.start) } label: { Chip(text: time, symbol: "clock") }
                    .buttonStyle(.plain)
                    .help("Pick a time")
                Button(store.kind == .event ? "All day" : "No time", action: store.removeTime)
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Button { store.openTime(.start) } label: { Chip(text: "Add time", symbol: "clock") }
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        // Always on (polish, 2026-11-26: at half strength before you typed, they looked broken): pick the day or
        // time first, then type.
        .disabled(store.phase != .typing)
    }

    /// "@" typed: your calendars or lists in the chips' place (same height, so the island doesn't grow). Click one,
    /// or Return for the first.
    private var mentionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(store.mentionMatches.enumerated()), id: \.element) { index, name in
                    Button { store.pickMention(name); focused = true } label: {
                        Chip(text: name, symbol: store.kind == .event ? "calendar" : "list.bullet", on: index == 0)
                    }
                    .buttonStyle(.plain)
                    .help(index == 0 ? "Save into \(name) (Return)" : "Save into \(name)")
                }
            }
        }
        .scrollClipDisabled(false)
    }

    /// "@" typed but Brim can't see your lists yet: one row to ask macOS.
    private var allowRow: some View {
        HStack(spacing: 6) {
            Button { Task { await store.allowDestinations() } } label: {
                Chip(text: store.kind == .event ? "Allow Calendars to pick one" : "Allow Reminders to pick a list",
                     symbol: "lock.open", on: true)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(store.preview)
                .font(.system(size: 11))
                .foregroundStyle(previewColor)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if case .added = store.phase {
                Button("Undo") { Task { await store.undo() } }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
            } else if store.editing != nil {
                EmptyView()  // Done sits at the pickers' top right
            } else {
                Button { Task { await store.submit() } } label: {
                    Text("Add")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 3)
                        .background(Capsule().fill(store.draft == nil ? Color.white.opacity(0.4) : .white))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var previewColor: Color {
        switch store.phase {
        case .added: .green
        case .failed: .orange
        default: .secondary
        }
    }
}

private struct Chip: View {
    let text: String
    var symbol: String?
    var on = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            Text(text).font(.system(size: 12)).lineLimit(1)
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(on ? 0.22 : 0.08)))
        .contentShape(Capsule())
    }
}

/// The picker's Done: top right, where the island can never cut it off. Esc does the same.
private struct DoneButton: View {
    let store: QuickAddStore
    var body: some View {
        Button("Done", action: store.doneEditing)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .keyboardShortcut(.defaultAction)
    }
}

/// The quick days, then the month grid (fix 2026-11-23: fixed 26 pt columns, centred; today a ring, the picked day a
/// white circle; only this month's days, in the rows it needs). Past days are dimmed and can't be picked.
private struct DayPicker: View {
    let store: QuickAddStore

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                ForEach(store.quickDays, id: \.day) { quick in
                    Button { store.pick(day: quick.day) } label: { Chip(text: quick.label, on: store.isPicked(quick.day)) }
                        .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Button { store.moveMonth(by: -1) } label: { Image(systemName: "chevron.left").frame(width: 24, height: 18) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(store.monthTitle).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { store.moveMonth(by: 1) } label: { Image(systemName: "chevron.right").frame(width: 24, height: 18) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next month")
            }
            .font(.system(size: 11, weight: .semibold))
            .frame(width: 7 * 26 + 6 * 6)
            let columns = Array(repeating: GridItem(.fixed(26), spacing: 6), count: 7)
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(Array(store.weekdayInitials.enumerated()), id: \.offset) { _, initial in
                    Text(initial).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).frame(height: 14)
                }
                ForEach(Array(store.monthCells.enumerated()), id: \.offset) { _, cell in
                    if let day = cell {
                        let picked = store.isPicked(day)
                        let past = store.isPast(day)
                        Button { store.pick(day: day) } label: {
                            Text(day.formatted(.dateTime.day()))
                                .font(.system(size: 12, weight: picked ? .semibold : .regular).monospacedDigit())
                                .foregroundStyle(picked ? Color.black : past ? Color.secondary.opacity(0.45) : Color.primary)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(picked ? Color.white : .clear))
                                .overlay { if store.isToday(day) && !picked { Circle().stroke(Color.white.opacity(0.7), lineWidth: 1) } }
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(past)
                    } else {
                        Color.clear.frame(width: 24, height: 24)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Starts / Ends (events), Done, then the wheels: hour and minute loop forever (12 ↔ 1, 59 ↔ 00), AM/PM; in 24-hour,
/// 0–23 and no AM/PM (Settings → General → Clock). Scroll them, or click a number; a soft tick on each step.
private struct TimePicker: View {
    let store: QuickAddStore

    var body: some View {
        let editor = store.editing ?? .start
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                if store.kind == .event {
                    ForEach([QuickAddStore.Editor.start, .end], id: \.self) { which in
                        Button { store.openTime(which) } label: { Chip(text: store.label(for: which), on: editor == which) }
                            .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 0)
            }
            let time = store.wheel(for: editor)
            HStack(spacing: 18) {
                if Clock.uses24Hour() {
                    Wheel(items: Array(0..<24), selection: time.minutes / 60, loops: true, label: { String(format: "%02d", $0) }) { hour, _, _ in
                        store.setWheel(WheelTime(minutes: hour * 60 + time.minute), for: editor)
                    }
                } else {
                    // Past 11 ↔ 12 the AM/PM wheel turns with it, like iOS.
                    Wheel(items: Array(1...12), selection: time.hour, loops: true, label: { "\($0)" }) { hour, from, to in
                        let flips = WheelTime.halfDayTurns(fromRow: from, toRow: to) % 2 == 1
                        store.setWheel(WheelTime(hour: hour, minute: time.minute, pm: flips ? !time.pm : time.pm), for: editor)
                    }
                }
                Wheel(items: Array(0..<60), selection: time.minute, loops: true, label: { String(format: "%02d", $0) }) { minute, _, _ in
                    store.setWheel(WheelTime(hour: time.hour, minute: minute, pm: time.pm), for: editor)
                }
                if !Clock.uses24Hour() {
                    Wheel(items: [false, true], selection: time.pm, loops: false, label: { $0 ? "PM" : "AM" }) { pm, _, _ in
                        store.setWheel(WheelTime(hour: time.hour, minute: time.minute, pm: pm), for: editor)
                    }
                }
            }
            .id(editor)  // Starts ↔ Ends: fresh wheels on the other time
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .background {
                // The middle row: what's picked.
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.08)).frame(height: 22)
            }
        }
    }
}

/// One scrolling column that snaps to a row; the middle row is the value. `loops`: the items repeat far enough both
/// ways that you never reach an end, and Brim quietly re-centres when you get near one.
private struct Wheel<Item: Hashable>: View {
    let items: [Item]
    let selection: Item
    let loops: Bool
    let label: (Item) -> String
    /// The picked item, and the rows it scrolled from and to (the hour wheel counts its 11 ↔ 12 passes from them).
    let onPick: (Item, _ fromRow: Int, _ toRow: Int) -> Void
    @State private var centred: Int?

    private static var row: CGFloat { 22 }
    private static var visibleRows: CGFloat { 5 }
    private static var copies: Int { 41 }
    private var total: Int { loops ? items.count * Self.copies : items.count }
    private var middle: Int { loops ? items.count * (Self.copies / 2) : 0 }

    private func home(_ item: Item) -> Int { middle + (items.firstIndex(of: item) ?? 0) }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(0..<total, id: \.self) { index in
                    let item = items[index % items.count]
                    Text(label(item))
                        .font(.system(size: item == selection ? 15 : 13, weight: item == selection ? .semibold : .regular)
                            .monospacedDigit())
                        .foregroundStyle(item == selection ? Color.primary : Color.secondary)
                        .frame(width: 40, height: Self.row)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.snappy) { centred = index } }
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.vertical, Self.row * (Self.visibleRows - 1) / 2, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $centred, anchor: .center)
        .frame(width: 40, height: Self.row * Self.visibleRows)
        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
        .onAppear { centred = home(selection) }
        .onChange(of: centred) { old, index in
            guard let index else { return }
            let item = items[index % items.count]
            // The quiet re-centre below lands on the same item, so it never counts as a scroll.
            if item != selection {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onPick(item, old ?? home(selection), index)
            }
            // Near an end of the repeats: jump back to the middle copy, same value, no animation (you don't see it).
            if loops, index < items.count * 3 || index > total - items.count * 3 {
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { centred = middle + index % items.count }
            }
        }
        .onChange(of: selection) { _, item in
            if let centred, items[centred % items.count] == item { return }
            centred = home(item)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(label(selection))
        .accessibilityAdjustableAction { direction in
            guard let index = items.firstIndex(of: selection) else { return }
            let step = direction == .increment ? 1 : -1
            let next = (index + step + items.count) % items.count
            if loops || items.indices.contains(index + step) { onPick(items[next], middle + index, middle + index + step) }
        }
    }
}
