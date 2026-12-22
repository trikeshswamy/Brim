import SwiftUI
import BrimCore

/// Everything drawn in the island panel.
/// The panel is always `IslandMetrics.panelSize`; this view grows and shrinks the island's shape inside it.
public struct IslandRootView: View {
    let coordinator: IslandCoordinator
    let nowPlaying: NowPlayingStore
    let hud: HUDStore
    let lyrics: LyricsStore
    let modes: PlayerModesStore
    let settings: IslandSettings
    let actions: IslandActions
    let outputs: AudioOutputsStore?
    let battery: BatteryStore?
    let headphones: HeadphonesStore?
    /// "Claude is done" / "Claude needs you" (2026-11-23). Nil: none (tests, benches).
    let claude: ClaudeStore?
    /// Quick add's form in the Calendar tab (v2, 2026-11-23). Nil: none.
    let quickAdd: QuickAddStore?
    /// Drawn in the Timers tab in the ruler's place while it has a height (the end-of-session card, 2026-11-23).
    let timersCard: IslandCard?
    let calendar: CalendarStore?
    let timer: TimerStore?
    let keepAwake: KeepAwakeStore?
    /// One-time tips under the open island (2026-11-11). Nil: none (tests, benches).
    let tips: TipsStore?
    let geometryStore: IslandDisplayGeometryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    public init(coordinator: IslandCoordinator, nowPlaying: NowPlayingStore, hud: HUDStore, lyrics: LyricsStore,
                modes: PlayerModesStore, settings: IslandSettings, actions: IslandActions, outputs: AudioOutputsStore? = nil,
                battery: BatteryStore? = nil, headphones: HeadphonesStore? = nil, calendar: CalendarStore? = nil,
                timer: TimerStore? = nil, keepAwake: KeepAwakeStore? = nil, tips: TipsStore? = nil,
                claude: ClaudeStore? = nil, quickAdd: QuickAddStore? = nil, timersCard: IslandCard? = nil, geometry: IslandDisplayGeometryStore = IslandDisplayGeometryStore()) {
        self.tips = tips
        self.claude = claude
        self.quickAdd = quickAdd
        self.timersCard = timersCard
        self.calendar = calendar
        self.timer = timer
        self.keepAwake = keepAwake
        self.outputs = outputs
        self.battery = battery
        self.headphones = headphones
        self.coordinator = coordinator
        self.nowPlaying = nowPlaying
        self.hud = hud
        self.lyrics = lyrics
        self.modes = modes
        self.settings = settings
        self.actions = actions
        self.geometryStore = geometry
    }

    public var body: some View {
        @Bindable var settings = settings
        let surface = coordinator.surface
        let appearance = settings.appearance
        let geometry = geometryStore.value
        // The slim line's Live Activity marks (your pick A): only while it shows.
        let marks = surface == .slim
            ? IslandSides.slimMarks(timer: timer, calendar: calendar, keepAwake: keepAwake?.isOn ?? false) : .none
        let slimParts = IslandMetrics.SlimParts(line: coordinator.slimCarriesMusic, dot: marks.left, bar: marks.right != nil)
        let size = IslandMetrics.size(for: surface, appearance: appearance, slim: slimParts, geometry: geometry,
                                      quickAddHeight: quickAdd?.isOpen == true ? quickAdd?.formHeight : nil,
                                      calendarNewLayout: settings.calendarNewLayout)
        let band = IslandMetrics.cameraBand(for: surface, appearance: appearance, geometry: geometry)
        let grows = coordinator.pointerOnPill && IslandMetrics.answersPointer(surface)
        // Keep awake beside music in the wings: the cup takes the right wing instead of a bubble over the menu bar
        // (your pick, 2026-12-10, from your recording at 0:38).
        let cupInWing = keepAwake?.isOn == true && surface == .compact(.keptMusic)
            && IslandMetrics.wings(appearance: appearance, geometry: geometry) != nil
        let sides = IslandSides.current(surface: surface, timer: timer, calendar: calendar,
                                        keepAwake: keepAwake?.isOn == true && !cupInWing,
                                        hiding: coordinator.hiddenBubbles)

        ZStack(alignment: .top) {
            // Drawn first and masked to outside the pill, so they pull out from behind it (decision 8).
            SideBubblesLayer(sides: sides, appearance: appearance, timer: timer, calendar: calendar,
                             keepAwake: keepAwake, geometry: geometry)
            if surface != .hidden {
                // One view for every visible state, so the shape morphs between them instead of popping:
                // slim line ↔ pill ↔ HUD ↔ open island.
                // Notch look on a notched display: the content sits under the camera band at the shape's top.
                // One ZStack around the switch: modifiers on the switch itself attach to each case separately, so every
                // change of state swapped the whole island (shape, tab row and all) and the old one shrank away for ~1 s,
                // drawing the open island's tab row in its own frame: the doubled calendar and cup (your screenshots,
                // 2026-12-12; logged: a new island on every change). Now the one island changes shape.
                ZStack(alignment: .top) { content(for: surface, appearance: appearance, geometry: geometry) }
                    .environment(\.islandWings, IslandMetrics.isWinged(surface)
                        ? IslandMetrics.wings(appearance: appearance, geometry: geometry).map { IslandWings(notch: $0.notch, wing: $0.wing) }
                        : nil)
                    .environment(\.islandUnderNotch, band > 0)
                    .environment(\.islandWingKeepAwake, cupInWing ? keepAwake : nil)
                    .frame(width: size.width, height: size.height - band)
                    // The pointer on the resting pill: the shape grows 2 pt around the content, which stays put.
                    .padding(.horizontal, grows ? IslandMetrics.pointerGrow : 0)
                    .padding(.bottom, grows ? IslandMetrics.pointerGrow : 0)
                    .overlay(alignment: .top) { hudBanner(on: surface, appearance: appearance) }
                    .overlay(alignment: .top) { glanceBanner(on: surface, appearance: appearance) }
                    .padding(.top, band)
                    .overlay(alignment: .top) { splitTabs(on: surface, band: band, appearance: appearance, geometry: geometry) }
                    .islandSurface(appearance, for: surface, geometry: geometry)
                    .contextMenu {
                        if showsLyricsTiming(on: surface) {
                            LyricsTimingMenuItems(lyrics: lyrics, place: .island)
                            Divider()
                        }
                        if let timer {
                            if timer.canStartAnother {
                                Menu("Start Timer") {
                                    ForEach(TimerState.presets, id: \.self) { minutes in
                                        Button("\(minutes) min") { timer.start(minutes: minutes) }
                                    }
                                }
                            }
                            if !timer.items.isEmpty {
                                Button(timer.items.count == 1 ? "Cancel Timer" : "Cancel All Timers", action: timer.cancelAll)
                            }
                            Divider()
                        }
                        if let keepAwake {
                            // The same lengths as the coffee's menu and the pill's right-click (0.13.1).
                            Menu("Keep Mac Awake") {
                                if keepAwake.isOn {
                                    Text(keepAwake.status)
                                    Divider()
                                }
                                ForEach(KeepAwakeRules.choices, id: \.self) { minutes in
                                    Button(KeepAwakeRules.label(minutes: minutes)) { keepAwake.start(minutes: minutes) }
                                }
                                if keepAwake.isOn {
                                    Divider()
                                    Button("Turn Off", action: keepAwake.stop)
                                }
                            }
                        }
                        Toggle("Keep Music Visible", isOn: $settings.keepPillVisible)
                        Button("Full-Screen Player", action: actions.openFullScreenPlayer)
                            .disabled(nowPlaying.item == nil)
                        Button("Settings…", action: actions.openSettings)
                        Divider()
                        Button("Quit Brim", action: actions.quit)
                    }
                    // A tip peeks out from under the open island, when there's room for it in the window.
                    .overlay(alignment: .bottom) {
                        if let tip = tips?.current, surface.isExpanded,
                           IslandMetrics.topGap(for: surface, appearance: appearance, geometry: geometry) + size.height + TipBubble.room
                            <= IslandMetrics.panelSize.height {
                            TipBubble(tip: tip)
                                .offset(y: TipBubble.height + 8)  // just under the island's bottom edge
                                .transition(reduceMotion ? .opacity
                                            : .opacity.combined(with: .offset(y: -14)).combined(with: .scale(scale: 0.9, anchor: .top)))
                        }
                    }
                    .padding(.top, IslandMetrics.topGap(for: surface, appearance: appearance, geometry: geometry))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(width: IslandMetrics.panelSize.width, height: IslandMetrics.panelSize.height, alignment: .top)
        // Springs for every change (your pick, 2026-12-10): opening (or a notice growing) overshoots a little and
        // settles (response 0.4, damping 0.82); closing back into the wings doesn't bounce (0.32, 1.0). Springs pick up
        // from wherever the shape is, so a change mid-way turns around smoothly. Reduce Motion: a plain fade.
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Self.motion(to: surface, pushed: coordinator.openedByPush), value: surface)
        .animation(.easeInOut(duration: 0.2), value: hud.showing)
        .animation(.easeInOut(duration: 0.2), value: coordinator.banner)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.2), value: tips?.current)
        // Tips: one per opening, for what's on screen; closing the island puts it away.
        .onChange(of: surface) { _, now in
            guard let tips else { return }
            if now.isExpanded, !coordinator.spotlit {
                // Asked again before each tip: the tab, the song and the lyrics can all change while it's open.
                tips.islandOpened { [coordinator, nowPlaying] in
                    let surface = coordinator.surface
                    let page: ExpandedPage = if case .expanded(let page) = surface { page } else { .music }
                    return TipsStore.Showing(page: page, hasSong: nowPlaying.item != nil,
                                             lyricsShowing: showsLyricsTiming(on: surface),
                                             players: nowPlaying.choices.count)
                }
            } else {
                tips.islandClosed()
            }
        }
        // The pull-out: a spring with a little bounce, so the bubble overshoots and settles (decision 8).
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.25), value: sides)
        .environment(outputs)
        .environment(tips)
        // Settings → General → Clock changed: every time on the island redraws with it (rare, so a full redraw is fine).
        .id(settings.clockFormat)
    }

    @ViewBuilder
    private func content(for surface: IslandSurface, appearance: IslandAppearance,
                         geometry: IslandDisplayGeometry) -> some View {
        switch surface {
        case .hidden:
            EmptyView()
        case .slim:
            SlimLineView(appearance: appearance, tint: nowPlaying.artworkTint, isPlaying: nowPlaying.isPlaying,
                         showsLine: coordinator.slimCarriesMusic,
                         marks: IslandSides.slimMarks(timer: timer, calendar: calendar, keepAwake: keepAwake?.isOn ?? false),
                         timer: timer, calendar: calendar, geometry: geometry)
                .transition(pillTransition)
        case .compact(.nowPlaying):
            CompactMediaView(store: nowPlaying).transition(pillTransition)
        case .compact(.battery):
            if let battery {
                BatteryNoticeView(store: battery).transition(pillTransition)
            }
        case .compact(.calendar):
            if let calendar {
                CalendarReminderView(store: calendar).transition(pillTransition)
            }
        case .compact(.timer):
            if let timer { TimerPillView(timer: timer).transition(pillTransition) }
        case .compact(.keepAwake):
            KeepAwakePillView(store: keepAwake).transition(pillTransition)
        case .compact(.resting):
            RestingBrimView(awake: coordinator.spotlit, appearance: appearance).transition(pillTransition)
        case .compact(.timerNotice):
            if let timer { TimerNoticeView(timer: timer).transition(pillTransition) }
        case .compact(.timerDone):
            if let timer { TimerDoneView(timer: timer).transition(pillTransition) }
        case .compact(.claude):
            if let claude { ClaudeNoticeView(store: claude).transition(pillTransition) }
        case .compact(.headphones):
            if let headphones {
                HeadphonesNoticeView(store: headphones).transition(shrinkAwayTransition)
            }
        case .compact(.keptMusic):
            KeptMusicView(store: nowPlaying, appearance: appearance).transition(pillTransition)
        case .compact(.hud(.volume)):
            if let level = hud.appVolume {
                LevelHUDView(appVolume: level, app: hud.appVolumeName, style: settings.hudStyle, appearance: appearance)
                    .transition(pillTransition)
            } else if let volume = hud.volume {
                LevelHUDView(volume: volume, style: settings.hudStyle, appearance: appearance).transition(pillTransition)
            }
        case .compact(.hud(.brightness)):
            if let brightness = hud.brightness {
                LevelHUDView(brightness: brightness, style: settings.hudStyle, appearance: appearance).transition(pillTransition)
            }
        case .expanded(let page):
            // One open island with tabs: the tab row stays put while the page under it changes.
            VStack(spacing: 0) {
                // Under a notch the tabs sit beside the camera instead (`splitTabs`), so the page starts at the top.
                if IslandMetrics.tabRow(appearance: appearance, geometry: geometry) > 0 {
                    tabBar(page: page, splitGap: nil)
                        .padding(.top, 6)
                        .frame(maxWidth: .infinity)
                        .frame(height: IslandMetrics.tabBarHeight, alignment: .top)
                        // Calendar v2: the time and + / ⚙ in the row's corners, beside the tabs.
                        .overlay(alignment: .top) {
                            if page == .calendar, settings.calendarNewLayout {
                                CalendarCorners(actions: actions, showsQuickAdd: settings.quickAdd, quickAdd: quickAdd)
                                    .padding(.top, CalendarCorners.top)
                                    .transition(.opacity)
                            }
                        }
                }
                ZStack {
                    switch page {
                    case .music:
                        if nowPlaying.item != nil {
                            ExpandedMediaView(store: nowPlaying, lyrics: lyrics, modes: modes, settings: settings,
                                              openFullScreen: actions.openFullScreenPlayer)
                                .transition(contentTransition)
                        } else if let reason = nowPlaying.unavailableReason {
                            NowPlayingUnavailableView(reason: reason, retry: nowPlaying.retryHelper)
                                .transition(contentTransition)
                        } else {
                            MusicEmptyView().transition(contentTransition)
                        }
                    case .timers:
                        if let timersCard, timersCard.isShowing() {
                            timersCard.content()
                                .contentShape(Rectangle())
                                .simultaneousGesture(TapGesture().onEnded { timersCard.onClick() })
                                .transition(contentTransition)
                        } else if let timer {
                            // A fresh tab for each look (your report 2026-11-26): switching to Liquid Glass with the
                            // island open left the ruler's scroll 94–230 pt off; a new ruler lands exactly in every look.
                            TimersTabView(timer: timer).id(appearance).transition(contentTransition)
                        }
                    case .calendar:
                        CalendarTabView(actions: actions, calendar: calendar, showsEvent: settings.calendarEnabled,
                                        showsQuickAdd: settings.quickAdd, quickAdd: quickAdd,
                                        newLayout: settings.calendarNewLayout)
                            // A list starts at the top; the rest of the one height stays empty under it.
                            .frame(maxHeight: .infinity, alignment: .top)
                            .transition(contentTransition)
                    }
                }
                // Under a notch every page starts at the same line, 8 pt under the camera row (each page adds its 8).
                .frame(maxHeight: .infinity, alignment: IslandMetrics.cameraBand(for: surface, appearance: appearance, geometry: geometry) > 0 ? .top : .center)
            }
            .transition(contentTransition)
        }
    }

    /// The coffee opens keep-awake's lengths (your fix round, 2026-09-30); the app shows the menu.
    private func tabBar(page: ExpandedPage, splitGap: CGFloat?) -> some View {
        TabBar(selected: page, onSelect: coordinator.showPage, keepAwake: keepAwake?.isOn,
               keepAwakeHelp: keepAwake?.status ?? "", onKeepAwake: actions.keepAwakeMenu,
               compact: settings.calendarNewLayout, splitGap: splitGap)
    }

    /// Layout A (your pick, 2026-12-10): under a notch the open island's tabs sit in the row beside the camera, two
    /// each side, where nothing else can go; the page below gets that height back.
    @ViewBuilder
    private func splitTabs(on surface: IslandSurface, band: CGFloat, appearance: IslandAppearance,
                           geometry: IslandDisplayGeometry) -> some View {
        if case .expanded(let page) = surface, band > 0,
           let wings = IslandMetrics.wings(appearance: appearance, geometry: geometry) {
            tabBar(page: page, splitGap: wings.notch)
                .frame(height: band)
                .transition(contentTransition)
        }
    }

    /// Opening the island overshoots a little only when a push opened it; a rest, click or shortcut settles without a
    /// wobble (2026-12-11). Notices and the HUD still spring with a small overshoot; shrinking back to rest doesn't.
    static func motion(to surface: IslandSurface, pushed: Bool = false) -> Animation {
        switch surface {
        case .expanded:
            .spring(response: 0.4, dampingFraction: pushed ? 0.82 : 1.0)
        case .compact(.hud), .compact(.calendar), .compact(.timerNotice), .compact(.timerDone),
             .compact(.claude), .compact(.headphones), .compact(.battery), .compact(.nowPlaying):
            .spring(response: 0.4, dampingFraction: 0.82)
        case .hidden, .slim, .compact(.keptMusic), .compact(.timer), .compact(.keepAwake), .compact(.resting):
            .spring(response: 0.32, dampingFraction: 1.0)
        }
    }

    /// Lyric timing joins the right-click menu while the open island shows timed lyrics.
    private func showsLyricsTiming(on surface: IslandSurface) -> Bool {
        surface == .expanded(.music) && settings.lyricsEnabled && settings.lyricsModeOn && lyrics.canAdjustTiming
    }

    /// Content follows the shape, like the iPhone's Dynamic Island: the old content leaves quickly (0.1 s), the
    /// new one arrives a beat later (80 ms) and grows in slightly, so text never squeezes while the island
    /// changes shape. Transitions only; nothing runs at rest. Reduce Motion: a plain fade.
    /// The AirPods notice: as it ends, its contents shrink a little and fade while the island narrows back to the pill.
    private var shrinkAwayTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.96, anchor: .center))
                .animation(.easeOut(duration: 0.22).delay(0.08)),
            removal: AnyTransition.opacity.combined(with: .scale(scale: 0.85, anchor: .center))
                .animation(.easeIn(duration: 0.2)))
    }

    /// The closed shapes (line, pill, wings, notices, HUD): they arrive like `contentTransition`, but leave at once.
    /// A fade-out drew the old pill inside the opening island's bigger frame, so its cover and bars slid down
    /// through it, and when the fade got interrupted they stayed over the tab row (your recordings, 2026-12-12).
    private var pillTransition: AnyTransition {
        guard !reduceMotion else { return .asymmetric(insertion: .opacity, removal: .identity) }
        return .asymmetric(
            insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.96, anchor: .center))
                .animation(.easeOut(duration: 0.18).delay(0.12)),
            removal: .identity)
    }

    private var contentTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            // Arrives once the shape has mostly landed (0.12 s into its 0.4 s spring), so text never squeezes.
            insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.96, anchor: .center))
                .animation(.easeOut(duration: 0.18).delay(0.12)),
            removal: AnyTransition.opacity.animation(.easeIn(duration: 0.1)))
    }

    /// While the island is open, a volume or brightness change shows as a slim slider at its top,
    /// instead of collapsing the island you're using.
    @ViewBuilder
    private func hudBanner(on surface: IslandSurface, appearance: IslandAppearance) -> some View {
        if case .expanded = surface, let kind = hud.showing, let banner = banner(for: kind) {
            FillBar(level: banner.level, dimmed: banner.dimmed, symbol: banner.symbol, label: nil,
                    track: appearance.isSolidBlack ? .white.opacity(0.18) : .black.opacity(0.35))
                .frame(width: 220, height: 24)
                // A solid base, so the artwork or text underneath never shows through the track.
                .background { bannerBase(appearance) }
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// A glance while the island is open (docs/05-interaction-model.md): the same notice as on the pill, as a
    /// banner over the top row, on a solid base. The island stays open under it.
    @ViewBuilder
    private func glanceBanner(on surface: IslandSurface, appearance: IslandAppearance) -> some View {
        if surface.isExpanded, hud.showing == nil, let kind = coordinator.banner {
            glanceContent(kind)
                .frame(width: IslandMetrics.glanceWidth - 20, height: IslandMetrics.glanceSize(appearance: appearance).height)
                .background { bannerBase(appearance) }
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func glanceContent(_ kind: IslandActivity.Kind) -> some View {
        switch kind {
        case .battery: if let battery { BatteryNoticeView(store: battery) }
        case .headphones: if let headphones { HeadphonesNoticeView(store: headphones) }
        case .calendar: if let calendar { CalendarReminderView(store: calendar, onJoin: { openURL($0) }) }
        case .timerNotice: if let timer { TimerNoticeView(timer: timer) }
        case .claude: if let claude { ClaudeNoticeView(store: claude) }
        case .timerDone:
            if let timer {
                // Ends while the island is open: the banner stays until you click it. Its buttons are live here.
                TimerDoneView(timer: timer, onNext: timer.startNext, onStop: timer.stopAlarm)
                    .contentShape(Capsule())
                    .onTapGesture { timer.stopAlarm() }
            }
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func bannerBase(_ appearance: IslandAppearance) -> some View {
        switch appearance {
        case .black, .blackPill: Capsule().fill(Color.black)
        case .liquidGlass: Capsule().fill(.thinMaterial)
        }
    }

    private func banner(for kind: HUDKind) -> (level: Double, dimmed: Bool, symbol: String)? {
        switch kind {
        case .volume:
            if let level = hud.appVolume { (level, false, level <= 0.001 ? "speaker.slash.fill" : "music.note") }
            else { hud.volume.map { ($0.level, $0.isMuted, $0.hudSymbol) } }
        case .brightness: hud.brightness.map { ($0.level, false, $0.symbolName) }
        }
    }
}
