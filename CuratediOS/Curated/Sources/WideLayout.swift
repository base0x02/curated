import SwiftUI

extension EnvironmentValues {
    /// The width of the sidebar and queue columns: 340 on an iPad, narrower on iPhone Duo's smaller inner display.
    @Entry var wideColumnWidth: CGFloat = 340
    /// iPhone Duo unfolded in portrait: the sidebar slides out over the player instead of standing beside it.
    @Entry var wideSidebarFloats = false
    /// The floating sidebar's width: over the black bars beside the video, so the category names fit.
    @Entry var floatingSidebarWidth: CGFloat = 420
    /// iPhone Duo unfolded in landscape: the sidebar stays, and the queue slides up from the bottom as on the phone.
    @Entry var wideQueueAsSheet = false
    /// iPhone Duo unfolded in landscape, where iOS sets the status bar down the side of the screen: the system split
    /// view, and the top bars kept level with the camera. Short videos' buttons go in the system toolbar down the side
    /// (the HIG's vertical controls); long videos keep the iPad's buttons over the player.
    @Entry var wideSideToolbar = false
    /// The system's light/dark setting while the window is held in dark mode for the side toolbar (DarkWindow). Nil
    /// otherwise.
    @Entry var systemColorScheme: ColorScheme? = nil
    /// Slides the queue sheet up. Nil while the queue is a column beside the player.
    @Entry var showQueueSheet: ViewAction? = nil
    /// Automix: start or end a time-limited mix, from a long press on the title or the queue button.
    @Entry var toggleTimeLimit: ViewAction? = nil
    /// Slides the floating sidebar out or away. Nil while the sidebar stands beside the player.
    @Entry var toggleSidebar: ViewAction? = nil
}

/// A closure to keep in the environment. Closures can't be compared, so a bare one counts as changed every time its
/// parent updates and redraws every view reading it; two of these are the same if their keys are. Key on any value the
/// closure captures: it may go on running an earlier copy until the key changes. (@State and classes read live.)
struct ViewAction: Equatable {
    private let key: AnyHashable
    private let action: () -> Void

    init(key: AnyHashable = AnyHashable(0), _ action: @escaping () -> Void) {
        self.key = key
        self.action = action
    }

    func callAsFunction() { action() }

    static func == (a: ViewAction, b: ViewAction) -> Bool { a.key == b.key }
}

/// iPad in landscape and unfolded iPhone Duo: the Mac app's window. A sidebar with the mixes and creator cards, and
/// beside it the queue and the player. Portrait iPad (and narrow multitasking windows) use the iPhone layout instead;
/// see RootView.
struct WideLayout: View {
    @Environment(AppState.self) private var app
    @Environment(\.wideColumnWidth) private var columnWidth
    @Environment(\.wideSidebarFloats) private var sidebarFloats
    @Environment(\.floatingSidebarWidth) private var floatingWidth
    @Environment(\.wideSideToolbar) private var sideToolbar
    @Environment(\.colorScheme) private var colorScheme
    @Environment(Playback.self) private var playback
    @Environment(Router.self) private var router
    @Binding var selection: PlaybackMode?
    @State private var sidebarOpen = false
    /// The system's light/dark setting, reported by DarkWindow while the side toolbar holds the window in dark mode.
    @State private var systemScheme: ColorScheme = .light
    @AppStorage("queueHidden") private var queueHidden = false

    var body: some View {
        Group {
            if sidebarFloats {
                floating
            } else if sideToolbar {
                splitView
            } else {
                // Side by side like the Mac window. (The system split view floats its sidebar over the queue on iPad.)
                HStack(spacing: 0) {
                    sidebar
                        .background { AuroraBackground(intensity: 0.65, frameInterval: 1.0 / 20) }
                        // Out to the screen's edge, past the margin iPhone Duo keeps for its rounded corners in
                        // landscape, so the cards sit as far from the left edge as from the right.
                        .ignoresSafeArea(edges: .leading)
                        .frame(width: columnWidth)
                    Divider().ignoresSafeArea()
                    detail
                        .id(selection)  // A fresh view (and onAppear) for each queue, e.g. switching between categories.
                }
            }
        }
        .onChange(of: selection) { setSidebarOpen(false) }
        .onChange(of: router.settingsShown) { _, showing in if showing { setSidebarOpen(false) } }
        .onChange(of: sidebarFloats) { setSidebarOpen(false) }
        .onChange(of: app.categories) { _, categories in
            // Leave a deleted category's queue.
            switch selection {
            case .automix(let id?, _), .top(let id?, _):
                if !categories.contains(where: { $0.id == id }) { selection = .automix(nil) }
            case .latest(let id?), .longAutomix(let id?, _):
                if !categories.contains(where: { $0.id == id }) { selection = .latest(nil) }
            default: break
            }
        }
        // Switching between short and long videos opens the other one's first mix, unless what's selected is already
        // of that form (e.g. coming back to what's playing).
        .onChange(of: app.form) { _, form in
            if selection?.form != form {
                // Long videos: what's loaded, such as the one last playing on another device, or else Latest.
                let loaded = playback.current != nil && playback.mode?.form == .long ? playback.mode : nil
                selection = form == .short ? .automix(nil) : loaded ?? .latest(nil)
            }
        }
        .onChange(of: playback.syncedVideoLoads) {
            if app.form == .long, let mode = playback.mode { selection = mode }
        }
    }

    /// iPhone Duo unfolded in landscape: the system split view, whose detail column gets its toolbar down the side of
    /// the screen (only a split view's detail, or a full-width view, gets vertical bars).
    private var splitView: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            sidebar
                .navigationSplitViewColumnWidth(min: columnWidth, ideal: columnWidth, max: columnWidth)
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(removing: .sidebarToggle)
                // The window is dark (DarkWindow); the sidebar keeps the system's look, background included, since
                // the split view would paint its column from the window.
                .background { AuroraBackground(intensity: 0.65, frameInterval: 1.0 / 20).ignoresSafeArea() }
                .environment(\.colorScheme, systemScheme)
        } detail: {
            detail
                .id(selection)
                .toolbarTitleDisplayMode(.inline)
                .environment(\.systemColorScheme, systemScheme)
        }
        .navigationSplitViewStyle(.balanced)
        .background { DarkWindow(systemScheme: $systemScheme) }
    }

    /// The player full width, with the sidebar sliding out over it as a glass panel. Tapping anywhere else, or the
    /// sidebar button again, slides it away.
    private var floating: some View {
        ZStack(alignment: .topLeading) {
            detail
                .id(selection)
                .environment(\.toggleSidebar, ViewAction { setSidebarOpen(!sidebarOpen) })
            if selection == nil {
                // No queue open, so no top bar with the sidebar button: float one over the player.
                GlassIconButton(symbol: "line.3.horizontal", label: "Show Sidebar") { setSidebarOpen(true) }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            if sidebarOpen {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { setSidebarOpen(false) }
                    .accessibilityLabel("Hide Sidebar")
                    .accessibilityAddTraits(.isButton)
                sidebar
                    .frame(width: floatingWidth)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
                    .glassBackground(in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 20, x: 4)
                    .padding(.leading, 8)
                    .padding(.vertical, 8)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
    }

    private func setSidebarOpen(_ open: Bool) {
        guard sidebarOpen != open else { return }
        withAnimation(.snappy(duration: 0.3)) { sidebarOpen = open }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if app.isSyncing {
                    SyncProgressRow().padding(.horizontal, 6)
                }
                // Watch Later and Bookmarks as small pills at the end of the heading, rather than a row of their own.
                HStack(alignment: .lastTextBaseline) {
                    SidebarSectionTitle("Watch")
                    Spacer()
                    savedPills
                }
                watchSection

                SidebarSectionTitle("Creators").padding(.top, 8)
                if app.form == .long && app.longLibraries.allSatisfy(\.videos.isEmpty) { NoLongVideos() }
                // The long sidebar only shows categories that have a long-video creator.
                let shown = app.categories.filter { app.form == .short || !app.longLibraries(in: $0.id).isEmpty }
                ForEach(shown) { category in
                    CreatorCard(title: category.name, libraries: app.libraries(in: category.id, form: app.form),
                                cardKey: category.id, category: category.id, open: open, selection: selection,
                                avatarSize: 44, form: app.form)
                }
                let others = app.form == .short ? app.uncategorizedLibraries : app.uncategorizedLongLibraries
                if !others.isEmpty {
                    CreatorCard(title: shown.isEmpty ? "All Creators" : "Other Creators", libraries: others,
                                cardKey: "other", category: nil, open: open, selection: selection,
                                avatarSize: 44, form: app.form)
                }
                if app.form == .short && !app.vineLibraries.isEmpty {
                    CreatorCard(title: "Vine", libraries: app.vineLibraries, cardKey: "vine", category: nil, open: open,
                                selection: selection, avatarSize: 44, vine: true)
                }
                // Always the last card.
                if app.form == .long && !app.playlistLibraries.isEmpty {
                    PlaylistsCard(playlists: app.playlistLibraries, open: open, selection: selection)
                }

                LibraryFooter()
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .refreshable {
            if app.pairing != nil { await app.sync() }
        }
        .modifier(SidebarHeader {
            HStack {
                Image(app.logoName)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 28)
                    .accessibilityLabel(app.form == .long ? "Curated, long videos" : "Curated")
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                FormSwitchButton()
                Button { router.settingsShown = true } label: {
                    Image(systemName: "gearshape").font(.title3)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .accessibilityLabel("Settings")
            }
            .padding(.leading, Self.margin)
            .padding(.trailing, Self.margin - 8)
            // iPhone Duo landscape: level with the camera, and so with the clock and Wi-Fi in the side strip, and at
            // least clear of the screen's rounded corner.
            .alignedWithCamera(sideToolbar, margin: sideToolbar ? 24 : 8)
            .padding(.bottom, 10)
        })
    }

    /// The same Automix and Top 15 tiles as Home (Latest and Automix for long videos).
    private var watchSection: some View {
        let long = app.form == .long
        return HStack(spacing: 10) {
                if long {
                    let unwatched = app.latestCount(in: nil)
                    WatchTile(symbol: "clock", tint: .logoRed, title: "Latest",
                              subtitle: unwatched > 0 ? "\(unwatched) unwatched" : "All caught up",
                              selected: selection == .latest(nil)) { open(.latest(nil)) }
                    WatchTile(symbol: "shuffle", tint: .topTint, title: "Automix", subtitle: "Mixed creators",
                              selected: selection == .longAutomix(nil), hold: { router.pick(.longAutomix) }) { startMix(.longAutomix(nil)) }
                } else {
                    let unplayed = app.automixCount(in: nil)
                    WatchTile(symbol: "shuffle", tint: .logoRed, title: "Automix",
                              subtitle: unplayed > 0 ? "\(unplayed) unwatched" : "All caught up",
                              selected: selection == .automix(nil), hold: { router.pick(.automix) }) { startMix(.automix(nil)) }
                    WatchTile(symbol: "star.fill", tint: .topTint, title: "Top \(PlaybackMode.topCountAll)", subtitle: "Most viewed",
                              selected: selection == .top(nil), hold: { router.pick(.top) }) { startMix(.top(nil)) }
                }
        }
    }

    /// Watch Later and Bookmarks, each while something is saved, as pills with their counts. A video picked from one's
    /// list plays that list beside the sidebar.
    @ViewBuilder private var savedPills: some View {
        let long = app.form == .long
        HStack(spacing: 6) {
            if !app.watchLaterVideos(app.form).isEmpty {
                SavedButton(symbol: "arrowshape.bounce.forward", title: "Watch Later",
                            mode: long ? .longWatchLater : .watchLater, onPick: playSaved, compact: true)
            }
            if !app.bookmarkedVideos(app.form).isEmpty {
                SavedButton(symbol: "bookmark.fill", title: "Bookmarks",
                            mode: long ? .longBookmarks : .bookmarks, onPick: playSaved, compact: true)
            }
        }
        .padding(.trailing, WideLayout.margin - 12)
    }

    /// A video picked from Watch Later or Bookmarks: plays that list from there.
    private func playSaved(_ mode: PlaybackMode, _ videos: [Video], _ index: Int) {
        playback.start(videos, at: index, mode: mode)
        selection = mode
    }

    /// Selects a mix with a new queue, even when it's the one already playing.
    private func startMix(_ mode: PlaybackMode) {
        playback.start(Queues.build(mode, app), mode: mode)
        selection = mode
    }

    /// Selects a mix or creator. A creator's videos are picked from the queue, so it comes back if it was hidden.
    private func open(_ mode: PlaybackMode) {
        selection = mode
        if case .creator = mode, queueHidden {
            withAnimation(.snappy(duration: 0.3)) { queueHidden = false }
        }
    }

    /// The sidebar's one left edge: the 12pt outside the cards plus the 14pt inside them.
    static let margin: CGFloat = 26

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        switch selection {
        case .creator(let username)?:
            CreatorDetail(username: username)
        case .longCreator(let username)?:
            LongCreatorDetail(username: username)
        case .latest(let category)?:
            LatestDetail(category: category)
        case let mode?:
            QueueDetail(mode: mode)
        case nil:
            PlayerPane()
        }
    }
}

/// The logo and sync button pinned over the top of the sidebar. Cards scrolling under it blur and fade toward the
/// top of the screen (the system's scroll edge effect); at rest it's the sidebar's own color. Before iOS 26, a
/// frosted band fades in once the list scrolls.
struct SidebarHeader<Header: View>: ViewModifier {
    @ViewBuilder let header: () -> Header

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .top, spacing: 0, content: header)
            .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

private struct SidebarSectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, WideLayout.margin - 12)
            .padding(.top, 4)
    }
}

/// iPhone Duo unfolded in landscape: the player's buttons as system toolbar items, which iOS places down the side of
/// the screen (the HIG's vertical controls). The top bar's group (queue, the mix's own buttons, picture in picture)
/// comes first, then the bottom bar's playback controls, each kept as its own group.
struct SideToolbar<MixItems: View>: ViewModifier {
    @Environment(\.wideSideToolbar) private var wideSideToolbar
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    /// Nil in the wide layout: short videos there (iPhone Duo's inner display in landscape) keep the toolbar down the
    /// side, and long ones have the iPad's buttons over the player. The phone player passes its own.
    var enabled: Bool? = nil
    let showQueue: () -> Void
    @ViewBuilder let mixItems: () -> MixItems

    func body(content: Content) -> some View {
        // Only iPhone Duo (iOS 27.1) puts bars down the side.
        if enabled ?? (wideSideToolbar && !playback.showsLong), #available(iOS 27.1, *) {
            sideToolbar(content)
        } else {
            content
        }
    }

    /// Grouped as Apple's iPhone Duo guidelines ask: navigation (the queue) at the top, then the mix's own items, then
    /// Share, speed, and Watch Later/bookmark/watched, each group spaced by the system rather than by hand. When the bar
    /// runs out of room, Share, speed and picture in picture go to the overflow menu before the queue and the marks.
    /// Short videos keep only speed, Watch Later and bookmark on the bar, with the rest in the system's overflow menu, like
    /// the More button over the other players.
    @available(iOS 27.1, *)
    private func sideToolbar(_ content: Content) -> some View {
        content
            .toolbar {
                if let video = playback.current, !video.isLong {
                    ToolbarItemGroup(placement: .topBarTrailing) { mixItems() }
                        .visibilityPriority(.low)
                    ToolbarItemGroup(placement: .bottomBar) {
                        ExternalDisplayItem()
                        speedItem
                        WatchLaterItem(video: video)
                        bookmarkItem(video)
                    }
                    .visibilityPriority(.high)
                    ToolbarOverflowMenu {
                        Button(action: showQueue) { Label("Queue", systemImage: "list.bullet") }
                        VideoMoreItems(video: video)
                    }
                } else {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button(action: showQueue) { Label("Queue", systemImage: "list.bullet") }
                        ExternalDisplayItem()
                    }
                    .visibilityPriority(.high)
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        mixItems()
                        if playback.canStartPip {
                            Button { playback.startPip() } label: { Label("Picture in Picture", systemImage: "pip.enter") }
                        }
                    }
                    .visibilityPriority(.low)
                    // Share on its own, then the speed, then Watch Later and played together at the bottom.
                    if let video = playback.current {
                        ToolbarItemGroup(placement: .bottomBar) {
                            VideoShareControl(video: video)
                        }
                        .visibilityPriority(.low)
                        ToolbarItemGroup(placement: .bottomBar) { speedItem }
                        ToolbarItemGroup(placement: .bottomBar) { savedItems(video) }
                            .visibilityPriority(.high)
                    }
                }
            }
            .tint(.white)  // White symbols on the dark glass, like the phone player's buttons.
    }

    private var speedItem: some View {
        Button { playback.cycleSpeed() } label: {
            Label { Text("Speed \(formatSpeed(playback.shownSpeed))") } icon: { SpeedGlyph(speed: playback.shownSpeed) }
        }
        .speedLock(playback.speedLocked)
    }

    private func bookmarkItem(_ video: Video) -> some View {
        let bookmarked = app.isBookmarked(video)
        return Button { playback.toggleBookmark() } label: {
            Label(bookmarked ? "Remove Bookmark" : "Bookmark", systemImage: bookmarked ? "bookmark.fill" : "bookmark")
        }
    }

    @ViewBuilder private func savedItems(_ video: Video) -> some View {
        let played = app.isPlayed(video)
        Button { playback.saveForLater() } label: { Label("Watch Later", systemImage: "arrowshape.bounce.forward") }
            .disabled(playback.finished)
        bookmarkItem(video)
        Button { app.setPlayed(video, !played) } label: {
            Label(played ? "Mark as Unwatched" : "Mark as Watched", systemImage: played ? "checkmark.circle.fill" : "circle")
        }
    }
}

/// The speed ("1×", "1.5×", "2×") drawn as a template image, so the toolbar keeps it down the side: a toolbar item
/// whose label is only text, or a custom view, goes back to a horizontal bar.
private struct SpeedGlyph: View {
    let speed: Float
    private static var cache: [String: UIImage] = [:]

    var body: some View {
        Image(uiImage: Self.image(formatSpeed(speed)))
    }

    private static func image(_ text: String) -> UIImage {
        if let cached = cache[text] { return cached }
        let font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
        let size = (text as NSString).size(withAttributes: attributes)
        let image = UIGraphicsImageRenderer(size: CGSize(width: ceil(size.width), height: ceil(size.height))).image { _ in
            (text as NSString).draw(at: .zero, withAttributes: attributes)
        }
        .withRenderingMode(.alwaysTemplate)
        cache[text] = image
        return image
    }
}

/// The queue sliding up from the bottom, as on the phone.
struct QueueListSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.systemColorScheme) private var systemColorScheme
    var timeLimited = false
    /// Automix: start or end a time-limited mix.
    var toggleTimeLimit: (() -> Void)?
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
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
        .environment(\.colorScheme, systemColorScheme ?? colorScheme)
    }
}

/// Applies the Appearance setting to every window, except ones a DarkWindow is holding dark.
@MainActor
enum WindowAppearance {
    static private(set) var style = UIUserInterfaceStyle.unspecified
    static var heldDark = Set<ObjectIdentifier>()
    static let changed = Notification.Name("CuratedAppearanceChanged")

    static func apply(_ newStyle: UIUserInterfaceStyle) {
        style = newStyle
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where !heldDark.contains(ObjectIdentifier(window)) {
                window.overrideUserInterfaceStyle = newStyle
            }
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

/// Holds the window in dark mode while it's on screen. UIKit draws iPhone Duo's toolbar down the side from the
/// window's light/dark setting, which SwiftUI's colorScheme doesn't reach, so in light mode its glass is a gray slab
/// beside the black player. Reports the system's own setting (the scene's, which the window override doesn't change)
/// so the sidebar and sheets can keep it.
struct DarkWindow: UIViewRepresentable {
    /// Optional: the phone player is dark throughout, so it doesn't need the system's setting back.
    var systemScheme: Binding<ColorScheme>?

    func makeUIView(context: Context) -> WindowView {
        let view = WindowView()
        view.onSchemeChange = { systemScheme?.wrappedValue = $0 }
        return view
    }

    func updateUIView(_ view: WindowView, context: Context) {
        view.onSchemeChange = { systemScheme?.wrappedValue = $0 }
    }

    static func dismantleUIView(_ view: WindowView, coordinator: ()) {
        view.restore()
    }

    final class WindowView: UIView {
        var onSchemeChange: ((ColorScheme) -> Void)?
        private weak var darkenedWindow: UIWindow?
        private weak var observedScene: UIWindowScene?
        private var registration: (any UITraitChangeRegistration)?
        private var appearanceObserver: (any NSObjectProtocol)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            restore()
            guard let window, let scene = window.windowScene else { return }
            window.overrideUserInterfaceStyle = .dark
            WindowAppearance.heldDark.insert(ObjectIdentifier(window))
            darkenedWindow = window
            observedScene = scene
            report(scene)
            registration = scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (scene: UIWindowScene, _) in
                self?.report(scene)
            }
            appearanceObserver = NotificationCenter.default.addObserver(forName: WindowAppearance.changed, object: nil, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated {
                    if let scene = self?.observedScene { self?.report(scene) }
                }
            }
        }

        /// The Appearance setting, or the system's when that's set to System.
        private func report(_ scene: UIWindowScene) {
            let style = WindowAppearance.style == .unspecified ? scene.traitCollection.userInterfaceStyle : WindowAppearance.style
            let scheme: ColorScheme = style == .dark ? .dark : .light
            DispatchQueue.main.async { [weak self] in self?.onSchemeChange?(scheme) }
        }

        func restore() {
            if let darkenedWindow {
                WindowAppearance.heldDark.remove(ObjectIdentifier(darkenedWindow))
                darkenedWindow.overrideUserInterfaceStyle = WindowAppearance.style
            }
            darkenedWindow = nil
            if let appearanceObserver { NotificationCenter.default.removeObserver(appearanceObserver) }
            appearanceObserver = nil
            if let registration { observedScene?.unregisterForTraitChanges(registration) }
            registration = nil
        }
    }
}
