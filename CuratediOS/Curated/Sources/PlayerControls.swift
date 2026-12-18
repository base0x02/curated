import SwiftUI

extension Playback {
    /// When the video is from and where it is in the queue: "2 days ago · Automix", "Latest · 3 of 12".
    func positionLabel(_ video: Video, mode: PlaybackMode) -> String {
        let i = index ?? 0
        var parts = [video.date.formatted(.relative(presentation: .named))]
        if let minutes = timeLimitMinutes {
            parts.append("\(minutes)-min mix · \(i + 1) of \(queue.count)")
        } else if mode == .vineAutomix {
            parts.append("Vine Automix")
        } else if mode.isAnyAutomix {
            parts.append("Automix")
        } else if case .latest = mode {
            parts.append("Latest · \(i + 1) of \(queue.count)")
        } else if mode.topLimit != nil || mode.creatorUsername == nil {
            parts.append("\(i + 1) of \(queue.count)")
        }
        return parts.joined(separator: " · ")
    }
}
/// "12 unwatched · 23:41 left". Its own view so the ticking clock only redraws this.
struct QueueSummary: View {
    @Environment(Playback.self) private var playback

    var body: some View {
        Group {
            if playback.timeLimitMinutes != nil {
                // A time-limited mix counts down to its end.
                if playback.finished {
                    Text("Time's up")
                } else {
                    Text("\(playback.unwatched.count) unwatched · \(formatClock(playback.secondsUntilEnd)) left")
                        .contentTransition(.numericText(countsDown: true))
                }
            } else {
                Text("\(playback.unwatched.count) unwatched · \(formatClock(playback.unwatchedSecondsLeft)) left")
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.white.opacity(playback.timeLimitMinutes != nil ? 0.95 : 0.75))
    }
}
/// The blue glass behind the title while a time-limited mix runs.
struct TimeLimitGlass: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.glassBackground(in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous), tint: .accentColor.opacity(0.6))
        } else {
            content
        }
    }
}
/// The end of the queue: the sunshine panel after a time-limited or Top mix or a creator's videos, filling the space
/// it's given; otherwise a "You're all caught up" card.
struct FinishedCard: View {
    @Environment(Playback.self) private var playback

    var body: some View {
        if let minutes = playback.timeLimitMinutes {
            SunshinePanel(headline: "Your \(minutes) minutes are up")
        } else if playback.endsInSunshine {
            SunshinePanel(headline: "You've reached the end")
        } else {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle").font(.system(size: 48))
                Text("You're all caught up").font(.title2.weight(.semibold))
                Text("No unwatched videos left here.").foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(28)
            .glassBackground(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .padding(32)
        }
    }
}
/// The queue sheet's Time Limit: the timer alone, on the left of the Done row; filled while a time-limited mix runs.
struct TimeLimitToolbarButton: View {
    let timeLimited: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: timeLimited ? "timer.circle.fill" : "timer")
        }
        .accessibilityLabel(timeLimited ? "End the time-limited mix" : "Time Limit")
        .accessibilityAddTraits(timeLimited ? .isSelected : [])
    }
}
struct GlassIconButton: View {
    let symbol: String
    let label: String
    var tint: Color?
    /// An image from the asset catalog in place of `symbol` (a template, drawn like a symbol).
    var asset: String?
    /// A second action on a long press (then a tap and a long press are told apart, which a Button can't do).
    var longPress: (() -> Void)?
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if let longPress {
            glyph
                .contentShape(Circle())
                .onTapGesture(perform: action)
                .onLongPressGesture(perform: longPress)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(label)
        } else {
            Button(action: action) { glyph }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        }
    }

    private var glyph: some View {
        Group {
            if let asset {
                Image(asset).resizable().scaledToFit().frame(width: 20, height: 20)
            } else {
                Image(systemName: symbol)
            }
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.45))
        .frame(width: 40, height: 40)
        .glassBackground(in: Circle(), interactive: true, tint: tint)
    }
}
/// Time Limit as a VoiceOver action, for the long presses that start and end it.
struct TimeLimitAction: ViewModifier {
    let enabled: Bool
    let timeLimited: Bool
    let minutes: Int
    let action: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: timeLimited ? "End the time-limited mix" : "Time Limit: a \(minutes)-minute mix", action)
        } else {
            content
        }
    }
}
/// Autoplay for short or long videos, with the same glyph for both: an arrow with a dashed stem while it's on, slashed
/// while it's off. Short videos with it off play on a loop; long ones stop at the end with an Up Next card.
struct AutoplayButton: View {
    @Environment(AppState.self) private var app
    let form: VideoForm
    /// Called on a tap as well (full screen keeps its controls up).
    var touched: () -> Void = {}

    var body: some View {
        let on = form == .short ? app.autoplayShort : app.autoplayLong
        GlassIconButton(symbol: "", label: "", asset: on ? "AutoplayOn" : "AutoplayOff") {
            touched()
            if form == .short { app.autoplayShort.toggle() } else { app.autoplayLong.toggle() }
        }
        .accessibilityLabel(on ? "Autoplay is on" : form == .short ? "Autoplay is off, videos loop" : "Autoplay is off")
        .accessibilityHint(on ? (form == .short ? "Plays each video on a loop" : "Stops at the end of each video")
                              : "Goes on to the next video when one ends")
    }
}
/// The same, as a toolbar item (iPhone Duo's side toolbars), with a title for the overflow menu.
struct AutoplayItem: View {
    @Environment(AppState.self) private var app
    let form: VideoForm

    var body: some View {
        let on = form == .short ? app.autoplayShort : app.autoplayLong
        Button {
            if form == .short { app.autoplayShort.toggle() } else { app.autoplayLong.toggle() }
        } label: {
            Label { Text(on ? "Autoplay is on" : "Autoplay is off") } icon: { Image(on ? "AutoplayOn" : "AutoplayOff") }
        }
    }
}
/// The speed in a glass circle; a tap goes to the next speed.
struct SpeedCycleButton: View {
    @Environment(Playback.self) private var playback

    var body: some View {
        Button { playback.cycleSpeed() } label: {
            Text(formatSpeed(playback.shownSpeed))
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .glassBackground(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Playback speed \(formatSpeed(playback.shownSpeed))")
        .speedLock(playback.speedLocked)
    }
}
/// The speed in a glass circle, opening a menu of speeds (long videos).
struct SpeedMenuButton: View {
    @Environment(Playback.self) private var playback
    var size: CGFloat = 40

    var body: some View {
        Menu {
            Picker("Playback Speed", selection: Binding(get: { playback.shownSpeed }, set: { playback.setSpeed($0) })) {
                ForEach(Playback.speeds, id: \.self) { Text(formatSpeed($0)).tag($0) }
            }
        } label: {
            Text(formatSpeed(playback.shownSpeed))
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel("Playback speed \(formatSpeed(playback.shownSpeed))")
        .speedLock(playback.speedLocked)
    }
}
/// The bookmark in a glass circle, filled while the video is bookmarked.
struct GlassBookmarkButton: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let video: Video
    var touched: () -> Void = {}

    var body: some View {
        let bookmarked = app.isBookmarked(video)
        GlassIconButton(symbol: bookmarked ? "bookmark.fill" : "bookmark", label: bookmarked ? "Bookmarked. Remove bookmark" : "Bookmark") {
            touched()
            playback.toggleBookmark()
        }
    }
}
/// A short video's buttons over the player: speed, Watch Later and bookmark, then More with the rest (`extra` first, then
/// autoplay, watched, Share and picture in picture). The same on iPhone, iPad and iPhone Duo.
struct ShortVideoButtons<Extra: View>: View {
    let video: Video
    var axis: Axis = .vertical
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            ExternalDisplayButton()
            SpeedCycleButton()
            WatchLaterControl(video: video) { symbol in
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassBackground(in: Circle(), interactive: true)
            }
            GlassBookmarkButton(video: video)
            Menu {
                extra()
                VideoMoreItems(video: video)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassBackground(in: Circle(), interactive: true)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("More")
        }
    }
}
extension ShortVideoButtons where Extra == EmptyView {
    init(video: Video, axis: Axis = .vertical) {
        self.init(video: video, axis: axis) { EmptyView() }
    }
}
/// The More menu's items for a short video: autoplay, watched, Share and picture in picture.
struct VideoMoreItems: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let video: Video

    var body: some View {
        AutoplayItem(form: .short)
        let played = app.isPlayed(video)
        Button { app.setPlayed(video, !played) } label: {
            Label(played ? "Mark as Unwatched" : "Mark as Watched", systemImage: played ? "checkmark.circle.fill" : "circle")
        }
        VideoShareControl(video: video)
        if playback.canStartPip {
            Button { playback.startPip() } label: { Label("Picture in Picture", systemImage: "pip.enter") }
        }
    }
}
/// A long video's buttons over the player, in this order: speed, autoplay, picture in picture, bookmark, then (full
/// screen) watched and the creator's videos.
struct LongVideoButtons: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let video: Video
    var fullscreen = false
    var creatorVideos: ViewAction?
    var touched: () -> Void = {}

    var body: some View {
        HStack(spacing: fullscreen ? 12 : 10) {
            ExternalDisplayButton(touched: touched)
            SpeedMenuButton(size: fullscreen ? 44 : 40)
            AutoplayButton(form: .long, touched: touched)
            if playback.canStartPip {
                GlassIconButton(symbol: "pip.enter", label: "Picture in Picture") { playback.startPip() }
            }
            GlassBookmarkButton(video: video, touched: touched)
            if fullscreen {
                let played = app.isPlayed(video)
                GlassIconButton(symbol: played ? "checkmark.circle.fill" : "circle",
                                label: played ? "Watched. Mark as unwatched" : "Mark as watched") {
                    touched()
                    app.setPlayed(video, !played)
                }
                if let creatorVideos {
                    GlassIconButton(symbol: "square.grid.2x2", label: "Creator's Videos", action: creatorVideos.callAsFunction)
                }
            }
        }
        .foregroundStyle(.white)
    }
}
struct GlassChipStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.45))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassBackground(in: Capsule(), interactive: true, tint: selected ? .accentColor : nil)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
/// Keeps a video: out of Automix, and never deleted automatically.
struct BookmarkButton: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let video: Video

    var body: some View {
        let bookmarked = app.isBookmarked(video)
        Button { playback.toggleBookmark() } label: { Image(systemName: bookmarked ? "bookmark.fill" : "bookmark") }
            .accessibilityLabel(bookmarked ? "Bookmarked. Remove bookmark" : "Bookmark")
    }
}
/// Watch Later. A tap saves the video for later and moves on to the next one, even when it's already saved (a saved
/// video turning up again in a mix is saved again). Only in Watch Later itself does a tap on a saved video take it out.
/// `label` draws the icon for the symbol it's given, so each layout keeps its own look.
struct WatchLaterControl<Label: View>: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let video: Video
    @ViewBuilder let label: (_ symbol: String) -> Label

    var body: some View {
        let saved = app.isSavedForLater(video)
        let removes = saved && playback.inWatchLater
        Button {
            if removes { app.setWatchLater([video], false) } else { playback.saveForLater() }
        } label: {
            label(saved ? "arrowshape.bounce.forward.fill" : "arrowshape.bounce.forward")
        }
        .buttonStyle(.plain)
        .disabled(playback.finished && !removes)
        .accessibilityLabel(removes ? "In Watch Later. Remove from Watch Later" : "Watch Later")
    }
}
/// The same, as a toolbar item (iPhone Duo's side toolbars), with a title for the overflow menu.
struct WatchLaterItem: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let video: Video

    var body: some View {
        let saved = app.isSavedForLater(video)
        let removes = saved && playback.inWatchLater
        Button {
            if removes { app.setWatchLater([video], false) } else { playback.saveForLater() }
        } label: {
            Label(removes ? "Remove from Watch Later" : "Watch Later",
                  systemImage: saved ? "arrowshape.bounce.forward.fill" : "arrowshape.bounce.forward")
        }
        .disabled(playback.finished && !removes)
    }
}
extension Playback {
    /// Watch Later itself is playing, where its button takes a saved video out rather than saving it again.
    var inWatchLater: Bool {
        switch mode {
        case .watchLater?, .longWatchLater?: true
        default: false
        }
    }
}
