import AppKit
import SwiftUI
import BrimCore

/// Quick add's form in the island's Calendar tab (v2: inside the island; v3, your mockups 2026-11-23: a month grid
/// for the day, scroll wheels for the time, Starts / Ends for events). Its height follows `store.formHeight`.
/// v5 (your mockups, 2026-12-11): the box first; under it the examples (first uses) or one row that says what will be
/// saved: kind · day · time · list, each a button; then why it's that kind, and "Add reminder ↩".
struct QuickAddForm: View {
    @Bindable var store: QuickAddStore
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {  // 6 (was 8): typing fits the tab's one height, 2026-11-24
            if store.editing != nil { pickerHeader }
            HStack(spacing: 6) {
                TextField("What do you want to remember?", text: $store.text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                    .focused($focused)
                    .disabled(store.phase == .saving)
                    .onSubmit {
                        if store.completeMention() { focused = true } else { Task { await store.submit() } }
                    }
                    // Tab switches Event ↔ Reminder (with words typed; an empty box lets Tab move on as usual).
                    .onKeyPress(.tab) {
                        guard !store.text.isEmpty, store.editing == nil else { return .ignored }
                        store.toggleKind()
                        return .handled
                    }
                    .accessibilityLabel("Quick add")
                    .accessibilityHint("Type what and when, like call mom 5pm. Tab switches reminder or event. Return adds.")
                if store.editing == nil {
                    Button(action: store.close) {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Close (Esc)")
                    .accessibilityLabel("Close")
                }
            }
            switch store.editing {
            case nil where store.mentionNeedsAccess || store.listNeedsAccess: allowRow
            case nil where !store.mentionMatches.isEmpty: mentionRow
            case nil where store.choosingList: listRow
            case nil where store.showsExamples: examplesRow
            case nil: previewRow
            case .date?: DayPicker(store: store)
            case .start?, .end?: TimePicker(store: store)
            }
            footer
        }
        // Its own height, measured: the island grows to fit it, so nothing (Done) is ever cut off.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { store.measuredHeight = $0.rounded(.up) }
        .animation(.snappy(duration: 0.25), value: store.editing)
        .animation(.snappy(duration: 0.2), value: store.kind)
        .onKeyPress(.escape) {
            store.escape()
            return .handled
        }
        .task {
            // The island takes the keyboard as the form appears: focus once it's the key window.
            try? await Task.sleep(for: .milliseconds(80))
            focused = true
        }
        .onChange(of: store.phase) { _, phase in if phase != .saving { focused = true } }
    }

    /// A picker open: what it picks on the left; No date / All day and Done top right, like a Mac sheet. Esc too.
    private var pickerHeader: some View {
        HStack(spacing: 8) {
            Text(store.editing == .date ? "Pick a day" : "Pick a time")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if store.editing == .date, store.kind == .reminder {
                Button(action: store.pickNoDate) { Chip(text: "No date", on: store.dayLabel == "No date") }
                    .buttonStyle(.plain)
            }
            if store.editing == .start || store.editing == .end {
                Button(store.kind == .event ? "All day" : "No time", action: store.removeTime)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            DoneButton(store: store)
        }
    }

    /// What Return will save, in one row; each part is a button (kind: switch; day, time: pickers; list: your lists).
    private var previewRow: some View {
        ViewThatFits(in: .horizontal) {
            previewChips(listName: true)
            previewChips(listName: false)
        }
        .disabled(store.phase != .typing)
        .accessibilityElement(children: .contain)
    }

    private func previewChips(listName: Bool) -> some View {
        HStack(spacing: 5) {
            KindChip(kind: store.kind, action: store.toggleKind)
                .disabled(store.text.isEmpty)
            Button(action: store.openDate) { Chip(text: store.dayLabel) }
                .buttonStyle(.plain)
                .help("Pick a day")
                .accessibilityLabel("Day: \(store.dayLabel)")
            Button { store.openTime(.start) } label: { Chip(text: store.shortTimeLabel) }
                .buttonStyle(.plain)
                .help("Pick a time")
                .accessibilityLabel("Time: \(store.shortTimeLabel)")
            Button(action: store.openList) {
                Chip(text: listName ? store.destinationLabel : nil,
                     symbol: store.kind == .event ? "calendar" : "list.bullet", on: store.choosingList)
            }
            .buttonStyle(.plain)
            .help("Save into \(store.destinationLabel): click for your others")
            .accessibilityLabel("List: \(store.destinationLabel)")
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// The empty box, your first few times: tap one to see what Brim understands.
    private var examplesRow: some View {
        HStack(spacing: 6) {
            Text("Try").font(.system(size: 11)).foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                examples(QuickAddStore.examples)
                examples(Array(QuickAddStore.examples.prefix(2)))
            }
            Spacer(minLength: 0)
        }
    }

    private func examples(_ lines: [String]) -> some View {
        HStack(spacing: 5) {
            ForEach(lines, id: \.self) { line in
                Button { store.useExample(line); focused = true } label: {
                    Text(line).font(.system(size: 11.5)).lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// The list chip clicked: your lists (reminders) or calendars (events), in the chips' place.
    private var listRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(store.listChoices, id: \.self) { name in
                    Button { store.pickList(name); focused = true } label: {
                        Chip(text: name, symbol: store.kind == .event ? "calendar" : "list.bullet",
                             on: name == store.destinationLabel)
                    }
                    .buttonStyle(.plain)
                    .help("Save into \(name)")
                }
            }
        }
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

    /// "@" typed, or the list chip clicked, but Brim can't see your lists yet: one row to ask macOS.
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
            if store.isAdded {
                Button(action: store.openAdded) {
                    Text(store.preview)
                        .font(.system(size: 11))
                        .foregroundStyle(previewColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .buttonStyle(.plain)
                .help("Open it")
            } else {
                ViewThatFits(in: .horizontal) {
                    Text(store.preview).lineLimit(1).fixedSize()
                    Text(store.previewShort).lineLimit(1).truncationMode(.tail)
                }
                .font(.system(size: 11))
                .foregroundStyle(previewColor)
            }
            Spacer(minLength: 4)
            if store.isAdded {
                Button("Undo") { Task { await store.undo() } }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
            } else if store.editing != nil {
                EmptyView()  // Done sits at the pickers' top right
            } else {
                Button { Task { await store.submit() } } label: {
                    Text(store.addLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 3)
                        .background(Capsule().fill(store.draft == nil ? Color.white.opacity(0.4) : .white))
                        .fixedSize()
                }
                .buttonStyle(.plain)
                .disabled(store.draft == nil)
            }
        }
        .frame(height: 22)  // the same with Add or Undo, so the island doesn't move after an add
        .accessibilityElement(children: .contain)
    }

    private var previewColor: Color {
        switch store.phase {
        case .added: .green
        case .failed: .orange
        default: .secondary
        }
    }
}

/// Reminder (a ring, like Reminders' checkbox) or Event (a blue bar, like a Calendar block). Click, or Tab, to switch.
private struct KindChip: View {
    let kind: QuickAddKind
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if kind == .event {
                    Capsule().fill(Self.blue).frame(width: 3.5, height: 12)
                } else {
                    Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1.3).frame(width: 10, height: 10)
                }
                Text(kind.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(kind == .event ? Self.blueText : Color.primary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(kind == .event ? Self.blueFill : Color.white.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Switch to \(kind == .event ? "reminder" : "event") (Tab)")
        .accessibilityLabel(kind.title)
        .accessibilityHint("Switches to \(kind == .event ? "reminder" : "event")")
    }

    static let blue = Color(red: 0.24, green: 0.55, blue: 1.0)
    static let blueText = Color(red: 0.56, green: 0.75, blue: 1.0)
    static let blueFill = Color(red: 0.08, green: 0.14, blue: 0.23)
}

private struct Chip: View {
    let text: String?
    var symbol: String?
    var on = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            if let text { Text(text).font(.system(size: 12)).lineLimit(1) }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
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
