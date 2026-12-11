import AVKit
import SwiftUI

enum SidebarItem: Hashable {
    /// A nil category means all creators; `picked` limits Automix or Top to some of the sidebar's cards
    /// (`PlaybackMode.automix`).
    case automix(UUID?, picked: Set<String>? = nil), latest(UUID?), top(UUID?, picked: Set<String>? = nil)
    case creator(String), watchLater, bookmarks, ipod, manage
    /// The Vine card's Automix.
    case vineAutomix
}

struct ContentView: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: SidebarItem?
    /// Where the other form's sidebar was, to go back to when switching between short and long videos.
    @State private var otherSelection: SidebarItem?
    @AppStorage("otherCreatorsExpanded") private var otherCreatorsExpanded = true
    @AppStorage("vineExpanded") private var vineExpanded = true
    @AppStorage("suggestedExpanded") private var suggestedExpanded = true
    @AppStorage("queueHidden") private var queueHidden = false
    @State private var showSync = false
    /// Where the sidebar was before Creators & Downloads, for its button to go back to when nothing is playing.
    @State private var beforeManage: SidebarItem?
    /// Holding Automix or Top (or Option-clicking it): the popover picking which cards it plays from.
    @State private var picking: MixPick?
    /// Curated opens on Automix with its queue listed but nothing playing; picking anything in the sidebar ends that,
    /// and mixes play as soon as they're opened again.
    @State private var holdingLaunchMix = true
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    /// The creator details inspector in Creators & Downloads.
    @AppStorage("creatorInspectorShown") private var creatorInspectorShown = true

    private var form: VideoForm { model.form }

    /// Where the currently loaded video lives in the sidebar (of `playback.form`).
    private var nowPlayingItem: SidebarItem? {
        guard playback.current != nil else { return nil }
        switch playback.mode {
        case .creator(let username): return .creator(username)
        case .automix(let category, let picked): return .automix(category, picked: picked)
        case .latest(let category): return .latest(category)
        case .top(let category, let picked): return .top(category, picked: picked)
        case .watchLater: return .watchLater
        case .bookmarks: return .bookmarks
        case .ipod: return .ipod
        case .vineAutomix: return .vineAutomix
        case nil: return nil
        }
    }

    /// Categories with a card in this form's sidebar: all of them for short videos (an empty one stays as a
    /// collapsed card), only those with a long-video creator for long ones.
    private var shownCategories: [Category] {
        form == .short ? model.categories : model.categories.filter { !model.watchLibraries(.long, in: $0.id).isEmpty }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $selection) {
                Section {
                    mixTiles
                } header: {
                    // Watch Later, Bookmarks and the iPod list as pills at the end of the heading, not a row of their own.
                    HStack {
                        Text("Watch")
                        Spacer()
                        savedPills
                    }
                }
                Section {
                    ForEach(shownCategories) { category in
                        CreatorCard(title: category.name, symbol: category.symbol,
                                    libraries: model.watchLibraries(form, in: category.id),
                                    isExpanded: Binding(get: { !category.collapsed },
                                                        set: { model.setCollapsed(!$0, for: category.id) }),
                                    category: category.id, selection: $selection)
                    }
                    let uncategorized = model.uncategorizedWatchLibraries(form)
                    if !uncategorized.isEmpty {
                        CreatorCard(title: shownCategories.isEmpty ? "All Creators" : "Other Creators", symbol: nil,
                                    libraries: uncategorized,
                                    isExpanded: $otherCreatorsExpanded, selection: $selection)
                    }
                    // The authors of every Vine downloaded, each like a creator.
                    if form == .short, !model.vineLibraries.isEmpty {
                        CreatorCard(title: "Vine", symbol: nil, vineLogo: true, libraries: model.vineLibraries,
                                    isExpanded: $vineExpanded, selection: $selection)
                    }
                    // Creators from the For You and Shorts feeds, while suggestions are on and some are here.
                    if form == .short, !model.suggestedLibraries.isEmpty {
                        CreatorCard(title: "Suggested", symbol: "sparkles", symbolTint: Suggested.pink,
                                    libraries: model.suggestedLibraries, isExpanded: $suggestedExpanded,
                                    mixItem: .automix(nil, picked: [suggestedCard]), mixHelp: "Suggested Automix",
                                    selection: $selection)
                    }
                    // Always the last card.
                    if form == .long, !model.playlistLibraries.isEmpty {
                        PlaylistsCard(playlists: model.playlistLibraries, selection: $selection)
                    }
                } header: {
                    // Edit opens Creators & Downloads, where creators are added and set up (also ⌘0 and the toolbar).
                    HStack {
                        Text("Creators")
                        Spacer()
                        Button(action: toggleManage) {
                            Text(selection == .manage ? "Done" : "Edit")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selection == .manage ? Color.white : Color.accentColor)
                                .padding(.horizontal, 8)
                                .frame(minHeight: 22)
                                .background(selection == .manage ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary),
                                            in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .textCase(nil)
                        .help(selection == .manage ? "Back to the video" : "Creators & Downloads: add creators and set how they download (⌘0)")
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                // The long-video sidebar has its own wordmark (landscape cards).
                LogoView(height: 30, long: form == .long)
                    .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 8)
            }
            .safeAreaBar(edge: .bottom, spacing: 0) { sidebarFooter }
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            .scrollContentBackground(.hidden)
            // A fixed width, so resizing the window only resizes the detail beside it.
            .navigationSplitViewColumnWidth(290)
        } detail: {
            detail
                .frame(minWidth: detailMinWidth)
                .toolbar { windowToolbar }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { detailHeight = $0 }
                .id(selection)  // fresh view (and onAppear) for each queue, e.g. switching between categories
                .id(form)
        }
        // The aurora (or the window blur) behind everything, so the floating glass sidebar picks up its colors.
        .background(PaneBackground().ignoresSafeArea())
        .focusedSceneValue(\.windowActions, WindowActions(form: form, go: go, showForm: showForm,
                                                          phoneSync: { showSync = true }, addCreator: addCreator,
                                                          toggleInspector: toggleInspector))
        .suggestedPrompts()
        .onAppear {
            if selection == nil { selection = defaultSelection(form) }
            #if DEBUG
            // Lets a test open a screen without clicking: CURATED_TEST_SELECT=latest, automix, manage or creator:<id>.
            switch ProcessInfo.processInfo.environment["CURATED_TEST_SELECT"] {
            case "latest"?: selection = .latest(nil)
            case "automix"?: selection = .automix(nil)
            case "manage"?: selection = .manage
            case let item? where item.hasPrefix("creator:"): selection = .creator(String(item.dropFirst(8)))
            default: break
            }
            // CURATED_TEST_THEN_MANAGE=1 opens Creators & Downloads a few seconds in (after the selected screen starts
            // playing), to see the sidebar's Now Playing bar.
            if ProcessInfo.processInfo.environment["CURATED_TEST_THEN_MANAGE"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { toggleManage() }
            }
            // CURATED_TEST_PICK_OLDER=<creator id> opens that creator's older-videos picker.
            if let id = ProcessInfo.processInfo.environment["CURATED_TEST_PICK_OLDER"],
               let creator = model.config.creators.first(where: { $0.id == id }) {
                model.pickOlderLong(creator)
            }
            // CURATED_TEST_PICK=automix or top opens that mix's category picker.
            switch ProcessInfo.processInfo.environment["CURATED_TEST_PICK"] {
            case "automix"?: picking = .automix
            case "top"?: picking = .top
            default: break
            }
            // CURATED_TEST_PHONE=1 switches to Phone view after a moment.
            if ProcessInfo.processInfo.environment["CURATED_TEST_PHONE"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    if playback.current == nil, let library = model.libraries.first(where: { !$0.videos.isEmpty }) {
                        playback.start(library.videos, mode: .creator(library.id), form: library.form)
                    }
                    PhoneMode.shared.enter(from: NSApp.windows.first { $0.isVisible && $0.contentView != nil },
                                           model: model, playback: playback, toggleTimeLimit: nil)
                }
            }
            // CURATED_TEST_RESET=library or everything runs Delete Library or Reset Everything after a moment. Only for a
            // test run with its own data folder and library, so it can never reach the real ones.
            if let what = ProcessInfo.processInfo.environment["CURATED_TEST_RESET"], Paths.dataDirOverride != nil,
               model.settings.libraryURL.standardizedFileURL != Paths.defaultLibrary.standardizedFileURL {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    if what == "everything" { model.resetEverything(stopping: playback) } else { model.deleteLibrary() }
                }
            }
            // CURATED_TEST_SETTINGS=<pane> opens Settings on that section.
            if ProcessInfo.processInfo.environment["CURATED_TEST_SETTINGS"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { openSettings() }
            }
            // CURATED_TEST_SWITCH_FORM: switches sidebars by itself after 2 seconds, as the Short | Long pill does.
            if ProcessInfo.processInfo.environment["CURATED_TEST_SWITCH_FORM"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { switchForm() }
            }
            // CURATED_TEST_SNAPSHOT=<folder>: after a few seconds, saves each window as a PNG there (works without
            // screen recording, e.g. with the display asleep).
            if let folder = ProcessInfo.processInfo.environment["CURATED_TEST_SNAPSHOT"] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { saveWindowSnapshots(to: folder) }
            }
            #endif
        }
        // Here rather than in Creators & Downloads, since a creator's gallery opens it too.
        .sheet(isPresented: Binding(get: { model.longPick?.shown ?? false }, set: { if !$0 { model.closeLongPick() } })) {
            LongPickerView()
        }
        .onChange(of: playback.closedVideos) { holdingLaunchMix = true }
        .onChange(of: playback.syncedVideoLoads) {
            if form == .long, let nowPlayingItem { selection = nowPlayingItem }
        }
        .onChange(of: selection) { old, new in
            // The first selection is the one made at launch.
            if old != nil { holdingLaunchMix = false }
            // Picking a creator from a mix shows their videos, even if the mix had its queue hidden.
            if case .creator? = new {
                if case .creator? = old {} else { queueHidden = false }
            }
        }
        .onChange(of: model.categories) { _, categories in
            // Leave a deleted category's queue.
            switch selection {
            case .automix(let id?, _), .latest(let id?), .top(let id?, _):
                if !categories.contains(where: { $0.id == id }) { selection = defaultSelection(form) }
            default: break
            }
        }
    }

    /// The mixes as tiles, as on iOS: Automix and Top 15, or for long videos Latest and Automix. The open one is filled
    /// with its color. Holding Automix or Top (or Option-clicking it) picks which cards it plays from. One untagged
    /// list row, so its buttons handle selection instead of the List.
    private var mixTiles: some View {
        HStack(spacing: 8) {
            switch form {
            case .short:
                let unplayed = model.unplayedCount(in: nil, form: .short)
                mixTile(.automix(nil), symbol: "shuffle", tint: .logoRed, title: "Automix",
                        subtitle: unplayed > 0 ? "\(unplayed) unwatched" : "All caught up", pick: .automix)
                mixTile(.top(nil), symbol: "star.fill", tint: .topTint,
                        title: "Top \(PlaybackMode.topCount(nil, form: .short))", subtitle: "Most viewed", pick: .top)
            case .long:
                let unwatched = model.latestVideos(in: nil).count
                mixTile(.latest(nil), symbol: "clock", tint: .logoRed, title: "Latest",
                        subtitle: unwatched > 0 ? "\(unwatched) unwatched" : "All caught up", pick: nil)
                mixTile(.automix(nil), symbol: "shuffle", tint: .topTint, title: "Automix", subtitle: "Mixed creators",
                        pick: .automix)
            }
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)
    }

    private func mixTile(_ item: SidebarItem, symbol: String, tint: Color, title: String, subtitle: String,
                         pick: MixPick?) -> some View {
        // The launch mix isn't filled in until it's clicked (or anything else is picked).
        MixTile(symbol: symbol, tint: tint, title: title, subtitle: subtitle,
                selected: selection == item && !holdingLaunchMix,
                hold: pick.map { pick in { picking = pick } }) { startMix(item) }
            .popover(isPresented: Binding(get: { pick != nil && picking == pick }, set: { if !$0 { picking = nil } }),
                     arrowEdge: .trailing) {
                if let pick {
                    MixPicker(pick: pick, form: form) { picked in
                        picking = nil
                        startMix(pick == .top ? .top(nil, picked: picked) : .automix(nil, picked: picked))
                    }
                }
            }
    }

    /// Watch Later, Bookmarks and the iPod list as pills with their counts, as on iOS, each while something
    /// is saved (or its list is open, so the selection doesn't vanish mid-list). Clicking one lists its videos in a
    /// popover; picking one plays that list from there.
    @ViewBuilder private var savedPills: some View {
        let laterCount = model.watchLaterVideos(form).count
        let bookmarkCount = model.bookmarkedVideos(form).count
        let ipodVideos = model.ipodVideos(form)
        let showLater = laterCount > 0 || selection == .watchLater
        let showBookmarks = bookmarkCount > 0 || selection == .bookmarks
        let showIPod = !ipodVideos.isEmpty || selection == .ipod
        if showLater || showBookmarks || showIPod {
            HStack(spacing: 4) {
                if showLater {
                    SavedButton(symbol: "arrowshape.bounce.forward", title: "Watch Later", videos: model.watchLaterVideos(form),
                                selected: selection == .watchLater) { playSaved(.watchLater, $0, at: $1) }
                }
                if showBookmarks {
                    SavedButton(symbol: "bookmark.fill", title: "Bookmarks", videos: model.bookmarkedVideos(form),
                                selected: selection == .bookmarks) { playSaved(.bookmarks, $0, at: $1) }
                }
                if showIPod {
                    SavedButton(symbol: "ipod", title: "On iPod", videos: ipodVideos,
                                selected: selection == .ipod,
                                actions: [SavedListAction(title: "Mark All as Watched", symbol: "eye") {
                                              model.setPlayed(ipodVideos, true)
                                          },
                                          SavedListAction(title: "Clear List", symbol: "xmark.circle", destructive: true) {
                                              model.clearIPodList(form)
                                          }]) { playSaved(.ipod, $0, at: $1) }
                }
            }
            .textCase(nil)
        }
    }

    /// A video picked from Watch Later or Bookmarks: plays that list from there, with the list beside the player.
    private func playSaved(_ item: SidebarItem, _ videos: [Video], at index: Int) {
        holdingLaunchMix = false
        playback.start(videos, at: index, mode: item == .bookmarks ? .bookmarks : item == .ipod ? .ipod : .watchLater, form: form)
        selection = item
    }

    /// The queue behind a mix in the sidebar.
    private func queue(for item: SidebarItem) -> [Video] {
        let videos = mixVideos(item)
        if case .latest = item { return videos }  // Already in its own order (AppModel.latestVideos).
        return form == .long ? model.handPickedFirst(videos) : videos
    }

    private func mixVideos(_ item: SidebarItem) -> [Video] {
        switch item {
        case .automix(let categoryID, let picked):
            // Bookmarked videos are kept for their own list, not mixed in.
            Library.automixQueue(picked.map { model.automixLibraries(form, picked: $0) } ?? model.automixLibraries(form, in: categoryID),
                                 excluding: model.played.union(model.bookmarkedIDs))
        case .vineAutomix:
            Library.automixQueue(model.vineLibraries, excluding: model.played.union(model.bookmarkedIDs))
        case .latest(let categoryID):
            model.latestVideos(in: categoryID)
        case .top(let categoryID, let picked):
            Library.topQueue(picked.map { model.mixLibraries(form, picked: $0) } ?? model.mixLibraries(form, in: categoryID),
                             excluding: model.played, count: PlaybackMode.topCount(categoryID, form: form))
        case .watchLater: model.watchLaterVideos(form)
        case .bookmarks: model.bookmarkedVideos(form)
        case .ipod: model.ipodVideos(form)
        case .creator, .manage: []
        }
    }

    /// Opens a mix with a new queue, even when it's the one already playing (Now Playing carries on instead).
    private func startMix(_ item: SidebarItem) {
        let mode: PlaybackMode
        switch item {
        case .automix(let c, let p): mode = .automix(c, picked: p)
        case .top(let c, let p): mode = .top(c, picked: p)
        // Latest opens as a gallery, like a creator's; a video picked there plays the list from it.
        default:
            holdingLaunchMix = false
            selection = item
            return
        }
        holdingLaunchMix = false
        playback.start(queue(for: item), mode: mode, form: form)
        selection = item
    }

    private func defaultSelection(_ form: VideoForm) -> SidebarItem {
        switch form {
        case .short: (model.libraries + model.vineLibraries).contains { !$0.videos.isEmpty } ? .automix(nil) : .manage
        case .long: .latest(nil)
        }
    }

    /// Selects `item` in `form`'s sidebar, switching sidebars first if needed.
    private func show(_ item: SidebarItem, in newForm: VideoForm) {
        if newForm != form {
            otherSelection = selection
            model.form = newForm
        }
        selection = item
    }

    /// Swaps between the short and long sidebars, back to wherever the other one was.
    private func switchForm() {
        let newForm: VideoForm = form == .short ? .long : .short
        // The long video last playing on any device is ready to go, rather than Latest starting by itself.
        if newForm == .long, playback.loadSyncedVideo(switching: true), let nowPlayingItem {
            holdingLaunchMix = false
            show(nowPlayingItem, in: newForm)
            return
        }
        show(otherSelection ?? defaultSelection(newForm), in: newForm)
    }

    /// Short or Long from the toolbar's switch or the View menu. From Creators & Downloads the same kind goes back to
    /// what's playing (or where the sidebar was), as its button does; the other kind switches sidebars from there.
    private func showForm(_ newForm: VideoForm) {
        if selection == .manage {
            let back = beforeManage.flatMap { $0 == .manage ? nil : $0 }
            if newForm == form {
                if nowPlayingItem != nil, playback.form == form { showNowPlaying() } else { selection = back ?? defaultSelection(form) }
                return
            }
            // Leave Creators & Downloads first, so switching back to this kind returns to where it was.
            selection = back ?? defaultSelection(form)
        }
        if newForm != form { switchForm() }
    }

    private func showNowPlaying() {
        if let nowPlayingItem { show(nowPlayingItem, in: playback.form) }
    }

    /// Floating at the bottom of the sidebar, only while there's something to show: the Now Playing bar while a video
    /// is loaded and another screen is open, and while a download or an iPod export runs, its progress and Stop.
    private var sidebarFooter: some View {
        let nowPlayingHere = nowPlayingItem != nil && selection == nowPlayingItem && form == playback.form
        return VStack(spacing: 0) {
            if nowPlayingItem != nil && !nowPlayingHere {
                Divider()
                SidebarNowPlaying(show: showNowPlaying)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if model.isDownloading {
                Divider()
                SidebarDownloadBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if IPodExporter.shared.isRunning {
                Divider()
                SidebarIPodBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.isDownloading)
        .animation(.easeOut(duration: 0.25), value: nowPlayingHere)
    }

    /// Creators & Downloads' button: opens it, or from it goes back to what's playing, or else where the sidebar was.
    private func toggleManage() {
        guard selection == .manage else {
            beforeManage = selection
            selection = .manage
            return
        }
        if nowPlayingItem != nil {
            showNowPlaying()
        } else {
            selection = beforeManage.flatMap { $0 == .manage ? nil : $0 } ?? defaultSelection(form)
        }
    }

    // MARK: Toolbar and menu actions

    /// The window's toolbar, after each screen's own items: the Short | Long switch in the centre; Phone Sync and
    /// Download All on the right; in Creators & Downloads, Add Creator as the one primary action; and last, the
    /// inspector beside a short video (its queue) or Creators & Downloads (the selected creator's details).
    @ToolbarContentBuilder private var windowToolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            FormSwitch(form: form, creators: selection == .manage, dark: colorScheme == .dark) { choice in
                if let choice { showForm(choice) } else { go(.manage) }
            }
                .fixedSize()
            .help("Short or long videos, or Creators & Downloads (⌘1, ⌘2, ⌘0)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            let findable = model.settings.syncEnabled && model.settings.syncDiscoverable
            Button { showSync.toggle() } label: {
                Label {
                    Text("Phone Sync")
                } icon: {
                    // Slashed while phones can't find this Mac (sync off, or hidden); red while USB sync is active.
                    Image(systemName: findable ? "ipad.landscape.and.iphone" : "ipad.landscape.and.iphone.slash")
                        .foregroundStyle(model.usbSyncActive ? Color.red : findable ? Color.accentColor : Color.primary)
                }
            }
            .help(!model.settings.syncEnabled ? "Phone sync is off"
                  : (model.settings.syncDiscoverable ? "Phone sync · discoverable" : "Phone sync · hidden")
                    + (model.usbSyncActive ? " · USB active" : ""))
            .popover(isPresented: $showSync, arrowEdge: .bottom) { SyncPopover() }
            Button(action: model.downloadAll) {
                Label("Download All", systemImage: "arrow.down.circle")
                    .symbolEffect(.pulse, options: .repeating, isActive: model.isDownloading)
            }
            .disabled(model.isDownloading || (model.config.creators.isEmpty && !model.settings.vineEnabled))
            .help(model.isDownloading ? "Downloading… (progress is at the bottom of the sidebar)" : "Download All Now (⇧⌘D)")
        }
        if selection == .manage {
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button(action: addCreator) {
                    Label("Add Creator", systemImage: "plus")
                }
                .buttonStyle(.glassProminent)
                .help("Add a creator or a YouTube playlist (⌘N)")
            }
        }
        if showsInspector {
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button(action: toggleInspector) {
                    Label(selection == .manage ? "Creator Details" : "Queue", systemImage: "sidebar.trailing")
                }
                .help(selection == .manage ? "Show or hide the selected creator's details (⌥⌘I)" : "Show or hide the queue (⌥⌘I)")
            }
        }
    }

    /// Screens with an inspector: Creators & Downloads, and the short-video player (its queue).
    private var showsInspector: Bool {
        switch selection {
        case .manage: true
        case .automix, .top, .vineAutomix, .watchLater, .bookmarks, .ipod, .creator: form == .short
        case .latest, nil: false
        }
    }

    private func toggleInspector() {
        if selection == .manage {
            creatorInspectorShown.toggle()
        } else if showsInspector {
            withAnimation(.snappy(duration: 0.3)) { queueHidden.toggle() }
        }
    }

    private func addCreator() {
        if selection != .manage { beforeManage = selection }
        selection = .manage
        model.addingCreator = true
    }

    /// The Go menu's places, as the sidebar opens them.
    private func go(_ place: GoPlace) {
        switch place {
        case .firstMix: startMix(form == .short ? .automix(nil) : .latest(nil))
        case .secondMix: startMix(form == .short ? .top(nil) : .automix(nil))
        case .watchLater: holdingLaunchMix = false; selection = .watchLater
        case .bookmarks: holdingLaunchMix = false; selection = .bookmarks
        case .manage:
            if selection != .manage { beforeManage = selection }
            selection = .manage
        }
    }

    @State private var detailHeight: CGFloat = 0

    /// Creators & Downloads needs room for a long-video creator's row (1210 wide with the sidebar), and the window
    /// widens to it. The short player needs room for the queue beside it, or with its queue hidden, can narrow to the
    /// video it's playing (never asking for more than with the queue, so a landscape video never widens the window).
    private var detailMinWidth: CGFloat {
        if selection == .manage || selection == nil { return 920 }
        guard form == .short, queueHidden, detailHeight > 0 else { return 640 }
        let aspect = playback.videoAspect ?? 9 / 16
        return min(640, max(240, (detailHeight * aspect).rounded(.up)))
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .automix(let categoryID, let picked):
            let name = model.category(categoryID).map { "\($0.name) " } ?? ""
            QueueView(mode: .automix(categoryID, picked: picked), form: form, title: "\(name)Automix", autoplay: !holdingLaunchMix,
                      emptyText: "No unwatched videos. Automix alternates between creators' unwatched videos — check back after the next download.") {
                queue(for: .automix(categoryID, picked: picked))
            }
        case .vineAutomix:
            QueueView(mode: .vineAutomix, form: .short, title: "Vine Automix",
                      emptyText: "No unwatched Vines. Download more from the Vine row in Creators & Downloads.") {
                queue(for: .vineAutomix)
            }
        case .latest(let categoryID):
            LatestGalleryView(category: categoryID)
        case .top(let categoryID, let picked):
            let name = model.category(categoryID).map { "\($0.name) " } ?? ""
            QueueView(mode: .top(categoryID, picked: picked), form: form,
                      title: "\(name)Top \(PlaybackMode.topCount(categoryID, form: form))",
                      emptyText: "No unwatched videos right now — check back after the next download.") {
                queue(for: .top(categoryID, picked: picked))
            }
        case .watchLater:
            QueueView(mode: .watchLater, form: form, title: "Watch Later",
                      emptyText: "Nothing saved. Use the Watch Later button in the player to set a video aside for later.") {
                queue(for: .watchLater)
            }
        case .bookmarks:
            QueueView(mode: .bookmarks, form: form, title: "Bookmarks",
                      emptyText: "No bookmarks. Use the bookmark button in the player to keep a video; bookmarked videos stay out of Automix and aren't deleted automatically.") {
                queue(for: .bookmarks)
            }
        case .ipod:
            QueueView(mode: .ipod, form: form, title: "On iPod",
                      emptyText: "Nothing exported. Videos you export in Settings > iPod are listed here.") {
                queue(for: .ipod)
            }
        case .creator(let username):
            if let lib = model.library(for: username, form: form) {
                if form == .long { LongCreatorView(library: lib) } else { CreatorWatchView(library: lib) }
            } else {
                ContentUnavailableView("Nothing here", systemImage: "person.crop.circle.badge.questionmark")
            }
        case .manage, nil:
            ManageView()
        }
    }
}

#if DEBUG
/// For tests: each visible window's content as `window-<n>.png` in `folder`.
@MainActor func saveWindowSnapshots(to folder: String) {
    for (i, window) in NSApp.windows.enumerated() where window.isVisible {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("window-\(i).png"))
    }
}
#endif

/// Blurs whatever is behind the window (other windows, the desktop), like Finder's sidebar. Unlike Finder's, it stays
/// blurred when the window isn't in front.
struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Places the Go menu opens. The first two are the sidebar's mix tiles: Automix and Top for short videos, Latest and
/// Automix for long ones.
enum GoPlace { case firstMix, secondMix, watchLater, bookmarks, manage }

/// What the menu bar can ask of the window: going somewhere, switching Short | Long, Phone Sync, Add Creator and the
/// inspector.
struct WindowActions {
    let form: VideoForm
    let go: (GoPlace) -> Void
    let showForm: (VideoForm) -> Void
    let phoneSync: () -> Void
    let addCreator: () -> Void
    let toggleInspector: () -> Void
}

/// What the menu bar's Commands can reach in the window: the rest of their actions live on `Playback`.
extension FocusedValues {
    @Entry var windowActions: WindowActions? = nil
    @Entry var toggleTimeLimitFromMenu: EnvironmentAction? = nil
    @Entry var toggleUpNextFromMenu: EnvironmentAction? = nil
    @Entry var upNextShown: Bool? = nil
}

/// The toolbar's Short | Long | Creators switch: AppKit's segmented control, which (unlike SwiftUI's segmented picker)
/// shows each segment's mark beside its name. Creators opens Creators & Downloads and stays selected while it's open;
/// `select` gets nil for it.
struct FormSwitch: NSViewRepresentable {
    let form: VideoForm
    let creators: Bool
    let dark: Bool
    let select: (VideoForm?) -> Void

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: [" Short", " Long", " Creators"], trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        control.setToolTip("Short videos (⌘1)", forSegment: 0)
        control.setToolTip("Long videos (⌘2)", forSegment: 1)
        control.setToolTip("Creators & Downloads (⌘0)", forSegment: 2)
        control.setImage(NSImage(systemSymbolName: "person.2.fill", accessibilityDescription: nil), forSegment: 2)
        control.setAccessibilityLabel("Videos")
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.select = select
        for (segment, option) in VideoForm.allCases.enumerated() {
            control.setImage(FormMark.image(option, height: 15, dark: dark), forSegment: segment)
            control.setImageScaling(.scaleProportionallyDown, forSegment: segment)
        }
        control.selectedSegment = creators ? 2 : form == .short ? 0 : 1
    }

    func makeCoordinator() -> Coordinator { Coordinator(select: select) }

    final class Coordinator: NSObject {
        var select: (VideoForm?) -> Void
        init(select: @escaping (VideoForm?) -> Void) { self.select = select }

        @objc func changed(_ control: NSSegmentedControl) {
            switch control.selectedSegment {
            case 0: select(.short)
            case 1: select(.long)
            default: select(nil)
            }
        }
    }
}
