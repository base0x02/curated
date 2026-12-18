import SwiftUI

struct PlayerScreen: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    /// Beside the screens on an iPhone held sideways (SidewaysLayout): the details, picture in picture, the queue and,
    /// for short videos, the main controls are in the tray on the left, and the rest stand down the right edge.
    @Environment(\.sideways) private var sideways
    @Environment(\.enterLongFullscreen) private var enterLongFullscreen
    @Environment(\.sideColumnInset) private var sideColumnInset
    let mode: PlaybackMode

    /// iPhone Duo's outer display: the system sets the toolbar down the side, so the buttons go there.
    @State private var verticalBars = false
    /// How far the video has been dragged up (negative) or down; the controls follow it.
    @State private var dragOffset: CGFloat = 0
    /// In clear mode, whether a tap has brought the controls up, and touches since (each keeps them up 3 more seconds).
    @State private var revealed = false
    @State private var touches = 0
    /// The screen is wider than tall.
    @State private var wide = false

    /// iPhone Duo's outer display turned sideways (the toolbar down the side): a long video plays full screen
    /// (duoLongBody); a short one keeps the usual player, its video fitted to the screen rather than filling it.
    private var duoLandscape: Bool { verticalBars && wide && !sideways }
    /// A long video full screen there, with no toolbar.
    private var duoLongFullscreen: Bool { duoLandscape && longVideo != nil }

    private var build: (() -> [Video])? {
        if mode.creatorUsername != nil { return nil }
        return { [app, mode] in Queues.build(mode, app) }
    }

    private var isLoaded: Bool { playback.mode == mode }
    private var isTimeLimited: Bool { isLoaded && playback.timeLimitMinutes != nil }
    private var nothingUnplayed: Bool { app.libraries(in: nil, form: mode.form).allSatisfy { app.unplayedCount($0) == 0 } }
    /// Automix can be cut to a time budget: long-press its title or the queue button, or use the queue sheet's button.
    private var canTimeLimit: Bool { mode.isAutomix && build != nil && (!nothingUnplayed || isTimeLimited) }
    /// Clear mode hides the controls over a short video (not sideways, where they're beside it).
    private var clear: Bool { playback.clearMode && !sideways && !verticalBars }
    private var controlsShown: Bool { !clear || revealed }

    /// Starts a time-limited Automix, or ends one and goes back to the full mix.
    private func toggleTimeLimit() {
        guard let build, canTimeLimit else { return }
        if isTimeLimited {
            playback.continueWith(build(), mode: mode)
        } else {
            let minutes = app.timeLimitMinutes
            playback.start(Queues.limit(build(), toSeconds: Double(minutes * 60)), mode: mode, timeLimitMinutes: minutes)
        }
    }

    /// A long video is loaded here: it plays in the stock player, not the swipeable one.
    private var longVideo: Video? { isLoaded ? playback.current.flatMap { $0.isLong ? $0 : nil } : nil }

    var body: some View {
        @Bindable var router = router
        return Group {
            if let video = longVideo {
                if sideways { sidewaysLongBody(video) } else if duoLandscape { duoLongBody(video) } else { longBody(video) }
            } else {
                shortBody
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { wide = $0 }
        .toolbar(verticalBars && !duoLongFullscreen ? .visible : .hidden, for: .navigationBar)
        .modifier(SideToolbar(enabled: verticalBars && !duoLongFullscreen, showQueue: { router.queueShown = true }) { sideMixItems })
        .modifier(VerticalBarsReader(vertical: $verticalBars))
        // Dark glass for the toolbar down the side, which UIKit draws from the window's light/dark setting.
        .background { if verticalBars { DarkWindow() } }
        .persistentSystemOverlays(.hidden)
        .environment(\.colorScheme, .dark)
        .task(id: mode) {
            // Rebuild if another queue is loaded, or this one was empty (e.g. new videos since).
            if let build, playback.mode != mode || playback.queue.isEmpty { playback.start(build(), mode: mode) }
        }
        .onDisappear {
            // Going back pauses; the video stays in the mini player. Rotating an iPad into the wide layout also
            // removes this screen, but leaves it in the path, and the video keeps playing there. Sideways, the pane only
            // swaps one queue for another, or the phone turned upright and the player moved into the path.
            // Turning the phone sideways also removes the upright player, before the layout has moved it into the side
            // pane (and the path still says nothing), so this looks again once the turn has been handled.
            guard !sideways else { return }
            let playback = playback, router = router, mode = mode
            DispatchQueue.main.async {
                if !router.sideways && !playback.isPipActive && !router.path.contains(.player(mode)) {
                    Diagnostics.log("Paused: the player was closed")
                    playback.pause()
                }
            }
        }
        .sheet(isPresented: $router.queueShown) {
            QueueSheet(mode: mode, timeLimited: isTimeLimited, toggleTimeLimit: canTimeLimit ? toggleTimeLimit : nil)
        }
    }

    /// A long video: the top bar, the video in our own player (its controls skip 10 seconds, scrub and go full
    /// screen), then the title, description and the video's own buttons. iPhone Duo partly folded with the fold across
    /// the screen: the picture fills everything above the fold; the top bar, playback controls and the rest go below it.
    private func longBody(_ video: Video) -> some View {
        let sunshine = playback.finished && playback.endsInSunshine
        return ZStack {
            Color.black.ignoresSafeArea()
            // The sunshine panel fills the screen, under the top bar; the caught-up card sits on the video.
            if sunshine { FinishedCard() }
            GeometryReader { geo in
                let insets = geo.safeAreaInsets
                if let fold = Self.acrossFold(geo) {
                    VStack(spacing: 0) {
                        // Everything above the fold, up under the status bar, as big as full screen makes it.
                        longSurface
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .frame(height: max(0, insets.top + fold.minY))
                            .padding(.top, -insets.top)
                        // Below the fold: the top bar, then at the bottom the playback controls and the description.
                        VStack(spacing: 0) {
                            topBar
                            Spacer(minLength: 0)
                            if !sunshine {
                                transport(video)
                                bottomPanel(video, tabletop: true)
                            }
                        }
                        .padding(.top, fold.height)
                    }
                } else {
                    // The video, its playback controls under it, then the title and description, together in the
                    // middle of the screen.
                    VStack(spacing: 0) {
                        topBar
                        Spacer(minLength: 0)
                        // Our own player, whose full screen is held sideways on an iPhone (LongFullscreen).
                        LongVideoPlayer(fullscreen: false, controlsBelow: true) { enterLongFullscreen?() }
                            .aspectRatio(playback.videoAspect ?? 16 / 9, contentMode: .fit)
                            .opacity(sunshine ? 0 : 1)
                        if !sunshine {
                            transport(video)
                                .padding(.top, 12)
                            bottomPanel(video, tabletop: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    /// Where the fold crosses the screen, with the room the system asks to keep either side of it, while iPhone Duo is
    /// partly folded with its fold running across (wider than tall). Nil otherwise, and before iOS 27.1. (Apple's
    /// ArrangementView was tried here: its split gives the video only part of the top half and keeps its controls on
    /// it, where this fills the top half with the picture and puts the controls at the bottom.)
    private static func acrossFold(_ geo: GeometryProxy) -> CGRect? {
        guard #available(iOS 27.1, *),
              let region = geo.reservedRegions(kind: .division).first(where: \.isActive),
              region.frame.width > region.frame.height else { return nil }
        return CGRect(x: region.frame.minX, y: region.frame.minY - region.margins.top,
                      width: region.frame.width, height: region.frame.height + region.margins.top + region.margins.bottom)
    }

    /// Above the fold of a partly folded iPhone Duo: just the picture, since its controls are below the fold.
    private var longSurface: some View {
        VideoSurface(playback: playback)
            .aspectRatio(playback.videoAspect ?? 16 / 9, contentMode: .fit)
            .overlay {
                if playback.finished && !playback.endsInSunshine { FinishedCard() }
                if playback.awaitingNext, let next = playback.upNext { UpNextCard(next: next) }
            }
            .opacity(playback.finished && playback.endsInSunshine ? 0 : 1)
    }

    /// iPhone Duo's outer display sideways, a long video: full screen in our own player, nothing else on screen. Its
    /// full screen button (just above the camera) goes back.
    private func duoLongBody(_ video: Video) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            LongVideoPlayer(fullscreen: true) { dismiss() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        }
        .statusBarHidden()
    }

    private var shortBody: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if playback.current != nil {
                VideoBackdrop(playback: playback)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
            // Beside the sideways pane's buttons the video keeps to the left and leaves the room on the right to them.
            // With iPhone Duo's toolbar down the side, it fills the whole screen, running under that strip (Apple allows
            // full-width immersive views when nothing important sits under the status bar or camera).
            SwipeableVideo(dragOffset: $dragOffset, enabled: isLoaded, leading: sideways, fills: verticalBars && !wide,
                           onTap: controlsShown ? nil : { revealed = true })
                .ignoresSafeArea()

            if !isLoaded || playback.queue.isEmpty {
                Text(emptyText)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(32)
            } else if !playback.onExternalDisplay && !playback.isPlaying && !playback.finished && !playback.awaitingNext && playback.current != nil {
                Image(systemName: "play.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 8)
                    .offset(y: dragOffset)
                    .allowsHitTesting(false)
            }

            if playback.isHoldingFast {
                Label("2×", systemImage: "forward.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassBackground(in: Capsule())
                    .allowsHitTesting(false)
            }

            if playback.finished && isLoaded { FinishedCard() }
            if playback.awaitingNext && isLoaded, let next = playback.upNext { UpNextCard(next: next) }

            if controlsShown {
                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    if !sideways, let video = playback.current, isLoaded, !(playback.finished && playback.endsInSunshine) {
                        bottomPanel(video).offset(y: dragOffset)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: controlsShown)
        // Any touch while the controls are up in clear mode keeps them up for another 3 seconds.
        .simultaneousGesture(TapGesture().onEnded { if clear && revealed { touches += 1 } })
        .task(id: [clear, revealed, touches] as [AnyHashable]) {
            guard clear, revealed else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { revealed = false }
        }
        .onChange(of: playback.clearMode) { revealed = false }
        .statusBarHidden(clear && !revealed)
        .overlay(alignment: .trailing) {
            if controlsShown, let video = playback.current, isLoaded, !(playback.finished && playback.endsInSunshine) {
                if sideways {
                    sideColumn(video)
                } else if !verticalBars {
                    // Midway down the right edge, as on the Mac and the Duo, below the queue and autoplay at the top.
                    videoButtons(video)
                        .padding(.trailing, 16)
                        .offset(y: dragOffset)
                }
            }
        }
    }

    // MARK: Sideways

    /// A long video beside the tray: the video, then back 10 seconds, play or pause, ahead 10 and full screen above
    /// a thin progress bar along the bottom, and the video's buttons down the right edge.
    private func sidewaysLongBody(_ video: Video) -> some View {
        let sunshine = playback.finished && playback.endsInSunshine
        return ZStack {
            Color.black.ignoresSafeArea()
            if sunshine { FinishedCard() }
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                // Its own layer rather than the stock player, so picture in picture starts from the tray's button.
                VideoSurface(playback: playback)
                    .aspectRatio(playback.videoAspect ?? 16 / 9, contentMode: .fit)
                    .contentShape(Rectangle())
                    .onTapGesture { playback.togglePlayPause() }
                    .overlay {
                        if playback.finished && !sunshine { FinishedCard() }
                        if playback.awaitingNext, let next = playback.upNext { UpNextCard(next: next) }
                    }
                    .opacity(sunshine ? 0 : 1)
                    .accessibilityLabel("Video")
                Spacer(minLength: 0)
                if !sunshine {
                    VStack(spacing: 2) {
                        HStack {
                            // Balances the full screen button, so the three in the middle are centered.
                            Color.clear.frame(width: 44, height: 44)
                            Spacer()
                            Button { playback.seek(to: max(0, playback.position - 10)) } label: {
                                Image(systemName: "gobackward.10").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Back 10 seconds")
                            Button { playback.togglePlayPause() } label: {
                                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 34))
                                    .frame(width: 60, height: 48)
                            }
                            .disabled(playback.finished)
                            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
                            Button {
                                let length = video.duration ?? 0
                                playback.seek(to: length > 0 ? min(length, playback.position + 10) : playback.position + 10)
                            } label: {
                                Image(systemName: "goforward.10").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Ahead 10 seconds")
                            Spacer()
                            Button { enterLongFullscreen?() } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Full Screen")
                        }
                        .font(.system(size: 22, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        if let length = video.duration, length > 0 { ScrubBar(length: length) }
                    }
                    // Clear of the buttons down the right edge.
                    .padding(.leading, 12)
                    .padding(.trailing, 64)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea())
                }
            }
        }
        .overlay(alignment: .trailing) { if !sunshine { sideColumn(video) } }
    }

    /// The buttons down the right edge. Short videos: speed, Watch Later, bookmark and More. Long ones: autoplay, played
    /// (its toggle isn't in the tray), speed, Watch Later, bookmark and share.
    private func sideColumn(_ video: Video) -> some View {
        VStack(spacing: 12) {
            if video.isLong { longSideButtons(video) } else { ShortVideoButtons(video: video) }
        }
        // Out into the margin the system keeps down the right, as far as the Dynamic Island allows.
        .padding(.trailing, sideColumnInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .ignoresSafeArea(edges: .trailing)
    }

    @ViewBuilder private func longSideButtons(_ video: Video) -> some View {
            mixButtons
            let played = app.isPlayed(video)
            GlassIconButton(symbol: played ? "checkmark.circle.fill" : "circle",
                            label: played ? "Watched. Mark as unwatched" : "Mark as watched") {
                app.setPlayed(video, !played)
            }
            SpeedCycleButton()
            WatchLaterControl(video: video) { symbol in
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassBackground(in: Circle(), interactive: true)
            }
            let bookmarked = app.isBookmarked(video)
            GlassIconButton(symbol: bookmarked ? "bookmark.fill" : "bookmark", label: bookmarked ? "Bookmarked. Remove bookmark" : "Bookmark") {
                playback.toggleBookmark()
            }
            VideoShareControl(video: video) {
                Image(systemName: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassBackground(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share")
    }

    // MARK: Top

    private var topBar: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                // With the toolbar down the side, the system's Back button and the toolbar's items replace these.
                // Sideways, the screens beside the player have Back.
                if !verticalBars && !sideways {
                    GlassIconButton(symbol: "chevron.left", label: "Back") { dismiss() }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline).lineLimit(1)
                    if mode.isOpenMix && isLoaded { QueueSummary() }
                }
                .foregroundStyle(.white)
                .shadow(radius: isTimeLimited ? 0 : 4)
                // Turns to blue glass while a time-limited mix counts down. The padding stays so the text doesn't jump.
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .modifier(TimeLimitGlass(active: isTimeLimited))
                .contentShape(Rectangle())
                .onLongPressGesture { toggleTimeLimit() }
                .sensoryFeedback(.impact, trigger: playback.timeLimitMinutes)
                .accessibilityElement(children: .combine)
                .modifier(TimeLimitAction(enabled: canTimeLimit, timeLimited: isTimeLimited, minutes: app.timeLimitMinutes, action: toggleTimeLimit))
                Spacer()
                // Long videos: one column of same-size buttons down the right: Queue (long-press for Time Limit in
                // Automix), autoplay, picture in picture. (Short videos have theirs midway down the right edge, and
                // sideways the queue and picture in picture are in the tray.)
                if !verticalBars && !sideways && mode.form == .long {
                    VStack(spacing: 10) {
                        GlassIconButton(symbol: "list.bullet", label: "Queue",
                                        longPress: canTimeLimit ? toggleTimeLimit : nil) { router.queueShown = true }
                            .disabled(!isLoaded || playback.queue.isEmpty)
                            .modifier(TimeLimitAction(enabled: canTimeLimit, timeLimited: isTimeLimited, minutes: app.timeLimitMinutes, action: toggleTimeLimit))
                        mixButtons
                        if playback.canStartPip {
                            GlassIconButton(symbol: "pip.enter", label: "Picture in Picture") { playback.startPip() }
                        }
                    }
                }
            }
            // Top lists and Watch Later keep a way to rebuild. The open mixes have none: they build a fresh queue at
            // launch and whenever they open after another queue.
            if let build, !mode.isOpenMix, !verticalBars {
                Button {
                    playback.start(build(), mode: mode)
                } label: {
                    Label(mode.topLimit == nil ? "Refresh" : "New List", systemImage: "arrow.clockwise")
                }
                .buttonStyle(GlassChipStyle(selected: false))
                .disabled(nothingUnplayed && !mode.isBookmarks)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    /// Long videos' autoplay. (Automix's Time Limit is a long press on the title or the queue button.)
    @ViewBuilder private var mixButtons: some View {
        if mode.form == .long {
            ExternalDisplayButton()
            AutoplayButton(form: .long)
        }
    }

    /// New List or Refresh for the lists, as toolbar items down the side. (Automix's Time Limit is a long press on the
    /// title, or the queue sheet's button.)
    @ViewBuilder private var sideMixItems: some View {
        if let build {
            if !mode.isOpenMix {
                Button { playback.start(build(), mode: mode) } label: {
                    Label(mode.topLimit == nil ? "Refresh" : "New List", systemImage: "arrow.clockwise")
                }
                .disabled(nothingUnplayed && !mode.isBookmarks)
            }
        }
        // Short videos' autoplay is in the overflow menu (SideToolbar).
        if mode.form == .long { AutoplayItem(form: .long) }
    }

    private var title: String {
        switch mode {
        case .automix(let c, _): [app.category(c)?.name, "Automix"].compactMap { $0 }.joined(separator: " ")
        case .top(let c, _): [app.category(c)?.name, "Top \(PlaybackMode.topCount(c))"].compactMap { $0 }.joined(separator: " ")
        case .watchLater, .longWatchLater: "Watch Later"
        case .bookmarks, .longBookmarks: "Bookmarks"
        case .creator(let u): app.library(u)?.creator.displayName ?? "@\(creatorHandle(u))"
        case .longCreator(let u): app.library(u, form: .long)?.creator.displayName ?? "@\(creatorHandle(u))"
        case .latest(let c): [app.category(c)?.name, "Latest"].compactMap { $0 }.joined(separator: " ")
        case .longAutomix(let c, _): [app.category(c)?.name, "Automix"].compactMap { $0 }.joined(separator: " ")
        case .vineAutomix: "Vine Automix"
        }
    }

    private var emptyText: String {
        if case .latest = mode { return "No unwatched long videos. Check back after the next sync." }
        if case .top = mode { return "No unwatched videos right now. Check back after the next sync." }
        if mode == .watchLater || mode == .longWatchLater { return "Nothing saved. Use the Watch Later button in the player to set a video aside for later." }
        if mode.isBookmarks { return "No bookmarks. Use the bookmark button in the player to keep a video; bookmarked videos stay out of Automix and aren't deleted automatically." }
        return "No unwatched videos. Automix alternates between creators' unwatched videos. Check back after the next sync."
    }

    // MARK: Bottom

    /// Under a long video upright (and below the fold of a partly folded iPhone Duo): a seek bar with the time either
    /// side, then back 10 seconds, play or pause and ahead 10 seconds, with full screen at the right.
    private func transport(_ video: Video) -> some View {
        let length = video.duration ?? 0
        return VStack(spacing: 8) {
            if length > 0 {
                ScrubBar(length: length)
                HStack {
                    Text(formatClock(playback.position))
                    Spacer()
                    Text("-" + formatClock(max(0, length - playback.position)))
                }
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
            }
            HStack(spacing: 48) {
                Button { playback.seek(to: max(0, playback.position - 10)) } label: {
                    Image(systemName: "gobackward.10")
                }
                .accessibilityLabel("Back 10 seconds")
                Button { playback.togglePlayPause() } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 44))
                        .frame(width: 56, height: 56)
                }
                .disabled(playback.finished)
                .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
                Button { playback.seek(to: length > 0 ? min(length, playback.position + 10) : playback.position + 10) } label: {
                    Image(systemName: "goforward.10")
                }
                .accessibilityLabel("Ahead 10 seconds")
            }
            .font(.system(size: 28, weight: .medium))
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                if let enterLongFullscreen {
                    Button { enterLongFullscreen() } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 20, weight: .medium))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Full Screen")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    /// The creator, title, description and buttons. `tabletop`: below the fold of a partly folded iPhone Duo, with room
    /// for more of the description and no fade over the video.
    private func bottomPanel(_ video: Video, tabletop: Bool = false) -> some View {
        // Short videos: the video's buttons stand midway down the right edge instead (see shortBody).
        let column = !video.isLong && !verticalBars
        return VStack(alignment: .leading, spacing: 10) {
            details(video, tabletop: tabletop)
            // Long videos scrub in the stock player's own controls.
            if let length = video.duration, length > 0, !video.isLong {
                ScrubBar(length: length)
            }
            if !verticalBars && !column { controls(video) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, tabletop ? 0 : 40)
        .padding(.bottom, 8)
        .background {
            if !tabletop {
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            }
        }
        .onChange(of: video.id) { playback.captionExpanded = false }
    }

    private func details(_ video: Video, tabletop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(username: video.creator, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.library(video.creator, form: video.isLong ? .long : .short)?.creator.displayName
                         ?? "@\(creatorHandle(video.creator))").font(.headline)
                    Text(playback.positionLabel(video, mode: mode)).font(.caption).foregroundStyle(.white.opacity(0.7))
                }
                SuggestedFollowButton(creatorKey: video.creator)
                Spacer(minLength: 0)
                if let views = video.viewCount {
                    VStack(spacing: 2) {
                        Image(systemName: "eye")
                        Text(views.formatted(.number.notation(.compactName)))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(views.formatted(.number.notation(.compactName))) views")
                }
            }
            // Long videos: the title, then the description (tap for more).
            if video.isLong, let title = video.title, !title.isEmpty {
                Text(title).font(.headline).lineLimit(2)
            }
            let text = video.isLong ? (video.details ?? "") : video.caption
            if !text.isEmpty {
                Text(text)
                    .font(.subheadline)
                    .lineLimit(playback.captionExpanded ? 12 : tabletop ? 6 : 2)
                    .onTapGesture { withAnimation(.snappy) { playback.captionExpanded.toggle() } }
            }
        }
    }

    /// Short videos' buttons: speed, Watch Later and bookmark, then More with the queue (and Time Limit for Automix),
    /// clear mode and the video's other buttons.
    private func videoButtons(_ video: Video) -> some View {
        ShortVideoButtons(video: video) {
            Button { router.queueShown = true } label: { Label("Queue", systemImage: "list.bullet") }
                .disabled(!isLoaded || playback.queue.isEmpty)
            if canTimeLimit {
                Button(action: toggleTimeLimit) {
                    Label(isTimeLimited ? "End Time Limit" : "Time Limit: \(app.timeLimitMinutes) Minutes",
                          systemImage: isTimeLimited ? "timer.circle.fill" : "timer")
                }
            }
            // Clear mode: hide everything over the video until it's tapped.
            Button { playback.clearMode.toggle() } label: {
                Label(playback.clearMode ? "Keep Controls Up" : "Clear Mode", systemImage: playback.clearMode ? "eye" : "eye.slash")
            }
            Divider()
        }
    }

    private func controls(_ video: Video) -> some View {
        let played = app.isPlayed(video)
        return HStack(spacing: 22) {
            Button {
                app.setPlayed(video, !played)
            } label: {
                Image(systemName: played ? "checkmark.circle.fill" : "circle")
            }
            .accessibilityLabel(played ? "Watched. Mark as unwatched" : "Mark as watched")
            Spacer()
            Button { playback.cycleSpeed() } label: {
                Text(formatSpeed(playback.shownSpeed)).font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 34)
            }
            .accessibilityLabel("Playback speed \(formatSpeed(playback.shownSpeed))")
            .speedLock(playback.speedLocked)
            WatchLaterControl(video: video) { Image(systemName: $0) }
            BookmarkButton(video: video)
            VideoShareControl(video: video) { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Share")
        }
        .font(.title2)
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

}
private struct QueueSheet: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    let mode: PlaybackMode
    var timeLimited = false
    /// Automix: start or end a time-limited mix.
    var toggleTimeLimit: (() -> Void)?

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    // Long videos: the autoplay switch at the top of Up Next.
                    if mode.form == .long {
                        Toggle("Autoplay", isOn: $app.autoplayLong)
                    }
                    ForEach(Array(playback.queue.enumerated()), id: \.element.id) { index, video in
                        Button {
                            playback.play(at: index)
                            dismiss()
                        } label: {
                            let showCreator = mode.creatorUsername == nil
                            if video.isLong {
                                LongVideoRow(video: video, isCurrent: playback.current?.id == video.id, showCreator: showCreator)
                            } else {
                                VideoRow(video: video, isCurrent: playback.current?.id == video.id, showCreator: showCreator)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(video.id)
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    if let id = playback.current?.id { proxy.scrollTo(id, anchor: .center) }
                }
            }
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let toggleTimeLimit {
                    ToolbarItem(placement: .cancellationAction) {
                        TimeLimitToolbarButton(timeLimited: timeLimited) {
                            toggleTimeLimit()
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
