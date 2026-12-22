import SwiftUI
import BrimCore

/// The Sound page (2026-12-11, board 2 of the prototype): each app playing, at its own level, then where the sound
/// goes. Opens from the output button in the Music tab, in the player's place, like the output list did.
struct SoundPage: View {
    let outputs: AudioOutputsStore
    let apps: AppVolumesStore
    var onDone: () -> Void

    @Environment(\.offscreenRender) private var offscreenRender
    private var playing: [AppVolumesStore.Row] { apps.rows.filter(\.playing) }
    private var quiet: [AppVolumesStore.Row] { apps.rows.filter { !$0.playing } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Sound").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            if let id = apps.asking {
                AskLine(name: apps.rows.first { $0.bundleID == id }?.name ?? "this app", allow: apps.allow,
                        dismiss: apps.dismissAsk)
            } else if let note = apps.note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Pictures for checks can't draw a scroll view's content: the list alone there.
            if offscreenRender { list } else { ScrollView(.vertical, showsIndicators: false) { list } }
        }
        .onAppear { apps.refresh(rereadPlayers: true) }
    }

    private var list: some View {
                VStack(alignment: .leading, spacing: 4) {
                    if apps.rows.isEmpty {
                        Text("No app is playing sound.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(height: 26)
                    }
                    if !playing.isEmpty { header("Playing now") }
                    ForEach(playing) { AppLevelRow(row: $0, apps: apps) }
                    if !quiet.isEmpty { header("Not playing · kept at your level") }
                    ForEach(quiet) { AppLevelRow(row: $0, apps: apps) }
                    header("Output")
                    VStack(spacing: 2) {
                        ForEach(outputs.outputs) { output in
                            outputRow(output)
                        }
                    }
                }
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }

    /// Picking an output keeps the page open (your levels are right here too).
    private func outputRow(_ output: AudioOutput) -> some View {
        OutputList(store: outputs, onDone: {}).row(output)
    }
}

/// "To turn Dia down, Brim needs to hear app sound." One line, then macOS's own question.
private struct AskLine: View {
    let name: String
    let allow: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("To turn \(name) down, Brim needs to hear app sound. Nothing is recorded.")
                .font(.system(size: 11))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Not now", action: dismiss)
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button("Allow", action: allow)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Color.white, in: Capsule())
        }
        .padding(8)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// One app: its icon (click: mute) and a wide bar like Control Center's, name inside, level on the right.
private struct AppLevelRow: View {
    let row: AppVolumesStore.Row
    let apps: AppVolumesStore
    static let height: CGFloat = 26

    var body: some View {
        HStack(spacing: 8) {
            Button { apps.toggleMute(row.bundleID) } label: {
                ZStack(alignment: .bottomTrailing) {
                    if let icon = apps.icon(of: row.bundleID) {
                        Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                    } else {
                        RoundedRectangle(cornerRadius: 5).fill(.secondary).frame(width: 22, height: 22)
                    }
                    if row.muted {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: 8, weight: .bold))
                            .padding(2)
                            .background(Color.black, in: Circle())
                    }
                }
                .opacity(row.muted ? 0.5 : 1)
                .frame(width: 26, height: Self.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(row.muted ? "Unmute \(row.name)" : "Mute \(row.name)")
            .accessibilityLabel(row.muted ? "Unmute \(row.name)" : "Mute \(row.name)")

            AppLevelBar(name: row.name, level: row.muted ? 0 : row.level, label: row.muted ? "Muted" : "\(Int((row.level * 100).rounded()))%") {
                apps.setLevel($0, for: row.bundleID)
            }
        }
        .opacity(row.playing ? 1 : 0.6)
    }
}

/// A capsule that fills from the left. Press anywhere to jump there, drag to follow. The name and level are drawn
/// once in white with "difference", so they read black over the fill and white beside it.
private struct AppLevelBar: View {
    let name: String
    let level: Double
    let label: String
    let changed: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(Color.white.opacity(0.92))
                    .frame(width: max(AppLevelRow.height, proxy.size.width * level))
                    .opacity(level > 0 ? 1 : 0)
                HStack {
                    Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(label).font(.system(size: 11, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .blendMode(.difference)
            }
            .compositingGroup()
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                changed(Double(drag.location.x / max(proxy.size.width, 1)))
            })
        }
        .frame(height: AppLevelRow.height)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(label)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: changed(min(level + 0.1, 1))
            case .decrement: changed(max(level - 0.1, 0))
            @unknown default: break
            }
        }
    }
}
