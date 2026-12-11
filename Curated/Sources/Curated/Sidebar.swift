import AVKit
import SwiftUI

struct SidebarNowPlaying: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
    let show: () -> Void

    var body: some View {
        if let video = playback.current {
            let long = video.form == .long
            HStack(alignment: .top, spacing: 10) {
                Button(action: show) {
                    LivePlayerView(player: playback.player)
                        .frame(width: long ? 148 : 56, height: long ? 84 : 100)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Go to Now Playing")
                VStack(alignment: .leading, spacing: 2) {
                    Button(action: show) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.library(for: video.creator, form: video.form)?.displayName ?? "@\(video.creator)")
                                .font(.callout.weight(.semibold))
                                .lineLimit(1)
                            Text(video.caption.isEmpty ? "No caption" : video.caption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(long ? 2 : 3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Go to Now Playing")
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        Button { playback.previous() } label: { control("backward.end.fill", size: 13) }
                            .disabled(!playback.hasPrevious)
                            .help("Previous video")
                        Button { playback.togglePlayPause() } label: {
                            control(playback.isPlaying ? "pause.fill" : "play.fill", size: 17)
                        }
                        .disabled(playback.finished)
                        .help(playback.isPlaying ? "Pause" : "Play")
                        Button { playback.next() } label: { control("forward.end.fill", size: 13) }
                            .disabled(playback.finished)
                            .help("Next video")
                    }
                    .buttonStyle(.borderless)
                }
                .frame(height: long ? 84 : 100)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func control(_ symbol: String, size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size))
            .frame(width: 28, height: 26)
            .contentShape(Rectangle())
    }
}

/// A second, live picture of the playing video (an AVPlayerLayer on Playback's player), filling its frame. It never
/// takes clicks, so the button around it does.
struct LivePlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> LiveView {
        let view = LiveView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ view: LiveView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    final class LiveView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            layer = playerLayer
        }

        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// The running download, above the sidebar's icon row: a progress bar with Stop beside it, and what it's doing under.
struct SidebarDownloadBar: View {
    private var model: AppModel { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                ProgressView(value: model.downloadProgress ?? 0)
                    .progressViewStyle(.linear)
                    .animation(.easeOut(duration: 0.4), value: model.downloadProgress)
                    .accessibilityLabel("Download progress")
                Button { model.cancelDownloads() } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 16))
                }
                .buttonStyle(.borderless)
                .help("Stop downloading")
                .accessibilityLabel("Stop")
            }
            Text(model.lastActivity ?? "Starting…")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}

/// A category's creators as a collapsible card: a header row with its mixes, then the avatar grid.
/// One untagged list row, so its buttons handle selection instead of the List.
struct CreatorCard: View {
    private var model: AppModel { .shared }
    let title: String
    let symbol: String?
    /// The Vine card shows the Vine V in place of a symbol.
    var vineLogo = false
    var symbolTint: Color? = nil
    let libraries: [CreatorLibrary]
    @Binding var isExpanded: Bool
    /// A card's own Automix button (the Suggested card).
    var mixItem: SidebarItem? = nil
    var mixHelp = "Automix"
    /// For a category: shows its Automix and Top buttons in the header.
    var category: UUID? = nil
    @Binding var selection: SidebarItem?
    /// Also shows creators with nothing new (dimmed). Not saved.
    @State private var showCaughtUp = false
    /// Opened by hand while it has nothing to play; not saved, unlike `isExpanded`.
    @State private var openedWhileEmpty = false

    var body: some View {
        let unplayed = libraries.reduce(0) { $0 + model.unplayedCount($1) }
        // Nothing to play: stays collapsed unless opened here, and goes back to its saved state once videos arrive.
        let expanded = unplayed > 0 ? isExpanded : openedWhileEmpty
        let caughtUp = libraries.filter { model.unplayedCount($0) == 0 }.count
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        if unplayed > 0 { isExpanded.toggle() } else { openedWhileEmpty.toggle() }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 10)
                        if vineLogo {
                            VineGlyph(height: 13).foregroundStyle(.secondary)
                        } else if let symbol {
                            Image(systemName: symbol).foregroundStyle(symbolTint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
                        }
                        Text(title).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                        UnplayedCountCapsule(count: unplayed)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(expanded ? "Collapse" : unplayed > 0 ? "Expand" : "Expand · nothing new to watch")
                HStack(spacing: 0) {
                    caughtUpToggle(count: caughtUp, expanded: expanded, unplayed: unplayed)
                    if vineLogo {
                        SidebarIconButton(symbol: "shuffle", help: "Vine Automix", item: .vineAutomix, selection: $selection)
                    }
                    if let mixItem {
                        SidebarIconButton(symbol: "shuffle", help: mixHelp, item: mixItem, selection: $selection)
                    }
                    // A category's own mixes come from holding (or Option-clicking) the Automix or Top tile.
                }
            }
            if expanded {
                // An empty card has only caught-up creators, so opening it shows them.
                CreatorGrid(libraries: libraries, selection: $selection, showCaughtUp: showCaughtUp || unplayed == 0)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .cardBackground()
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)
    }

    /// Styled like the mix buttons beside it; highlighted while on.
    private func caughtUpToggle(count: Int, expanded: Bool, unplayed: Int) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) {
                showCaughtUp.toggle()
                if showCaughtUp && !expanded {
                    if unplayed > 0 { isExpanded = true } else { openedWhileEmpty = true }
                }
            }
        } label: {
            Image(systemName: "memories")
                .frame(width: 24, height: 20)
                .foregroundStyle(showCaughtUp ? Color.white : Color.secondary)
                .background(showCaughtUp ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: Radius.small))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(count == 0)
        .help(count == 0 ? "Everyone here has something new"
              : showCaughtUp ? "Hide \(count) caught-up creators" : "Show \(count) caught-up creators")
    }
}

/// A section's total unplayed count, in a small capsule beside its title. Hidden at zero.
struct UnplayedCountCapsule: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
                .fixedSize()
                .help("\(count) unwatched")
        }
    }
}

/// A small borderless icon that selects a sidebar item, highlighted while it's selected.
struct SidebarIconButton: View {
    let symbol: String
    let help: String
    let item: SidebarItem
    @Binding var selection: SidebarItem?
    /// nil keeps the symbol's own width, so a row of differently shaped symbols gets even gaps.
    var width: CGFloat? = 24

    var body: some View {
        let selected = selection == item
        Button {
            selection = item
        } label: {
            Image(systemName: symbol)
                .frame(width: width, height: 20)
                .padding(.horizontal, width == nil ? 3 : 0)
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: Radius.small))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

/// Creators with something new, most unplayed first. The caught-up ones follow (dimmed) when `showCaughtUp` is on.
struct CreatorGrid: View {
    private var model: AppModel { .shared }
    let libraries: [CreatorLibrary]
    @Binding var selection: SidebarItem?
    let showCaughtUp: Bool

    var body: some View {
        let counted = libraries.map { (lib: $0, unplayed: model.unplayedCount($0)) }
        let fresh = counted.filter { $0.unplayed > 0 }
            .sorted {
                if $0.unplayed != $1.unplayed { return $0.unplayed > $1.unplayed }
                return $0.lib.displayName.localizedStandardCompare($1.lib.displayName) == .orderedAscending
            }
            .map(\.lib)
        // The selected creator stays in view even when caught up, so the selection never vanishes.
        let caughtUp = counted.filter { $0.unplayed == 0 }.map(\.lib)
            .filter { showCaughtUp || selection == .creator($0.id) }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 4)], spacing: 10) {
            ForEach(fresh + caughtUp) { lib in
                CreatorGridCell(library: lib, size: 44, selected: selection == .creator(lib.id)) {
                    selection = .creator(lib.id)
                }
            }
        }
    }
}

struct CreatorGridCell: View {
    private var model: AppModel { .shared }
    let library: CreatorLibrary
    let size: CGFloat
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let unplayed = model.unplayedCount(library)
        let quiet = unplayed == 0 && !selected && !hovering
        Button(action: action) {
            AvatarView(library: library, size: size)
                .saturation(quiet ? 0 : 1)
                .opacity(quiet ? 0.45 : 1)
                .padding(3)
                .overlay {
                    Circle().stroke(selected ? Color.accentColor : Color.clear, lineWidth: 2.5)
                }
                .overlay(alignment: .topTrailing) {
                    if model.statuses[library.id] == .downloading {
                        ProgressView()
                            .controlSize(.mini)
                            .padding(2)
                            .background(.background, in: Circle())
                    } else {
                        UnplayedBadge(count: unplayed).offset(x: 3, y: -1)
                    }
                }
                .onHover { hovering = $0 }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(library.displayName) · \(unplayed) unwatched · \(library.videos.count) total")
        .accessibilityLabel("\(library.displayName), \(unplayed) unwatched")
        // Not SwiftUI's .contextMenu: the whole card is one sidebar List row, and AppKit gives a right-click to the
        // row, so every cell in a card showed the first cell's menu (and the card highlighted).
        .overlay { CellRightClickMenu(items: menuItems) }
    }

    /// The same items as OpenCreatorButton + MarkAllMenuItems, read when the menu opens.
    private func menuItems() -> [CellRightClickMenu.Item] {
        let creator = library.creator
        var items: [CellRightClickMenu.Item] = []
        if creator.suggested {
            items.append(.init(title: "Add to Creators…") { model.followingSuggested = creator })
        }
        if creator.platform != .vine && !creator.isSuggestions {
            items.append(.init(title: "Open in \(creator.platform.name)") { NSWorkspace.shared.open(creator.profileURL) })
            items.append(.separator)
        }
        let unplayed = model.unplayedCount(library)
        items.append(.init(title: "Mark All as Watched", enabled: unplayed > 0) { model.setPlayed(library.videos, true) })
        items.append(.init(title: "Mark All as Unwatched", enabled: unplayed < library.videos.count) {
            model.setPlayed(library.videos, false)
        })
        return items
    }
}

/// A transparent AppKit layer that only takes right-clicks and control-clicks, showing a menu for just this view.
/// Left clicks and hover pass through to the SwiftUI view beneath.
struct CellRightClickMenu: NSViewRepresentable {
    struct Item {
        var title = ""
        var enabled = true
        var action: () -> Void = {}
        var isSeparator = false
        static let separator = Item(isSeparator: true)
    }

    let items: () -> [Item]

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.items = items }

    final class CatcherView: NSView {
        var items: () -> [Item] = { [] }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let menuClick = event.type == .rightMouseDown || event.type == .rightMouseUp
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            return menuClick ? super.hitTest(point) : nil
        }

        override func mouseDown(with event: NSEvent) {
            if let menu = menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: self) }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for item in items() {
                if item.isSeparator { menu.addItem(.separator()); continue }
                let menuItem = NSMenuItem(title: item.title, action: #selector(ClosureTarget.run), keyEquivalent: "")
                let target = ClosureTarget(item.action)
                menuItem.target = target
                menuItem.representedObject = target  // keeps the target alive while the menu is open
                menuItem.isEnabled = item.enabled
                menu.addItem(menuItem)
            }
            return menu
        }
    }

    final class ClosureTarget: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run() { action() }
    }
}

/// An app-icon-style count on an avatar's corner. Hidden at zero.
struct UnplayedBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 10, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 17, minHeight: 17)
                .background(Color.accentColor, in: Capsule())
                .overlay { Capsule().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5) }
                .fixedSize()
        }
    }
}

/// Holding or right-clicking a creator or playlist: its page on YouTube or TikTok. Vine authors and the Suggestions
/// playlist have none.
struct OpenCreatorButton: View {
    private var model: AppModel { .shared }
    let creator: Creator

    var body: some View {
        if creator.suggested {
            Button("Add to Creators…") { model.followingSuggested = creator }
        }
        if creator.platform != .vine && !creator.isSuggestions {
            Button("Open in \(creator.platform.name)") { NSWorkspace.shared.open(creator.profileURL) }
            Divider()
        }
    }
}

/// Passed the model rather than reading it from the environment: as a toolbar menu's items, they can be rebuilt by the
/// toolbar outside the window's environment (a zoom while a download was updating the model crashed 2.4 (38) with
/// "No Observable object of type AppModel found").
struct MarkAllMenuItems: View {
    let model: AppModel
    let library: CreatorLibrary

    var body: some View {
        Button("Mark All as Watched") { model.setPlayed(library.videos, true) }
            .disabled(model.unplayedCount(library) == 0)
        Button("Mark All as Unwatched") { model.setPlayed(library.videos, false) }
            .disabled(model.unplayedCount(library) == library.videos.count)
    }
}
