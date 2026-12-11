import AVKit
import SwiftUI

struct PlayerPane: View {
    private var playback: Playback { .shared }
    /// Long videos: skip back and ahead in place of previous and next, and AVKit's own full screen.
    var long = false
    @State private var fullScreen = PlayerFullScreen()

    var body: some View {
        // The video fills the pane; who, what and the buttons sit over it, as on the phones and iPhone Duo.
        ZStack {
            Color.black
            if playback.current != nil {
                if long {
                    PlayerView(player: playback.player, fullScreen: fullScreen)
                } else {
                    // Short videos are on a tape: a two-finger swipe moves to the next or previous one.
                    VideoTape(pictureInPicture: fullScreen)
                }
                PlayerControls(long: long, enterFullScreen: long ? fullScreen.enter : nil, pictureInPicture: fullScreen)
            } else {
                VStack(spacing: 14) {
                    LogoView(height: 44, forceDark: true)
                        .opacity(0.55)
                    Text("Pick a video to start watching")
                        .foregroundStyle(.secondary)
                }
            }
            if playback.awaitingNext, let next = playback.upNext {
                UpNextCard(next: next)
            }
            if playback.finished {
                VStack(spacing: 10) {
                    if let minutes = playback.timeLimitMinutes {
                        Image(systemName: "sun.max.fill").font(.system(size: 44)).foregroundStyle(.yellow)
                        Text("Your \(minutes) minutes are up, now enjoy some sunshine!").font(.title2.weight(.semibold))
                        Text("That's the end of your time-limited mix.").foregroundStyle(.secondary)
                    } else if let limit = playback.mode?.topLimit(playback.form) {
                        Image(systemName: "sun.max.fill").font(.system(size: 44)).foregroundStyle(.yellow)
                        Text("You've reached the end, now enjoy some sunshine!").font(.title2.weight(.semibold))
                        Text("That's your \(limit) for now.").foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "checkmark.circle").font(.system(size: 44))
                        Text("You're all caught up").font(.title2.weight(.semibold))
                        Text("No unwatched videos left here.").foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(30)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Radius.panel))
            }
        }
    }
}

/// Everything over the video. At the bottom, who posted it and what it says, over a fade, like the phones. Down the
/// right, the video's buttons in a column, in the iPhone Duo's order. Above the caption, floating glass controls:
/// previous, play/pause and next (in place of AVKit's rewind and fast-forward), a scrubber, mute, picture in picture and full screen,
/// shown while the pointer moves over the video and while it's paused. Clicking the video plays or pauses it.
/// For long videos, skip back and ahead 15 seconds in place of previous and next, like AVKit's full-screen controls,
/// and clear mode, as on Android: nothing over the video until it's clicked, then everything for 3 seconds after the
/// pointer last moves.
struct PlayerControls: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
    @Environment(\.toggleTimeLimit) private var toggleTimeLimit
    var long = false
    /// Puts the video alone into full screen (AVKit's, with its own controls); otherwise the window goes full screen.
    var enterFullScreen: (() -> Void)?
    /// Floats the video in AVKit's picture in picture, so it keeps playing over other apps. Its button is beside
    /// full screen.
    var pictureInPicture: PlayerFullScreen?
    @State private var visible = true
    @State private var hideTask: Task<Void, Never>?
    /// Where the scrubber is being dragged to; the video seeks when it's let go.
    @State private var scrubbing: TimeInterval?
    @State private var muted = false
    @State private var overPanel = false
    /// The caption overlay's height, so the side column can sit above it and the hover controls.
    @State private var infoHeight: CGFloat = 0
    /// Where the controls were dragged to, as their center's fraction of the player's width and height, kept from
    /// video to video and between launches, like QuickTime's; -1 for the default spot, centered above the caption.
    @AppStorage("controlsX") private var savedX = -1.0
    @AppStorage("controlsY") private var savedY = -1.0
    @State private var panelSize = CGSize.zero
    /// The controls' center while they're being dragged, and where it was when the drag began.
    @State private var dragCenter: CGPoint?
    @State private var dragStart: CGPoint?
    /// Clear mode: everything is up after a click on the video, until `revealTask` hides it again.
    @State private var revealed = false
    @State private var revealTask: Task<Void, Never>?

    private var clear: Bool { long && playback.clearMode }
    private var controlsShown: Bool { !clear || revealed }

    /// Room kept for the hover controls (shown or not), so the column doesn't jump when they appear.
    private static let panelRoom: CGFloat = 196
    /// How far the long-video skip buttons jump, as in AVKit's controls.
    private static let skipSeconds: TimeInterval = 15

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    // In clear mode, a click while it's all hidden only brings it back.
                    if controlsShown { playback.togglePlayPause() }
                    if clear { reveal() }
                }
            if controlsShown, let video = playback.current {
                VideoInfoOverlay(video: video)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { infoHeight = $0 }
                    .transition(.opacity)
            }
            if controlsShown, let video = playback.current {
                // Up the right edge, ending above the hover controls so they can sit centered under it.
                VideoSideButtons(video: video)
                    .padding(.trailing, 14)
                    .padding(.top, 12)
                    .padding(.bottom, infoHeight + Self.panelRoom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .transition(.opacity)
            }
            GeometryReader { geo in
                if clear ? revealed || scrubbing != nil || dragCenter != nil
                         : visible || !playback.isPlaying || scrubbing != nil || dragCenter != nil {
                    panel
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { panelSize = $0 }
                        .position(dragCenter ?? panelCenter(in: geo.size))
                        .gesture(move(in: geo.size))
                        .transition(.opacity)
                }
            }
        }
        .onContinuousHover { phase in
            // In clear mode, moving the pointer only keeps things up once a click has brought them back.
            if clear {
                if case .active = phase, revealed { reveal() }
                return
            }
            switch phase {
            case .active: show()
            case .ended: hideSoon(after: 0.4)
            }
        }
        .onAppear {
            muted = playback.player.isMuted
            hideSoon(after: 2.5)
        }
        .animation(.easeOut(duration: 0.2), value: visible)
        .animation(.easeOut(duration: 0.2), value: controlsShown)
    }

    private var duration: TimeInterval {
        let item = playback.player.currentItem?.duration.seconds
        return playback.current.flatMap { model.duration(of: $0) } ?? (item?.isFinite == true ? item! : 0)
    }

    private var panel: some View {
        let time = scrubbing ?? playback.currentTime
        return VStack(spacing: 8) {
            HStack(spacing: 22) {
                Button {
                    muted.toggle()
                    playback.player.isMuted = muted
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 22)
                }
                .help(muted ? "Unmute" : "Mute")
                Spacer()
                if long {
                    Button { skip(-Self.skipSeconds) } label: { Image(systemName: "gobackward.15") }
                        .help("Back 15 seconds")
                } else {
                    Button { playback.previous() } label: { Image(systemName: "backward.end.fill") }
                        .disabled(!playback.hasPrevious)
                        .help("Previous (⌘←)")
                }
                Button { playback.togglePlayPause() } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 26))
                        .frame(width: 30)
                }
                .disabled(playback.finished)
                .help(playback.isPlaying ? "Pause" : "Play")
                if long {
                    Button { skip(Self.skipSeconds) } label: { Image(systemName: "goforward.15") }
                        .disabled(playback.finished)
                        .help("Ahead 15 seconds")
                } else {
                    Button { playback.next() } label: { Image(systemName: "forward.end.fill") }
                        .disabled(playback.finished)
                        .help("Next (⌘→)")
                }
                Spacer()
                // Short videos keep Phone View up here; long videos have it in the row under the scrubber.
                if !long { phoneViewButton }
                if let pictureInPicture {
                    Button(action: pictureInPicture.togglePictureInPicture) {
                        Image(systemName: pictureInPicture.inPictureInPicture ? "pip.exit" : "pip.enter").frame(width: 22)
                    }
                    .help(pictureInPicture.inPictureInPicture ? "Exit Picture in Picture" : "Picture in Picture")
                }
                Button { if let enterFullScreen { enterFullScreen() } else { NSApp.keyWindow?.toggleFullScreen(nil) } } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 22)
                }
                .help("Full Screen")
            }
            .font(.system(size: 17))
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                Text(formatClock(time)).frame(minWidth: 40, alignment: .trailing)
                Slider(
                    value: Binding(get: { min(time, max(duration, 0.1)) }, set: { scrubbing = $0 }),
                    in: 0...max(duration, 0.1)
                ) { editing in
                    if !editing, let target = scrubbing {
                        playback.seek(to: target)
                        scrubbing = nil
                    }
                    if !editing, clear { reveal() }
                }
                .controlSize(.small)
                Text("-" + formatClock(max(0, duration - time))).frame(minWidth: 44, alignment: .leading)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            if long { longExtras }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 420)
        .glassPanel()
        .environment(\.colorScheme, .dark)  // Over the video, like AVKit's own controls.
        .onHover { inside in
            // Stays up while the pointer is on it.
            overPanel = inside
            if clear {
                if !inside && revealed { reveal() }
            } else if inside { visible = true } else { hideSoon(after: 2.5) }
        }
        .padding(.horizontal, 16)
    }

    /// Phone view: the window steps aside for a floating phone playing the same queue.
    private var phoneViewButton: some View {
        Button {
            PhoneMode.shared.enter(from: NSApp.keyWindow, model: model, playback: playback,
                                   toggleTimeLimit: toggleTimeLimit)
        } label: {
            Image(systemName: "iphone").frame(width: 22)
        }
        .help("Phone View")
    }

    /// Long videos: a row under the scrubber with Phone View, QuickTime Player and clear mode.
    private var longExtras: some View {
        HStack(spacing: 30) {
            phoneViewButton
            if let video = playback.current {
                // Hands the file to QuickTime Player, pausing here (and saving the spot) so the two don't both play.
                Button {
                    playback.player.pause()
                    playback.savePosition()
                    if let quickTime = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.QuickTimePlayerX") {
                        NSWorkspace.shared.open([video.url], withApplicationAt: quickTime,
                                                configuration: NSWorkspace.OpenConfiguration())
                    } else {
                        NSWorkspace.shared.open(video.url)
                    }
                } label: {
                    Image(systemName: "arrow.up.forward.app").frame(width: 22)
                }
                .help("Open in QuickTime Player")
            }
            // Turning it on clears the screen straight away; off brings everything back.
            Button {
                playback.clearMode.toggle()
                revealed = false
                revealTask?.cancel()
                if !playback.clearMode { show() }
            } label: {
                // Shows what a click does, as on Android: a clear screen to clear it, the controls over it to keep them.
                ClearModeGlyph(overlaid: playback.clearMode).frame(width: 22)
            }
            .help(playback.clearMode ? "Clear mode is on: click the video to bring the controls back. Click to keep them up"
                                     : "Clear Mode: hide everything over the video until you click it")
        }
        .font(.system(size: 15))
        .buttonStyle(.plain)
        .padding(.top, 2)
    }

    /// Where the controls sit: where they were dragged to, kept inside the player, or centered above the caption.
    private func panelCenter(in size: CGSize) -> CGPoint {
        guard savedX >= 0, savedY >= 0 else {
            return CGPoint(x: size.width / 2, y: size.height - infoHeight - 10 - panelSize.height / 2)
        }
        return clamped(CGPoint(x: savedX * size.width, y: savedY * size.height), in: size)
    }

    private func clamped(_ point: CGPoint, in size: CGSize) -> CGPoint {
        let halfWidth = panelSize.width / 2, halfHeight = panelSize.height / 2
        return CGPoint(x: min(max(point.x, halfWidth), max(halfWidth, size.width - halfWidth)),
                       y: min(max(point.y, halfHeight + 8), max(halfHeight + 8, size.height - halfHeight - 8)))
    }

    /// Dragging the controls by their background moves them anywhere over the video, like the system's floating
    /// controls. Double-clicking them puts them back above the caption.
    private func move(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                let start = dragStart ?? panelCenter(in: size)
                dragStart = start
                dragCenter = clamped(CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height),
                                     in: size)
            }
            .onEnded { _ in
                if let dragCenter, size.width > 0, size.height > 0 {
                    savedX = dragCenter.x / size.width
                    savedY = dragCenter.y / size.height
                }
                dragCenter = nil
                dragStart = nil
                if clear { reveal() } else { hideSoon(after: 2.5) }
            }
            .simultaneously(with: TapGesture(count: 2).onEnded {
                withAnimation(.easeOut(duration: 0.2)) {
                    savedX = -1
                    savedY = -1
                }
            })
    }

    private func skip(_ seconds: TimeInterval) {
        playback.seek(to: min(max(0, playback.currentTime + seconds), max(0, duration - 1)))
        show()
    }

    private func show() {
        if clear {
            if revealed { reveal() }
            return
        }
        visible = true
        hideSoon(after: 2.5)
    }

    /// Clear mode: brings everything up, then hides it 3 seconds on (unless the pointer's on the controls by then).
    private func reveal() {
        revealed = true
        revealTask?.cancel()
        revealTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled && !overPanel && scrubbing == nil { revealed = false }
        }
    }

    private func hideSoon(after seconds: Double) {
        #if DEBUG
        // CURATED_TEST_CONTROLS=1 keeps the controls up, for snapshots.
        if ProcessInfo.processInfo.environment["CURATED_TEST_CONTROLS"] != nil { return }
        #endif
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled && !overPanel { visible = false }
        }
    }
}

/// Clear mode's button: a laptop with a clear screen, or with a bar over its screen like the controls over a video.
struct ClearModeGlyph: View {
    let overlaid: Bool

    var body: some View {
        Image(systemName: "laptopcomputer")
            .overlay(alignment: .top) {
                if overlaid {
                    RoundedRectangle(cornerRadius: 1)
                        .frame(width: 13, height: 3)
                        .padding(.top, 8)
                }
            }
    }
}

/// Avatar, name, when (or where in the mix), views and the caption, over a fade at the bottom of the video.
struct VideoInfoOverlay: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
    let video: Video

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if let lib = model.library(for: video.creator, form: video.form) {
                    AvatarView(library: lib, size: 36)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.library(for: video.creator, form: video.form)?.displayName ?? "@\(video.creator)")
                        .font(.headline)
                    HStack(spacing: 8) {
                        Text(video.date, format: .dateTime.month().day().hour().minute())
                        if let (text, symbol) = modeLabel { Label(text, systemImage: symbol) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if let views = video.viewCount {
                    VStack(spacing: 2) {
                        Image(systemName: "eye")
                        Text(views.formatted(.number.notation(.compactName)))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                    .help("\(views.formatted()) views")
                }
            }
            if video.form == .long && !video.title.isEmpty {
                Text(video.title).font(.title3.weight(.semibold)).lineLimit(2)
            }
            let text = video.form == .long ? video.details : video.caption
            if !text.isEmpty {
                ScrollView {
                    Text(text).font(.callout).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 60)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 40)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }

    private var modeLabel: (String, String)? {
        guard let i = playback.index else { return nil }
        let position = "\(i + 1) of \(playback.queue.count)"
        if let minutes = playback.timeLimitMinutes { return ("\(minutes)-min mix · \(position)", "timer") }
        switch playback.mode {
        case .automix?: return ("Automix", "shuffle")
        case .vineAutomix?: return ("Vine Automix", "shuffle")
        case .latest?: return ("Latest · \(position)", "clock")
        case .watchLater?: return (position, "arrowshape.bounce.forward")
        case .bookmarks?: return (position, "bookmark")
        case .ipod?: return (position, "ipod")
        case .top?: return (position, "star")
        default: return nil
        }
    }
}

extension EnvironmentValues {
    /// Turns the loaded Automix's time limit on or off; nil where there's no time limit (Top lists, creators).
    @Entry var toggleTimeLimit: EnvironmentAction? = nil
    /// Shows or hides the Up Next panel; set for long videos, whose queue slides up from the bottom.
    @Entry var toggleUpNext: EnvironmentAction? = nil
}

/// An action handed down through the environment. Closures can't be compared, so a bare closure would update every
/// view reading it on each change; this compares by `id` instead, which should be whatever the closure captures that
/// can change while the view stays put (`@State` doesn't count: the closure reads it when it runs).
struct EnvironmentAction: Equatable {
    var id: AnyHashable = 0
    let run: () -> Void

    func callAsFunction() { run() }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// The player's buttons in a column down the right of the video, in the iPhone Duo's order: at the top, show or hide
/// the queue and (in Automix) Time Limit; at the bottom, share, speed, then Watch Later, bookmark and played together.
struct VideoSideButtons: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
    @Environment(\.toggleTimeLimit) private var toggleTimeLimit
    @Environment(\.toggleUpNext) private var toggleUpNext
    let video: Video

    var body: some View {
        VStack(spacing: 12) {
            // In the main window the queue is the toolbar's inspector button; long videos and Phone mode keep Up Next here.
            if let toggleUpNext {
                Button { toggleUpNext() } label: { circleIcon("list.bullet") }
                    .glassCircle()
                    .help("Up Next")
            }
            if video.form == .short {
                let on = playback.autoplayShort
                Button { playback.autoplayShort.toggle() } label: {
                    AutoplayGlyph(on: on, size: 20)
                        .frame(width: Self.circleSize, height: Self.circleSize)
                        .contentShape(Circle())
                }
                // The glyph alone shows which: an arrow with a dashed stem while on, slashed while off.
                .glassCircle()
                .help(on ? "Autoplay is on: the next video starts when this one ends. Click to play each video on a loop instead"
                         : "Autoplay is off: each video plays on a loop. Click to go on to the next video when one ends")
                .accessibilityLabel(on ? "Autoplay is on" : "Autoplay is off")
            }
            if video.form == .long {
                let on = playback.autoplayLong
                Button { playback.autoplayLong.toggle() } label: { circleIcon("play.square.stack") }
                    .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .glassCircle(tint: on ? .accentColor : nil)
                    .help(on ? "Autoplay is on: the next video starts when this one ends. Click to turn it off"
                             : "Autoplay is off: playback stops at the end of each video. Click to turn it on")
            }
            if let toggleTimeLimit {
                let timeLimited = playback.timeLimitMinutes != nil
                Button { toggleTimeLimit() } label: { circleIcon("timer") }
                    .foregroundStyle(timeLimited ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .glassCircle(tint: timeLimited ? .accentColor : nil)
                    .disabled(!timeLimited && (model.libraries + model.vineLibraries).allSatisfy { model.unplayedCount($0) == 0 })
                    .help(timeLimited
                          ? "Turn off the time limit and go back to the full Automix"
                          : "Time Limit: a fresh mix of about \(model.settings.timeLimitMinutes) minutes, then it stops")
            }
            Spacer(minLength: 12)
            ShareLink(item: video.url) { circleIcon("square.and.arrow.up") }
                .glassCircle()
                .help("Share this video")
            Button { playback.cycleSpeed() } label: {
                Text(playback.shownSpeed == 1 ? "1×" : playback.shownSpeed == 2 ? "2×" : "1.5×")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: Self.circleSize, height: Self.circleSize)
                    .contentShape(Circle())
            }
            .disabled(playback.speedLocked)
            .opacity(playback.speedLocked ? 0.55 : 1)
            .glassCircle()
            .help(playback.speedLocked ? "This category always plays at 1×. Your speed comes back on the next video" : "Playback speed: 1×, 1.5× or 2×")
            VStack(spacing: 4) {
                let saved = model.isSavedForLater(video)
                Button { playback.toggleWatchLater() } label: { icon(saved ? "arrowshape.bounce.forward.fill" : "arrowshape.bounce.forward") }
                    .disabled(playback.finished && !saved)
                    .help(saved ? "In Watch Later. Click to take it off the list (⌘L)"
                                : "Watch Later: save this video and move on without marking it watched (⌘L)")
                Button { playback.toggleBookmark() } label: {
                    icon(model.isBookmarked(video) ? "bookmark.fill" : "bookmark")
                }
                .help(model.isBookmarked(video)
                      ? "Bookmarked: kept out of Automix and never deleted automatically. Click to remove (⌘B)"
                      : "Bookmark: keep this video out of Automix and never delete it automatically (⌘B)")
                Button { model.setPlayed(video, !model.isPlayed(video)) } label: {
                    icon(model.isPlayed(video) ? "checkmark.circle.fill" : "circle")
                }
                .help(model.isPlayed(video) ? "Watched — click to mark unwatched" : "Mark as watched")
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .glassCapsule()
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17))
            .frame(width: 22, height: 30)
            .contentShape(Rectangle())
    }

    static let circleSize: CGFloat = 42

    /// A button on its own: a circle, where the paired ones share a pill.
    private func circleIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17))
            .frame(width: Self.circleSize, height: Self.circleSize)
            .contentShape(Circle())
    }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    /// Lets the video go into AVKit's own full screen and picture in picture (long videos).
    var fullScreen: PlayerFullScreen?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        // PlayerControls draws the controls, with previous and next where AVKit has rewind and fast-forward.
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = fullScreen != nil
        fullScreen?.view = view
        view.delegate = fullScreen
        view.pictureInPictureDelegate = fullScreen
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

/// AVKit's full screen for a PlayerView: just the video, with AVKit's Liquid Glass controls (15-second skips, a
/// scrubber, picture in picture). AVKit only puts its controls there for a view that has controls, so the view gets
/// the inline style for the trip and goes back to none (ours) on the way out.
@Observable
final class PlayerFullScreen: NSObject, AVPlayerViewDelegate, AVPlayerViewPictureInPictureDelegate {
    @ObservationIgnored weak var view: AVPlayerView?
    /// Whether the video is out in its picture-in-picture window, for the button to bring it back.
    private(set) var inPictureInPicture = false

    /// `enterFullScreen:` isn't in AVPlayerView's header, so it falls back to the window's full screen if it goes.
    func enter() {
        let selector = NSSelectorFromString("enterFullScreen:")
        guard let view, view.responds(to: selector) else {
            NSApp.keyWindow?.toggleFullScreen(nil)
            return
        }
        view.controlsStyle = .inline
        view.perform(selector, with: nil)
    }

    func playerViewDidExitFullScreen(_ playerView: AVPlayerView) {
        playerView.controlsStyle = .none
    }

    /// AVPlayerView keeps its picture-in-picture controller private and only starts it from its own button, which
    /// our controls replace, so this asks the controller directly (or presses the hidden button). Closing the
    /// floating window puts the video back in the player.
    func togglePictureInPicture() {
        guard let view else { return }
        let getter = NSSelectorFromString("pictureInPictureController")
        if view.responds(to: getter),
           let controller = view.perform(getter)?.takeUnretainedValue() as? AVPictureInPictureController {
            if controller.isPictureInPictureActive { controller.stopPictureInPicture() } else { controller.startPictureInPicture() }
            return
        }
        let selector = NSSelectorFromString("pictureInPictureButtonTapped:")
        if view.responds(to: selector) { view.perform(selector, with: nil) }
    }

    func playerViewWillStartPicture(inPicture playerView: AVPlayerView) { inPictureInPicture = true }
    func playerViewDidStopPicture(inPicture playerView: AVPlayerView) { inPictureInPicture = false }

    /// Closing the floating window with its "back" button puts the video back in the player, which is still there.
    func playerView(_ playerView: AVPlayerView,
                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        NSApp.activate()
        playerView.window?.makeKeyAndOrderFront(nil)
        completionHandler(true)
    }
}
