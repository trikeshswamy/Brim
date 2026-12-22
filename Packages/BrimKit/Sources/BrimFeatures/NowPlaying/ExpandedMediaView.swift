import SwiftUI
import BrimCore

/// Wireframe "Expanded, music playing": art + title (or lyrics) + source app, progress, controls. 420 × 170 pt.
struct ExpandedMediaView: View {
    let store: NowPlayingStore
    let lyrics: LyricsStore
    let modes: PlayerModesStore
    let settings: IslandSettings
    /// Clicking the artwork opens the full-screen player (PRD F6).
    var openFullScreen: () -> Void = {}

    private var showsLyrics: Bool { settings.lyricsEnabled && settings.lyricsModeOn }
    /// The output list shows in place of the player (C1), like the iPhone's Control Center page.
    @State private var showingOutputs = false
    /// The swipe on the controls, while your fingers move and as it lands (SidePaging).
    @State private var paging = SidePager()
    /// The song row while a swipe moves it between players, then its landing (like the Calendar's days).
    @State private var playerSlide: CGFloat = 0
    @Environment(AudioOutputsStore.self) private var outputs: AudioOutputsStore?
    @Environment(TipsStore.self) private var tips: TipsStore?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandUnderNotch) private var underNotch
    /// The site's recordings only (nil in Brim): a scripted swipe and Sound page, through the same code as yours.
    @Environment(\.mediaScript) private var script

    var body: some View {
        ZStack {
            if showingOutputs, let outputs, let apps = outputs.apps {
                SoundPage(outputs: outputs, apps: apps) { showingOutputs = false }
                    .padding(16)
                    .transition(.opacity)
            } else if showingOutputs, let outputs {
                OutputList(store: outputs) { showingOutputs = false }
                    .padding(16)
                    .transition(.opacity)
            } else {
                player.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showingOutputs)
        .animation(.easeInOut(duration: 0.2), value: lyrics.syncing)
        // The island closing, or lyrics turned off, finishes the timing fix (each step is already saved).
        .onDisappear { lyrics.endSync(in: .island) }
        .onChange(of: showsLyrics) { _, shown in if !shown { lyrics.endSync(in: .island) } }
        .onChange(of: script?.swipe) { _, swipe in
            guard let swipe else { return }
            if swipe.ended { swipeEnded(swipe.dx, speed: swipe.speed) } else { swipeChanged(swipe.dx) }
        }
        .onChange(of: script?.soundOpen) { _, open in if let open { showingOutputs = open } }
    }

    private var player: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    tips?.learned(.cover)  // you found it yourself: that tip never shows
                    openFullScreen()
                } label: {
                    ExpandingArtwork(image: store.artwork)
                }
                .buttonStyle(.plain)
                .help("Full-screen player")
                .accessibilityLabel("Open the full-screen player")
                // Only the quote button switches title ↔ lyrics. A lyric line jumps to itself when clicked,
                // like the full-screen player (the whole area used to switch modes: your P-3 test found it).
                textArea
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    if settings.lyricsEnabled {
                        LyricsButton(isOn: settings.lyricsModeOn) {
                            settings.lyricsModeOn.toggle()
                            Usage.note(settings.lyricsModeOn ? "lyrics.mode.on" : "lyrics.mode.off")
                        }
                    }
                    if let icon = store.sourceIcon {
                        // Click → the app comes forward (your request; both checks passed 2026-09-30).
                        // 24 pt frame: the icon's own artwork fills about 20 pt of it, level with the 26 pt button.
                        Button(action: store.openSourceApp) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(store.sourceName.map { "Open \($0)" } ?? "Open the app")
                        .accessibilityLabel(store.sourceName.map { "Open \($0)" } ?? "Open the app")
                    }
                }
            }
            .offset(x: playerSlide)
            .opacity(DayPaging.opacity(playerSlide))
            // The other players: a bar at the island's edge on each side that has one (your pick, 2026-12-10, C).
            // Outside the offset, so the bars stay put while the song moves, and stretch as you swipe towards them.
            .overlay {
                HStack(spacing: 0) {
                    edge(-1)
                    Spacer(minLength: 0)
                    edge(1)
                }
                .padding(.horizontal, -14)  // out to the island's edge, through the player's padding
            }
            // Two fingers sideways on the song: the other player (your pick, 2026-11-26, Option A). Only this row: a
            // swipe on the controls still switches the buttons beside them, so each place keeps one meaning.
            .onSidewaysPaging(changed: swipeChanged, ended: swipeEnded)

            if let item = store.item {
                ProgressRow(item: item, onSeek: store.seek(to:))
            }

            if lyrics.syncing == .island, showsLyrics {
                // Fixing the lyrics' timing: the bar takes the controls' place for a moment (the island keeps its size).
                LyricsSyncBar(lyrics: lyrics)
                    .transition(.opacity)
            } else if store.opensAppToPlay {
                OpenToPlayButton(name: store.sourceName ?? "the app", playing: store.isPlaying, action: store.openSourceApp)
            } else {
            TransportRow(store: store, modes: modes, sideButtons: settings.sideButtons, pagePosition: paging.position,
                         onOutput: { showingOutputs = true })
                .onSidewaysPaging(changed: { paging.follow($0, on: settings.sideButtons) },
                                  ended: { dx, speed in
                                      paging.land(dx, speed: speed, settings: settings, reduceMotion: reduceMotion) {
                                          Usage.note("sides.swipe")
                                          tips?.learned(.swipe)
                                      }
                                  })
                .overlay(alignment: .bottom) {
                    // In the bottom padding, under the row: which pair shows, and a click to switch (the click path
                    // every gesture needs, docs/05-interaction-model.md).
                    SidePageDots(selected: settings.sideButtons, position: paging.position) { switchSides(to: $0) }
                        .offset(y: 12)
                }
            }
        }
        .padding(14)  // 14 (was 16): fits the tab's one height, 2026-11-24
        .padding(.top, underNotch ? IslandMetrics.notchPageTop - 14 : 0)  // under a notch: 8 pt under the camera row
    }

    /// The bar for the player one step to `side` (-1 left, +1 right), or nothing at an end.
    @ViewBuilder private func edge(_ side: Int) -> some View {
        if let choice = store.neighbour(side) {
            PlayerEdge(side: side, name: store.appName(of: choice) ?? "the other player",
                       playing: store.playingChoices.contains(choice), tone: store.appTone(of: choice).map(Color.init),
                       pull: pull(towards: side)) {
                showPlayer(choice)
            }
        } else {
            Color.clear.frame(width: PlayerEdge.width, height: 1)
        }
    }

    /// Your fingers moving sideways on the song: it follows them.
    private func swipeChanged(_ dx: Double) {
        guard store.choices.count > 1, !reduceMotion else { return }
        let step = dx < 0 ? 1 : -1
        let hasNext = store.choices.firstIndex(of: store.source).map { store.choices.indices.contains($0 + step) } ?? false
        playerSlide = DayPaging.follow(dx) * (hasNext ? 1 : 0.3)  // at an end it only gives a little
    }

    /// Your fingers lifting: far or fast enough, the next player; otherwise the song springs back.
    private func swipeEnded(_ dx: Double, speed: Double) {
        let step = CalendarRules.daySwipe(dx: dx, speed: speed)
        guard step != 0, let target = store.choices.firstIndex(of: store.source).map({ $0 + step }),
              store.choices.indices.contains(target) else {
            withAnimation(DayPaging.settle) { playerSlide = 0 }
            return
        }
        showPlayer(store.choices[target], haptic: true, speed: speed)
    }

    /// How far a swipe has gone towards `side`, 0…1. Fingers moving left (the song going left) reach for the right.
    private func pull(towards side: Int) -> CGFloat {
        guard playerSlide != 0, side == (playerSlide < 0 ? 1 : -1) else { return 0 }
        return min(abs(playerSlide) / DayPaging.reach, 1)
    }

    /// Shows another player: its song comes in from the side it's on and settles with the Calendar's small bounce.
    private func showPlayer(_ choice: NowPlayingSource, haptic: Bool = false, speed: Double = 0) {
        let from = store.choices.firstIndex(of: store.source) ?? 0
        let to = store.choices.firstIndex(of: choice) ?? 0
        store.showPlayer(choice)
        tips?.learned(.players)
        if haptic { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        guard !reduceMotion else {
            playerSlide = 0
            return
        }
        var jump = Transaction()
        jump.disablesAnimations = true
        withTransaction(jump) { playerSlide = to > from ? PlayerPaging.entry : -PlayerPaging.entry }
        withAnimation(PlayerPaging.landing(speed: speed)) { playerSlide = 0 }
    }

    /// The other pair of buttons beside the controls (your pick, 2026-10-05). It's the setting in Settings → Media &
    /// Lyrics → "Buttons beside the controls", so the pair you leave it on stays; the full-screen player shows it too.
    private func switchSides(to buttons: SideButtons) {
        guard buttons != settings.sideButtons else { return }
        Usage.note("sides.dot")
        paging.reset()
        withAnimation(SideButtonsSwitch.animation(reduceMotion: reduceMotion)) { settings.sideButtons = buttons }
    }
}

/// How the pair beside the controls changes: shared with the debug capture, so the pictures show the real motion.
public enum SideButtonsSwitch {
    public static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.28)
    }

    /// After your fingers lift: a spring from where they left the pages, settling without a wobble.
    static func landing(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.88)
    }
}

/// The swipe on the controls row (your pick, 2026-11-16: it follows your fingers): where the pages are while they
/// move, then the landing. Used by the open island and the full-screen player.
@MainActor @Observable
final class SidePager {
    /// Nil when nothing is moving: the row sits on its page.
    private(set) var position: Double?
    /// Each swipe's turn: a landing that finishes after a new swipe began leaves the new one alone.
    @ObservationIgnored private var turn = 0

    func follow(_ fingerDX: Double, on buttons: SideButtons) {
        turn += 1
        position = SidePaging.position(page: buttons.page, fingerDX: fingerDX)
    }

    /// Past halfway or a flick: the other pair, with a tick; otherwise it springs back. The page changes first, with
    /// the row still where your fingers left it; then a spring carries it the rest of the way, so nothing jumps.
    func land(_ fingerDX: Double, speed: Double, settings: IslandSettings, reduceMotion: Bool, switched: () -> Void) {
        let page = settings.sideButtons.page
        let at = SidePaging.position(page: page, fingerDX: fingerDX)
        let target = SidePaging.landing(page: page, position: at, velocity: speed)
        turn += 1
        let mine = turn
        position = at
        if target != page {
            settings.sideButtons = target == 0 ? .shuffleRepeat : .favoriteOutput
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            switched()
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.turn == mine else { return }
            withAnimation(SideButtonsSwitch.landing(reduceMotion: reduceMotion)) {
                self.position = Double(target)
            } completion: { [weak self] in
                guard let self, self.turn == mine else { return }
                self.position = nil
            }
        }
    }

    /// A dot was clicked: the row goes by the setting again.
    func reset() {
        turn += 1
        position = nil
    }
}

extension SideButtons {
    /// Its page: Shuffle & Repeat on the left (0), Favorite & Output on the right (1).
    var page: Int { self == .shuffleRepeat ? 0 : 1 }
}

/// Two dots under the controls: which pair of side buttons shows (left: Shuffle & Repeat, right: Favorite & Output).
/// The one you're on is stretched into a short bar, like the site's carousel (your pick, 2026-11-16); as your fingers
/// swipe, it shrinks back to a dot while the other one stretches, following them. Clicking one switches to its pair.
struct SidePageDots: View {
    let selected: SideButtons
    /// Where the pages are while you swipe (SidePaging); nil: on `selected`.
    var position: Double?
    let onSelect: (SideButtons) -> Void

    var body: some View {
        let at = position ?? Double(selected.page)
        HStack(spacing: 0) {
            ForEach(SideButtons.allCases, id: \.self) { buttons in
                let shown = SidePaging.visibility(of: buttons.page, at: at)
                Button { onSelect(buttons) } label: {
                    Capsule()
                        .fill(Color.primary.opacity(0.3 + 0.55 * shown))
                        .frame(width: 5 + 7 * shown, height: 5)
                        .frame(width: 20, height: 14)  // a target bigger than the dot
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(buttons.title)
                .accessibilityLabel(buttons.title)
                .accessibilityAddTraits(buttons == selected ? .isSelected : [])
            }
        }
    }
}

extension ExpandedMediaView {
    @ViewBuilder
    private var textArea: some View {
        if showsLyrics {
            LyricsArea(lyrics: lyrics, song: [store.item?.title, store.item?.artist].compactMap { $0 }.joined(separator: " · "),
                       sweep: settings.lyricsSweep, onSeek: { time in
                           // While fixing the timing, a click on a line lines the lyrics up with it instead of jumping.
                           if lyrics.syncing == .island { lyrics.syncLine(shownAt: time) } else { store.seek(to: time) }
                       })
        } else {
            // Each line loops while the island is open, if it doesn't fit (your pick, 2026-10-29: everywhere).
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(trigger: store.item?.identity, gap: 48) {
                    Text(store.item?.title ?? "")
                        .font(.system(size: 14, weight: .semibold))
                }
                MarqueeText(trigger: store.item?.identity, gap: 42) {
                    Text(store.opensAppToPlay ? "\(store.isPlaying ? "Playing" : "Paused") in \(store.sourceName ?? "its app")" : store.item?.artist ?? "")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A plain symbol button with a comfortable hit area (≥ 28 pt, PRD §8.3).
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let label: String
    /// Set while the button can't work (the player isn't answering Brim): it fades and says why on hover.
    var unavailableReason: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(unavailableReason == nil ? Color.primary : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 30)
                    .contentShape(Rectangle())
                if unavailableReason != nil {
                    UnavailableBadge()
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(unavailableReason != nil)
        .overlay {
            // A disabled button may not show its own tooltip (see ModeButton).
            if let unavailableReason { Color.clear.contentShape(Rectangle()).help(unavailableReason) }
        }
        .accessibilityLabel(label)
        .accessibilityHint(unavailableReason ?? "")
    }
}

/// A small, neutral cue that a control is intentionally unavailable. The hover hint carries the full explanation;
/// this badge keeps the state legible without adding another persistent label to the compact island.
struct UnavailableBadge: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 7, weight: .bold))
            .foregroundStyle(.secondary)
            .padding(2)
            .background(.regularMaterial, in: Circle())
            .offset(x: 3, y: 3)
            .accessibilityHidden(true)
    }
}

/// The open island's artwork, which opens the full-screen player: on hover it says so, like Apple Music's mini player
/// (your video, 2026-10-29): it grows a little, dims, and diagonal arrows appear in the middle.
struct ExpandingArtwork: View {
    let image: NSImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        ArtworkView(image: image, size: 56, cornerRadius: 10)
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(hovering ? 0.4 : 0))
                Image(systemName: "arrow.down.left.and.arrow.up.right")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .opacity(hovering ? 1 : 0)
                    .scaleEffect(hovering || reduceMotion ? 1 : 0.85)
            }
            .scaleEffect(hovering && !reduceMotion ? 1.07 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.85), value: hovering)
            // The whole square, edges included, and a few points around it (your report: only the middle reacted).
            .padding(4)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active = phase { hovering = true } else { hovering = false }
            }
            .padding(-4)
    }
}

/// One other player, as a short bar at the island's edge (your pick, 2026-12-10: option C, stretching). Lit while that
/// player plays, dim when it's paused; no icon, so only the shown player's app icon is in the island. A swipe towards it
/// stretches it, as if you're pulling that player in; a click shows it (the click path every gesture needs).
struct PlayerEdge: View {
    static let width: CGFloat = 14
    let side: Int
    let name: String
    let playing: Bool
    /// The app's own colour, shown while it plays (your pick A, 2026-12-11); nil keeps the bar white.
    var tone: Color? = nil
    /// 0 at rest, 1 when the swipe has gone as far as it goes.
    let pull: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Playing: the app's colour (white 70% for an icon without one). Paused: white 38%, so colour always means
            // "sound is coming from there" (your picks, 2026-12-11).
            Capsule()
                .fill(fill)
                .frame(width: 3 + 2 * pull, height: 22 + 26 * pull)
                .offset(x: CGFloat(-side) * 3 * pull)  // leans in, towards the song
                .frame(width: Self.width, height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(name)")
        .accessibilityLabel("Show \(name)")
        .accessibilityValue(playing ? "Playing" : "Paused")
    }

    private var fill: Color {
        if playing, let tone { return tone.opacity(0.85 + 0.15 * Double(pull)) }
        return Color.white.opacity((playing ? 0.70 : 0.38) + 0.35 * Double(pull))
    }
}

/// A kept video's one control (your pick 1, 2026-12-11): Brim can't press play in that app from here, so it says what
/// happens. Same height as the controls it replaces, so the island keeps its size.
struct OpenToPlayButton: View {
    let name: String
    /// A kept video that still plays (Brim can't pause it from here): just "Open Dia".
    var playing = false
    let action: () -> Void

    private var label: String { playing ? "Open \(name)" : "Open \(name) to play" }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: playing ? "arrow.up.forward.app" : "play.fill").font(.system(size: 11, weight: .semibold))
                Text(label).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(.white))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .help(playing ? "Brings \(name) forward" : "Brings \(name) forward; press play there")
        .accessibilityLabel(label)
    }
}

/// The new player's song landing after a swipe (2026-12-11, from your recording): closer (36 pt, was the Calendar's
/// 50) and firmer (no visible wobble), carrying on at the speed your fingers lifted, so it reads as one motion.
enum PlayerPaging {
    static let entry: CGFloat = 36
    static let duration = 0.28
    static let bounce = 0.14  // ≈ damping 0.86

    /// `speed`: the fingers' sideways speed as they lifted (points a second); 0 for a click.
    static func landing(speed: Double) -> Animation {
        .interpolatingSpring(duration: duration, bounce: bounce, initialVelocity: initialVelocity(speed: speed))
    }

    /// As a share of the distance left (what the spring takes), capped so a hard flick doesn't overshoot.
    static func initialVelocity(speed: Double) -> Double { min(abs(speed) / Double(entry), 8) }
}
