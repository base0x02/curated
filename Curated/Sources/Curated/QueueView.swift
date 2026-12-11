import AVKit
import SwiftUI

struct CreatorWatchView: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
    let library: CreatorLibrary
    @AppStorage("queueHidden") private var queueHidden = false

    var body: some View {
        PlayerPane()
            // The creator's videos in the inspector, as in a mix's queue.
            .inspector(isPresented: Binding(get: { !queueHidden }, set: { queueHidden = !$0 })) {
                VideoList(videos: library.videos, showCreator: false, emptyText: "No videos downloaded for \(library.displayName) yet.") { index in
                    playback.start(library.videos, at: index, mode: .creator(library.id), form: library.form)
                }
                .queueInspectorWidth()
            }
        .navigationTitle(library.displayName)
        .toolbar {
            Menu {
                MarkAllMenuItems(model: model, library: library)
            } label: {
                Label("Mark All", systemImage: "checkmark.circle")
            }
            .help("Mark all of this creator's videos as watched or unwatched")
            .disabled(library.videos.isEmpty)
        }
    }
}

/// A generated queue (Automix or Top N) with its list and player.
struct QueueView: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
    let mode: PlaybackMode
    let form: VideoForm
    let title: String
    /// Off at launch: the queue is listed, and nothing plays until a video is picked.
    var autoplay = true
    let emptyText: String
    let build: () -> [Video]
    @AppStorage("queueHidden") private var queueHidden = false

    var body: some View {
        Group {
            if form == .long { longBody } else { shortBody }
        }
        .navigationTitle(title)
        .onAppear {
            // Also starts the mix that was only listed at launch, once it's opened again.
            if !playback.isLoaded(mode, form: form) || autoplay && playback.current == nil { start() }
        }
    }

    /// Long videos: the player full width, its queue in an Up Next panel that slides up from the bottom.
    @ViewBuilder private var longBody: some View {
        if playback.isLoaded(mode, form: form) && !playback.queue.isEmpty {
            LongPlayerPane()
                .overlay(alignment: .topLeading) {
                    if mode.isOpenMix { QueueSummary().padding(12) }
                }
        } else {
            ContentUnavailableView {
                Label("No videos", systemImage: "film.stack")
            } description: {
                Text(emptyText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Short videos: the queue in the inspector beside the player.
    private var shortBody: some View {
        PlayerPane()
            .overlay(alignment: .topLeading) {
                if mode.isOpenMix && playback.isLoaded(mode, form: form) {
                    QueueSummary().padding(12)
                }
            }
            // The player's side column gets a Time Limit button too, for Automix.
            .environment(\.toggleTimeLimit, mode.isAutomix ? EnvironmentAction(id: [AnyHashable(mode), AnyHashable(form)], run: toggleTimeLimit) : nil)
            .focusedSceneValue(\.toggleTimeLimitFromMenu, mode.isAutomix ? EnvironmentAction(id: [AnyHashable(mode), AnyHashable(form)], run: toggleTimeLimit) : nil)
            .inspector(isPresented: Binding(get: { !queueHidden }, set: { queueHidden = !$0 })) {
                VideoList(videos: playback.isLoaded(mode, form: form) ? playback.queue : [], showCreator: true,
                          emptyText: emptyText) { index in
                    playback.play(at: index)
                }
                .queueInspectorWidth()
            }
    }

    private var isTimeLimited: Bool { playback.isLoaded(mode, form: form) && playback.timeLimitMinutes != nil }

    private func toggleTimeLimit() {
        if isTimeLimited { endTimeLimit() } else { startTimeLimited() }
    }

    private func start() {
        // Holding back only applies to short videos; the long player has no empty state beside its queue.
        playback.start(build(), mode: mode, form: form, autoplay: autoplay || form == .long)
    }

    /// Back to the full mix, without interrupting the video that's playing.
    private func endTimeLimit() {
        playback.continueWith(build(), mode: mode)
    }

    private func startTimeLimited() {
        let queue = build()
        let minutes = model.settings.timeLimitMinutes
        Task {
            let limited = await Library.limitToDuration(queue, seconds: TimeInterval(minutes * 60))
            playback.start(limited, mode: mode, form: form, timeLimitMinutes: minutes)
        }
    }
}

/// "12 unwatched · 23:41 left" for the loaded queue. Its own view so the ticking clock only redraws this.
struct QueueSummary: View {
    private var playback: Playback { .shared }

    var body: some View {
        let count = playback.unwatched.count
        let timeLimited = playback.timeLimitMinutes != nil
        HStack(spacing: 6) {
            Text("\(count) unwatched")
            Text("·").foregroundStyle(timeLimited ? AnyShapeStyle(.white.opacity(0.6)) : AnyShapeStyle(.tertiary))
            // While a time limit runs: its countdown, on blue.
            Text(timeLimited ? formatClock(playback.secondsUntilEnd) : "\(formatClock(playback.unwatchedSecondsLeft)) left")
                .fontWeight(timeLimited ? .semibold : .regular)
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(timeLimited ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassCapsule(tint: timeLimited ? .accentColor : nil)
        .help(timeLimited
              ? "Videos left in this time-limited mix, and how long until it ends"
              : "Videos in this mix you haven't started yet, and how long they'll take to watch (including the rest of the current video)")
    }
}

/// "4:05" or "1:02:09".
func formatClock(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded(.up))
    let h = total / 3600, m = total / 60 % 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// "3h 12m", "45m" or "30s", for totals.
func formatLength(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded())
    let h = total / 3600, m = total / 60 % 60
    if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
    return m > 0 ? "\(m)m" : "\(total)s"
}

struct VideoList: View {
    private var model: AppModel { .shared }
    private var playback: Playback { .shared }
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
                        VideoRow(video: video, isCurrent: playback.current?.id == video.id,
                                 isPlayed: model.isPlayed(video), isSaved: model.isSavedForLater(video),
                                 isBookmarked: model.isBookmarked(video),
                                 creator: showCreator ? model.library(for: video.creator, form: video.form) : nil)
                            .contentShape(Rectangle())
                            .onTapGesture { onSelect(index) }
                            .contextMenu { VideoContextMenu(video: video) }
                            .id(video.id)
                    }
                }
                .listStyle(.plain)
                .onChange(of: playback.current?.id) { _, id in
                    if let id, videos.contains(where: { $0.id == id }) {
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
    }
}

/// Played, Watch Later, Bookmark and Trash, for a video's right-click menu.
struct VideoContextMenu: View {
    private var model: AppModel { .shared }
    let video: Video

    var body: some View {
        if model.isPlayed(video) {
            Button("Mark as Unwatched") { model.setPlayed(video, false) }
        } else {
            Button("Mark as Watched") { model.setPlayed(video, true) }
            if model.isSavedForLater(video) {
                Button("Remove from Watch Later") { model.setWatchLater(video, false) }
            } else {
                Button("Save to Watch Later") { model.setWatchLater(video, true) }
            }
        }
        if model.isBookmarked(video) {
            Button("Remove Bookmark") { model.setBookmarked(video, false) }
        } else {
            Button("Bookmark") { model.setBookmarked(video, true) }
        }
        Divider()
        Button("Move to Trash", role: .destructive) { model.trash(video) }
    }
}

struct VideoRow: View {
    let video: Video
    let isCurrent: Bool
    let isPlayed: Bool
    let isSaved: Bool
    let isBookmarked: Bool
    /// Shown in bold above the caption in mixed queues.
    let creator: CreatorLibrary?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ThumbnailView(url: video.url)
                .frame(width: video.form == .long ? 128 : 54, height: video.form == .long ? 72 : 96)
                .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                .opacity(isPlayed && !isCurrent ? 0.45 : 1)
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: Radius.small).stroke(Color.accentColor, lineWidth: 2)
                        Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 3)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                if let creator {
                    Text(creator.displayName).font(.subheadline.weight(.bold))
                }
                Text(video.caption.isEmpty ? "No caption" : video.caption)
                    .font(.callout)
                    .foregroundStyle(video.caption.isEmpty || isPlayed ? .secondary : .primary)
                    .lineLimit(3)
                HStack(spacing: 6) {
                    if isPlayed {
                        Label("Watched", systemImage: "checkmark.circle.fill")
                            .labelStyle(.titleAndIcon)
                        Text("·")
                    } else if isSaved {
                        Label("Later", systemImage: "arrowshape.bounce.forward.fill")
                            .labelStyle(.titleAndIcon)
                        Text("·")
                    }
                    if isBookmarked {
                        Image(systemName: "bookmark.fill").help("Bookmarked")
                        Text("·")
                    }
                    Text(video.date, format: .relative(presentation: .named))
                    if let views = video.viewCount {
                        Text("·")
                        Text("\(views.formatted(.number.notation(.compactName))) views")
                    }
                    if let d = video.duration {
                        Text("·")
                        Text(formatClock(TimeInterval(d)))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        // Which platform it's from, in the corner.
        .overlay(alignment: .bottomTrailing) {
            PlatformIcon(platform: video.creator.hasPrefix("youtube@") ? .youtube
                         : video.creator.hasPrefix(Vine.folderPrefix) ? .vine : .tiktok, size: 13)
                .padding(.trailing, 4)
                .padding(.bottom, 6)
        }
        .listRowBackground(isCurrent ? Color.accentColor.opacity(0.12) : Color.clear)
    }
}

extension View {
    /// The queue inspector's width: resizable, starting at 320.
    func queueInspectorWidth() -> some View {
        inspectorColumnWidth(min: 260, ideal: 320, max: 440)
    }
}
