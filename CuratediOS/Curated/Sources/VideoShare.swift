import SwiftUI
import UIKit

// Sharing a video. A long video (all YouTube's, named by its video ID) asks first: its YouTube link, which opens our
// own sheet that copies the link (optionally starting where you are, YouTube's &t=), or the video file, through the
// system share sheet. Short videos share the file straight away, as before.

extension Video {
    /// The long video on YouTube. Nil for short videos, and for an ID that isn't YouTube's 11 characters.
    var youTubeURL: URL? {
        guard isLong, id.count == 11,
              id.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" })
        else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(id)")
    }
}

/// A YouTube link being shared: the sheet on `RootView` shows while `Router.sharingLink` is set.
struct YouTubeLinkShare: Identifiable {
    let video: Video
    let url: URL
    /// Where the video was when Share was tapped (whole seconds), for Start At. Nil at the very start.
    let startSeconds: Int?
    var id: String { video.id }

    /// The link, starting at `startSeconds` when `startingThere`: YouTube's `&t=<seconds>s`.
    func link(startingThere: Bool) -> String {
        guard startingThere, let startSeconds else { return url.absoluteString }
        return url.absoluteString + "&t=\(startSeconds)s"
    }
}

/// A Share button for a video, with `label` as its face. For a long YouTube video it's a menu: YouTube Link or Video
/// File. Inside another menu it becomes a Share submenu.
struct VideoShareControl<ButtonLabel: View>: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    @Environment(Router.self) private var router
    let video: Video
    @ViewBuilder let label: () -> ButtonLabel

    var body: some View {
        if let url = video.youTubeURL {
            Menu {
                Button { shareLink(url) } label: { Label("YouTube Link", systemImage: "link") }
                ShareLink(item: app.store.videoFile(video)) { Label("Video File", systemImage: "film") }
            } label: {
                label()
            }
        } else {
            ShareLink(item: app.store.videoFile(video)) { label() }
        }
    }

    private func shareLink(_ url: URL) {
        // Where it is now if it's the one playing, or else where it was left off.
        let seconds = playback.current?.id == video.id ? playback.player.currentTime().seconds : app.resumePosition(video)
        let whole = seconds.flatMap { $0.isFinite && $0 >= 1 ? Int($0) : nil }
        router.sharingLink = YouTubeLinkShare(video: video, url: url, startSeconds: whole)
    }
}

extension VideoShareControl where ButtonLabel == Label<Text, Image> {
    /// "Share" with the usual symbol, for menus and toolbars.
    init(video: Video) {
        self.init(video: video) { Label("Share", systemImage: "square.and.arrow.up") }
    }
}

/// The YouTube link's own share sheet: the link is copied as it opens, and Start At copies it again from where the
/// video was.
struct YouTubeLinkSheet: View {
    let share: YouTubeLinkShare
    @Environment(\.dismiss) private var dismiss
    @State private var startingThere = false
    @State private var copies = 0

    private var link: String { share.link(startingThere: startingThere) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                // Says which link is on the clipboard, and the check bounces on every copy so a new copy shows.
                Label {
                    Text(startingThere ? "Link copied with timestamp" : "Link copied")
                        .contentTransition(.interpolate)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolEffect(.bounce, value: copies)
                }
                .font(.headline)
                .foregroundStyle(.green)
                .animation(.snappy, value: startingThere)
                .accessibilityAddTraits(.updatesFrequently)
                Text(share.video.displayTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(link)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
                if let seconds = share.startSeconds {
                    Toggle(isOn: $startingThere) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Start at \(formatClock(Double(seconds)))")
                            Text("The link opens the video from here")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("Share YouTube Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", role: .confirm) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .sensoryFeedback(.success, trigger: copies)
        .onAppear(perform: copy)
        .onChange(of: startingThere) { copy() }
    }

    private func copy() {
        UIPasteboard.general.string = link
        copies += 1
    }
}
