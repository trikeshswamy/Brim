import SwiftUI
import BrimCore

/// The Focus card (2026-11-23; your pick C · Quick, numbers for energy, 2026-10-06): what you got
/// done, your energy 1–5 and, if you like, what you learned. It's drawn inside the island's Timers tab, in the ruler's
/// place, and the island holds the keyboard while you type in it. Save or Discard: it never closes by itself.
/// With the keyboard: type what you did, Return, a number 1–5, Return.
public struct FocusCardView: View {
    let store: FocusCardStore
    @FocusState private var focus: Field?

    private enum Field: Hashable { case output, energy, learned }

    public init(store: FocusCardStore) {
        self.store = store
    }

    public var body: some View {
        if let pending = store.current {
            popup(pending.session)
                .id(pending.id)  // each session gets a fresh popup
        }
    }

    private func popup(_ session: FocusSession) -> some View {
        @Bindable var store = store
        return VStack(alignment: .leading, spacing: 6) {  // 6 (was 10): fits the tab's one height with Learned open
            HStack(spacing: 6) {
                Text(Self.summary(of: session)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 6)
                if store.waiting.count > 1 {
                    Text("1 of \(store.waiting.count)")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(Color.primary.opacity(0.12), in: Capsule())
                }
            }
            field($store.answers.output, prompt: "What did you get done?", height: 30, size: 14, as: .output)
                .onSubmit(outputDone)
            HStack(spacing: 8) {
                energy
                Text("energy").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
            }
            // Learned sits under energy (your pick, 2026-11-23), inside the tab's one height: the button becomes the
            // field in its place, so the island never grows for it.
            if store.learnedOpen {
                field($store.answers.learned, prompt: "Learned", height: 28, size: 13, as: .learned)
                    .onSubmit(store.save)
            } else {
                Button {
                    store.learnedOpen = true
                    focus = .learned
                } label: {
                    Text("+ Learned").font(.system(size: 12, weight: .medium)).foregroundStyle(Self.orange)
                        .frame(height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 12) {
                Spacer()
                Button(action: store.discard) {
                    Text("Discard").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                Button(action: store.save) {
                    Text("Save")
                        .font(.system(size: 12, weight: .semibold))
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background(Self.orange, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(!store.answers.isComplete)
                .opacity(store.answers.isComplete ? 1 : 0.4)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 18, bottom: 10, trailing: 18))
        .defaultFocus($focus, .output)  // whenever the window takes the keyboard
        .task(id: store.hasKeyboard) {
            // In the island: the island becomes the key window a moment after the card gets the keyboard.
            guard store.hasKeyboard, focus == nil else { return }
            try? await Task.sleep(for: .milliseconds(80))
            focus = .output
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What you got done this Focus session")
    }

    /// Energy 1–5 as numbers (your pick: the log says "energy 4"). Click one, or press 1–5 after Return.
    private var energy: some View {
        HStack(spacing: 5) {
            ForEach(1...5, id: \.self) { value in
                Button { store.answers.energy = value } label: {
                    Text("\(value)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .frame(width: 22, height: 22)
                        .background(value == store.answers.energy ? Self.orange : Color.primary.opacity(0.10), in: Circle())
                        .foregroundStyle(value == store.answers.energy ? Color.white : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Energy \(value)")
            }
        }
        .padding(2)
        .overlay {
            if focus == .energy { Capsule().stroke(Color.accentColor, lineWidth: 1.5) }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focus, equals: .energy)
        .onKeyPress(characters: .decimalDigits) { press in
            guard let value = Int(press.characters), (1...5).contains(value) else { return .ignored }
            store.answers.energy = value
            return .handled
        }
        .onKeyPress(.return) {
            store.save()
            return .handled
        }
    }

    /// A one-line field; outlined while it has the cursor, so you see where your typing goes.
    private func field(_ text: Binding<String>, prompt: String, height: CGFloat, size: CGFloat, as name: Field) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return TextField("", text: text, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .font(.system(size: size))
            .padding(.horizontal, 9)
            .frame(height: height)
            .background(Color.primary.opacity(0.09), in: shape)
            .overlay { if focus == name { shape.stroke(Color.accentColor, lineWidth: 2) } }
            .focused($focus, equals: name)
    }

    /// Return after what you did: Save if Energy is picked, else on to Energy.
    private func outputDone() {
        if store.answers.isComplete {
            store.save()
        } else if store.answers.energy == nil {
            focus = .energy
        }
    }

    /// "C · 25 min · done · 12:31", or "Security+ · 18 of 45 min · stopped · 14:02".
    static func summary(of session: FocusSession) -> String {
        let focused = Int((session.focused / 60).rounded())
        let how = session.finished ? "\(focused) min · done"
            : "\(focused) of \(Int((session.planned / 60).rounded())) min · stopped"
        return "\(session.label ?? "Focus") · \(how) · \(Clock.time(session.start))"
    }

    static let orange = Color.orange
}

/// The popup's window background: glass like the island, or black.

