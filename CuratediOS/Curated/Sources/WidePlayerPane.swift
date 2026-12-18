import SwiftUI

/// The player's top bar, over the video: Back to the gallery (long creators and Latest), the title (blue glass while a
/// time-limited mix counts down), then the video's and mix's buttons, and the queue toggle at the right, on the side
/// the queue is, as on the Mac.
struct PlayerTopBar<Trailing: View>: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    @Environment(\.toggleTimeLimit) private var toggleTimeLimit
    @Environment(\.toggleSidebar) private var toggleSidebar
    @Environment(\.wideSideToolbar) private var sideToolbar
    let title: String
    var subtitle: String?
    var showSummary = false
    var timeLimited = false
    /// Back to the gallery the video was picked from.
    var back: ViewAction?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            if let toggleSidebar {
                GlassIconButton(symbol: "line.3.horizontal", label: "Show Sidebar", action: toggleSidebar.callAsFunction)
            }
            if let back {
                GlassIconButton(symbol: "chevron.left", label: "All Videos", action: back.callAsFunction)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).lineLimit(1)
                if showSummary {
                    QueueSummary()
                } else if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.75))
                }
            }
            .foregroundStyle(.white)
            .shadow(radius: timeLimited ? 0 : 4)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .modifier(TimeLimitGlass(active: timeLimited))
            .contentShape(Rectangle())
            .onLongPressGesture { toggleTimeLimit?() }
            .sensoryFeedback(.impact, trigger: playback.timeLimitMinutes)
            .accessibilityElement(children: .combine)
            .modifier(TimeLimitAction(enabled: toggleTimeLimit != nil, timeLimited: timeLimited, minutes: app.timeLimitMinutes,
                                      action: { toggleTimeLimit?() }))
            Spacer()
            // Long videos on iPhone Duo's inner display in landscape too: the same buttons as on iPad. Short videos
            // there have theirs in the toolbar down the side.
            if !(sideToolbar && !playback.showsLong) {
                trailing()
                QueueToggleButton()
            }
        }
        .padding(.horizontal, 16)
        // iPhone Duo landscape: level with the camera, and so with the clock and Wi-Fi in the side strip.
        .alignedWithCamera(sideToolbar)
        .padding(.bottom, 24)
        .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }
}

/// The queue's videos; tap one to play it, long-press for played and Watch Later.
struct QueueList: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let videos: [Video]
    let showCreator: Bool
    let emptyText: String
    let onSelect: (Int) -> Void

    var body: some View {
        if videos.isEmpty {
            ContentUnavailableView {
                Label("No videos", systemImage: "film.stack")
            } description: {
                Text(emptyText)
            }
        } else {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                        Button { onSelect(index) } label: {
                            if video.isLong {
                                LongVideoRow(video: video, isCurrent: playback.current?.id == video.id, showCreator: showCreator)
                            } else {
                                VideoRow(video: video, isCurrent: playback.current?.id == video.id, showCreator: showCreator)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(playback.current?.id == video.id ? Color.accentColor.opacity(0.12) : Color.clear)
                        .contextMenu {
                            if app.isPlayed(video) {
                                Button("Mark as Unwatched", systemImage: "circle") { app.setPlayed(video, false) }
                            } else {
                                Button("Mark as Watched", systemImage: "checkmark.circle") { app.setPlayed(video, true) }
                                if app.isSavedForLater(video) {
                                    Button("Remove from Watch Later", systemImage: "tray.and.arrow.up") { app.setWatchLater([video], false) }
                                } else {
                                    Button("Save to Watch Later", systemImage: "arrowshape.bounce.forward") { app.setWatchLater([video], true) }
                                }
                            }
                            if app.isBookmarked(video) {
                                Button("Remove Bookmark", systemImage: "bookmark.slash") { app.setBookmarked(video, false) }
                            } else {
                                Button("Bookmark", systemImage: "bookmark") { app.setBookmarked(video, true) }
                            }
                        }
                        .id(video.id)
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    if let id = playback.current?.id { proxy.scrollTo(id, anchor: .center) }
                }
                .onChange(of: playback.current?.id) { _, id in
                    if let id, videos.contains(where: { $0.id == id }) {
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
    }
}

/// Shows or hides the list beside the player. Remembered across launches.
struct QueueToggleButton: View {
    @Environment(\.showQueueSheet) private var showQueueSheet
    @Environment(\.toggleTimeLimit) private var toggleTimeLimit
    @AppStorage("queueHidden") private var queueHidden = false

    var body: some View {
        // A long press starts or ends Automix's Time Limit.
        if let showQueueSheet {
            GlassIconButton(symbol: "list.bullet", label: "Queue", longPress: toggleTimeLimit?.callAsFunction, action: showQueueSheet.callAsFunction)
        } else {
            GlassIconButton(symbol: "sidebar.right", label: queueHidden ? "Show Queue" : "Hide Queue", longPress: toggleTimeLimit?.callAsFunction) {
                withAnimation(.snappy(duration: 0.3)) { queueHidden.toggle() }
            }
        }
    }
}

/// The video with the Mac's bar underneath: who and what, the view count, and the controls.
struct PlayerPane: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    @Environment(\.wideSideToolbar) private var sideToolbar
    @Environment(\.enterLongFullscreen) private var enterLongFullscreen
    /// How far the video has been dragged up or down; the controls follow it.
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        if let video = playback.current, video.isLong { longBody(video) } else { shortBody }
    }

    /// A long video: our own player (as on iPhone), whose layer picture in picture uses, both from the bar's button and
    /// on leaving the app; its controls skip 10 seconds and scrub, and full screen is beside Share in the bar. Who, what and
    /// the video's buttons sit underneath rather than over it, so they don't cover its controls.
    private func longBody(_ video: Video) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black.ignoresSafeArea()
                LongVideoPlayer(fullscreen: false, showsFullscreenButton: false) { enterLongFullscreen?() }
            }
            // Room for the top bar laid over the pane (title, queue and the mix's buttons).
            .padding(.top, 64)
            bar(video)
                .ignoresSafeArea(edges: sideToolbar ? .bottom : [])
        }
        .background { Color.black.ignoresSafeArea() }
        .background { keyboardShortcuts }
        .environment(\.colorScheme, .dark)
    }

    private var shortBody: some View {
        VStack(spacing: 0) {
            ZStack {
                // Out to every edge of the screen (behind the home indicator, the status bar and iPhone Duo's toolbar
                // down the side), so no strip of the app's background shows around the video.
                Color.black.ignoresSafeArea()
                if playback.current != nil {
                    VideoBackdrop(playback: playback)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    SwipeableVideo(dragOffset: $dragOffset)
                        .clipped()  // The video sliding in stays inside the pane.
                        // Full height, under the status bar and home indicator, like the phone player: only the
                        // controls and caption need the safe area.
                        .ignoresSafeArea(edges: .vertical)
                    if !playback.onExternalDisplay && !playback.isPlaying && !playback.finished && !playback.awaitingNext {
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
                } else {
                    VStack(spacing: 14) {
                        Image(app.logoName)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 44)
                            .opacity(0.55)
                        Text("Pick a video to start watching")
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .environment(\.colorScheme, .dark)
                }
                if playback.finished { FinishedCard() }
                if playback.awaitingNext, let next = playback.upNext { UpNextCard(next: next) }
            }
            .background { keyboardShortcuts }
            // Laid over the video like the full-screen player's controls, not in a panel below it.
            .overlay(alignment: .bottom) {
                if let video = playback.current {
                    bar(video)
                        .offset(y: dragOffset)
                        // iPhone Duo landscape: down past the safe area, level with the bottom of the side toolbar.
                        .ignoresSafeArea(edges: sideToolbar ? .bottom : [])
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// Who and when, the caption, progress and the controls, over a fade at the bottom of the video.
    private func bar(_ video: Video) -> some View {
        let played = app.isPlayed(video)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(username: video.creator, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.library(video.creator, form: video.isLong ? .long : .short)?.creator.displayName
                         ?? "@\(creatorHandle(video.creator))")
                        .font(.headline)
                    HStack(spacing: 6) {
                        Text(video.date, format: .relative(presentation: .named))
                        if let label = modeLabel {
                            Text("·")
                            Label(label.text, systemImage: label.symbol)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                }
                .lineLimit(1)
                SuggestedFollowButton(creatorKey: video.creator)
                Spacer(minLength: 8)
                if let views = video.viewCount {
                    VStack(spacing: 2) {
                        Image(systemName: "eye")
                        Text(views.formatted(.number.notation(.compactName)))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                    }
                    .fixedSize()
                    .foregroundStyle(.white.opacity(0.85))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(views.formatted(.number.notation(.compactName))) views")
                }
            }
            // Long videos: the title, then the description.
            if video.isLong, let title = video.title, !title.isEmpty {
                Text(title).font(.headline).lineLimit(2)
            }
            let text = video.isLong ? (video.details ?? "") : video.caption
            if !text.isEmpty {
                Text(text)
                    .font(.subheadline)
                    .lineLimit(2)
            }
            // Long videos scrub in the stock player's own controls.
            if let length = video.duration, length > 0, !video.isLong {
                ScrubBar(length: length)
            }
            // Short videos' buttons are in the top bar (VideoTopButtons).
            if video.isLong { controls(video, played: played) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 40)
        .padding(.bottom, sideToolbar ? 31 : 12)  // 31 from the screen's edge, as the side toolbar is.
        .background(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    /// Space, ⌘← and ⌘→ for a hardware keyboard, now that the transport buttons are the video's tap and swipe.
    private var keyboardShortcuts: some View {
        ZStack {
            Button("Play or Pause") { playback.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(playback.current == nil || playback.finished)
            Button("Previous") { playback.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(!playback.hasPrevious)
            Button("Skip") { playback.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(playback.current == nil || playback.finished)
            // ⌘L: save for later and skip, like a tap on Watch Later.
            Button("Watch Later") { playback.saveForLater() }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(playback.current == nil || playback.finished)
            Button("Bookmark") { playback.toggleBookmark() }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(playback.current == nil)
        }
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// A long video's played, Watch Later, share and full screen. (Speed, autoplay, picture in picture and bookmark are
    /// in the top bar.)
    private func controls(_ video: Video, played: Bool) -> some View {
        HStack(spacing: 22) {
            Button { app.setPlayed(video, !played) } label: {
                Image(systemName: played ? "checkmark.circle.fill" : "circle")
            }
            .accessibilityLabel(played ? "Watched. Mark as unwatched" : "Mark as watched")
            Spacer()
            WatchLaterControl(video: video) { Image(systemName: $0) }
            VideoShareControl(video: video) { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Share")
            if video.isLong, let enterLongFullscreen {
                Button { enterLongFullscreen() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .keyboardShortcut("f", modifiers: .command)
                    .accessibilityLabel("Full Screen")
            }
        }
        .font(.title2)
        .buttonStyle(.plain)
    }

    private var modeLabel: (text: String, symbol: String)? {
        let i = playback.index ?? 0
        if let minutes = playback.timeLimitMinutes { return ("\(minutes)-min mix · \(i + 1) of \(playback.queue.count)", "timer") }
        switch playback.mode {
        case .automix?, .longAutomix?: return ("Automix", "shuffle")
        case .vineAutomix?: return ("Vine Automix", "shuffle")
        case .latest?: return ("Latest · \(i + 1) of \(playback.queue.count)", "clock")
        case .watchLater?, .longWatchLater?: return ("\(i + 1) of \(playback.queue.count)", "arrowshape.bounce.forward")
        case .bookmarks?, .longBookmarks?: return ("\(i + 1) of \(playback.queue.count)", "bookmark")
        case .top?: return ("\(i + 1) of \(playback.queue.count)", "star")
        default: return nil
        }
    }
}

/// The playing video's buttons in the top bar: short videos' speed, Watch Later, bookmark and More; long videos' speed,
/// autoplay, picture in picture and bookmark.
struct VideoTopButtons: View {
    @Environment(Playback.self) private var playback

    var body: some View {
        if let video = playback.current {
            if video.isLong {
                LongVideoButtons(video: video)
            } else {
                ShortVideoButtons(video: video, axis: .horizontal)
            }
        }
    }
}

extension Playback {
    /// A long video is loaded (the wide layout's player shows the long-video buttons).
    var showsLong: Bool { current?.isLong == true }
}
