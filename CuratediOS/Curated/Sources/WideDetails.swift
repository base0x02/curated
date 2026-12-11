import SwiftUI

/// A mix (Automix, Top, Watch Later) with its list beside the player, like the Mac's QueueView.
struct QueueDetail: View {
    @Environment(AppState.self) private var app
    @Environment(\.wideColumnWidth) private var columnWidth
    @Environment(Playback.self) private var playback
    @Environment(\.wideQueueAsSheet) private var queueAsSheet
    let mode: PlaybackMode
    @AppStorage("queueHidden") private var queueHidden = false
    @State private var showQueue = false

    private var isLoaded: Bool { playback.mode == mode }
    private var isTimeLimited: Bool { isLoaded && playback.timeLimitMinutes != nil }
    private var nothingUnplayed: Bool { app.libraries(in: nil, form: mode.form).allSatisfy { app.unplayedCount($0) == 0 } }

    var body: some View {
        HStack(spacing: 0) {
            PlayerPane()
                .overlay(alignment: .top) {
                    PlayerTopBar(title: title, showSummary: mode.isOpenMix && isLoaded, timeLimited: isTimeLimited) {
                        mixControls
                    }
                    .environment(\.showQueueSheet, queueAsSheet ? ViewAction { showQueue = true } : nil)
                }
            // On the right, as on the Mac, with its toggle at the right of the top bar.
            if !queueHidden && !queueAsSheet {
                Divider()
                queueList.frame(width: columnWidth).transition(.move(edge: .trailing))
            }
        }
        .modifier(SideToolbar(showQueue: { showQueue = true }) { sideMixControls })
        .environment(\.toggleTimeLimit, canTimeLimit ? ViewAction(key: mode, toggleTimeLimit) : nil)
        .sheet(isPresented: $showQueue) {
            QueueListSheet(timeLimited: isTimeLimited, toggleTimeLimit: canTimeLimit ? toggleTimeLimit : nil) { queueList }
        }
        .onAppear {
            // Rebuild if another queue is loaded, or this one was empty (e.g. new videos since).
            if !isLoaded || playback.queue.isEmpty { start() }
        }
    }

    private var queueList: some View {
        QueueList(videos: isLoaded ? playback.queue : [], showCreator: true, emptyText: emptyText) { index in
            playback.play(at: index)
            showQueue = false
        }
    }

    /// As on the phone: New List or Refresh for a list. (Automix's Time Limit is a long press on the title or the queue
    /// button, or the queue sheet's button.)
    @ViewBuilder private var mixControls: some View {
        if !mode.isOpenMix {
            Button { start() } label: {
                Label(mode.topLimit == nil ? "Refresh" : "New List", systemImage: "arrow.clockwise")
            }
            .buttonStyle(GlassChipStyle(selected: false))
            .disabled(nothingUnplayed && !mode.isBookmarks)
        }
        if isLoaded { VideoTopButtons() }
    }

    /// New List or Refresh, as a toolbar item for short videos' toolbar down the side (SideToolbar).
    @ViewBuilder private var sideMixControls: some View {
        if !mode.isOpenMix {
            Button { start() } label: {
                Label(mode.topLimit == nil ? "Refresh" : "New List", systemImage: "arrow.clockwise")
            }
            .disabled(nothingUnplayed && !mode.isBookmarks)
        }
    }

    private var canTimeLimit: Bool { mode.isAutomix && (!nothingUnplayed || isTimeLimited) }

    private func toggleTimeLimit() {
        if isTimeLimited {
            playback.continueWith(Queues.build(mode, app), mode: mode)
        } else {
            let minutes = app.timeLimitMinutes
            playback.start(Queues.limit(Queues.build(mode, app), toSeconds: Double(minutes * 60)),
                           mode: mode, timeLimitMinutes: minutes)
        }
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
        switch mode {
        case .top: "No unwatched videos right now. Check back after the next sync."
        case .latest: "No unwatched long videos. Check back after the next sync."
        case .watchLater, .longWatchLater: "Nothing saved. Use the Watch Later button in the player to set a video aside for later."
        case .bookmarks, .longBookmarks: "No bookmarks. Use the bookmark button in the player to keep a video; bookmarked videos stay out of Automix and aren't deleted automatically."
        default: "No unwatched videos. Automix alternates between creators' unwatched videos. Check back after the next sync."
        }
    }

    private func start() {
        playback.start(Queues.build(mode, app), mode: mode)
    }
}

/// A creator's videos beside the player, like the Mac's CreatorWatchView.
struct CreatorDetail: View {
    @Environment(AppState.self) private var app
    @Environment(\.wideColumnWidth) private var columnWidth
    @Environment(Playback.self) private var playback
    @Environment(\.wideQueueAsSheet) private var queueAsSheet
    let username: String
    @AppStorage("queueHidden") private var queueHidden = false
    @State private var showQueue = false

    private var library: CreatorLibrary? { app.library(username) }
    private var name: String { library?.creator.displayName ?? "@\(creatorHandle(username))" }

    var body: some View {
        HStack(spacing: 0) {
            PlayerPane()
                .overlay(alignment: .top) {
                    PlayerTopBar(title: name, subtitle: library.map { "\(app.unplayedCount($0)) unwatched · \($0.videos.count) total" }) {
                        if let library, !library.videos.isEmpty {
                            Menu {
                                MarkAllButtons(library: library)
                            } label: {
                                Image(systemName: "checkmark.circle")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .glassBackground(in: Circle(), interactive: true)
                            }
                            .accessibilityLabel("Mark All")
                        }
                        if playback.mode == .creator(username) { VideoTopButtons() }
                    }
                    .environment(\.showQueueSheet, queueAsSheet ? ViewAction { showQueue = true } : nil)
                }
            // On the right, as on the Mac, with its toggle at the right of the top bar.
            if !queueHidden && !queueAsSheet {
                Divider()
                queueList.frame(width: columnWidth).transition(.move(edge: .trailing))
            }
        }
        .modifier(SideToolbar(showQueue: { showQueue = true }) {
            if let library, !library.videos.isEmpty {
                Menu { MarkAllButtons(library: library) } label: { Label("Mark All", systemImage: "checkmark.circle") }
            }
        })
        .sheet(isPresented: $showQueue) {
            QueueListSheet { queueList }
        }
        .onAppear {
            // A creator's videos are picked from the list, so it slides up unless one of theirs is already playing.
            if queueAsSheet && playback.mode != .creator(username) { showQueue = true }
        }
    }

    private var queueList: some View {
        QueueList(videos: library?.videos ?? [], showCreator: false,
                  emptyText: "Videos for \(name) appear here after the next sync.") { index in
            if let library { playback.start(library.videos, at: index, mode: .creator(username)) }
            showQueue = false
        }
    }
}

/// A long-video creator or playlist from the sidebar: its gallery, as on the Mac. Picking a video plays it, with the
/// creator's videos beside the player; All Videos (or the video ending, with autoplay off) brings the gallery back.
struct LongCreatorDetail: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    @Environment(\.wideColumnWidth) private var columnWidth
    @Environment(\.wideQueueAsSheet) private var queueAsSheet
    @Environment(\.toggleSidebar) private var toggleSidebar
    @Environment(Router.self) private var router
    let username: String
    @AppStorage("queueHidden") private var queueHidden = false
    @State private var showGallery = true
    @State private var showQueue = false

    private var library: CreatorLibrary? { app.library(username, form: .long) }
    private var mode: PlaybackMode { .longCreator(username) }
    private var isLoaded: Bool { playback.mode == mode && playback.current != nil }
    private var ended: Bool { playback.awaitingNext || playback.finished }

    var body: some View {
        Group {
            if showGallery || !isLoaded {
                gallery
            } else {
                player
            }
        }
        .onAppear {
            // Full screen's Creator's Videos button asks for the gallery.
            showGallery = router.galleryWanted || !(isLoaded && !ended)
            router.galleryWanted = false
        }
        .onChange(of: router.galleryWanted) { _, wanted in
            guard wanted else { return }
            router.galleryWanted = false
            withAnimation(.snappy) { showGallery = true }
        }
        .onChange(of: ended) { _, ended in
            if ended && isLoaded { withAnimation(.snappy) { showGallery = true } }
        }
    }

    private func backToGallery() {
        playback.pause()
        withAnimation(.snappy) { showGallery = true }
    }

    @ViewBuilder private var gallery: some View {
        if let library {
            LongGallery(library: library) { index in
                playback.start(app.longVideos(library), at: index, mode: mode)
                withAnimation(.snappy) { showGallery = false }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                // iPhone Duo in portrait: the sidebar button, as the player's top bar would have it.
                if let toggleSidebar {
                    GlassIconButton(symbol: "line.3.horizontal", label: "Show Sidebar", action: toggleSidebar.callAsFunction)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }
            }
        } else {
            ContentUnavailableView("No Videos Yet", systemImage: "rectangle.stack")
        }
    }

    private var player: some View {
        HStack(spacing: 0) {
            PlayerPane()
                .overlay(alignment: .top) {
                    PlayerTopBar(title: library?.creator.displayName ?? "@\(creatorHandle(username))",
                                 subtitle: library.map { "\(app.unplayedCount($0)) unwatched · \($0.videos.count) videos" },
                                 back: ViewAction(backToGallery)) {
                        VideoTopButtons()
                    }
                    .environment(\.showQueueSheet, queueAsSheet ? ViewAction { showQueue = true } : nil)
                }
            // On the right, as on the Mac, with its toggle at the right of the top bar.
            if !queueHidden && !queueAsSheet {
                Divider()
                queueList.frame(width: columnWidth).transition(.move(edge: .trailing))
            }
        }
        .sheet(isPresented: $showQueue) { QueueListSheet { queueList } }
    }

    private var queueList: some View {
        QueueList(videos: library.map(app.longVideos) ?? [], showCreator: library?.creator.isPlaylist == true,
                  emptyText: "Videos appear here after the next sync.") { index in
            if let library { playback.start(app.longVideos(library), at: index, mode: mode) }
            showQueue = false
        }
    }
}

/// Latest in the wide layout: its gallery beside the sidebar, as a creator's is (LongCreatorDetail). Picking a video
/// plays the list from there with the queue beside it; All Videos goes back to the gallery.
struct LatestDetail: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    @Environment(\.wideColumnWidth) private var columnWidth
    @Environment(\.wideQueueAsSheet) private var queueAsSheet
    @Environment(\.toggleSidebar) private var toggleSidebar
    @Environment(Router.self) private var router
    let category: String?
    @AppStorage("queueHidden") private var queueHidden = false
    @State private var showGallery = true
    @State private var showQueue = false

    private var mode: PlaybackMode { .latest(category) }
    private var isLoaded: Bool { playback.mode == mode && playback.current != nil }
    private var ended: Bool { playback.awaitingNext || playback.finished }

    var body: some View {
        Group {
            if showGallery || !isLoaded {
                gallery
            } else {
                player
            }
        }
        .onAppear {
            // Full screen's Creator's Videos button asks for the gallery.
            showGallery = router.galleryWanted || !(isLoaded && !ended)
            router.galleryWanted = false
        }
        .onChange(of: router.galleryWanted) { _, wanted in
            guard wanted else { return }
            router.galleryWanted = false
            withAnimation(.snappy) { showGallery = true }
        }
        .onChange(of: ended) { _, ended in
            if ended && isLoaded { withAnimation(.snappy) { showGallery = true } }
        }
    }

    private func backToGallery() {
        playback.pause()
        withAnimation(.snappy) { showGallery = true }
    }

    private var gallery: some View {
        LatestGallery(category: category) { videos, index in
            playback.start(videos, at: index, mode: mode)
            withAnimation(.snappy) { showGallery = false }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // iPhone Duo in portrait: the sidebar button, as the player's top bar would have it.
            if let toggleSidebar {
                GlassIconButton(symbol: "line.3.horizontal", label: "Show Sidebar", action: toggleSidebar.callAsFunction)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
    }

    private var player: some View {
        HStack(spacing: 0) {
            PlayerPane()
                .overlay(alignment: .top) {
                    PlayerTopBar(title: LatestGallery.title(category, app),
                                 subtitle: "\(app.latestCount(in: category)) unwatched",
                                 back: ViewAction(backToGallery)) {
                        VideoTopButtons()
                    }
                    .environment(\.showQueueSheet, queueAsSheet ? ViewAction { showQueue = true } : nil)
                }
            // On the right, as on the Mac, with its toggle at the right of the top bar.
            if !queueHidden && !queueAsSheet {
                Divider()
                queueList.frame(width: columnWidth).transition(.move(edge: .trailing))
            }
        }
        .sheet(isPresented: $showQueue) { QueueListSheet { queueList } }
    }

    /// The queue as it was started, so videos watched along the way stay in their place.
    private var queueList: some View {
        QueueList(videos: playback.queue, showCreator: true,
                  emptyText: "New long videos appear here after the next sync.") { index in
            playback.start(playback.queue, at: index, mode: mode)
            showQueue = false
        }
    }
}
