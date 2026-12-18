import SwiftUI

/// The playing video and, during a swipe, the one sliding in above or below it, under a layer that takes the
/// gestures: tap to pause, hold for 2×, swipe up for the next video and down for the previous one. Shared by the
/// full-screen player and the wide layout's player.
struct SwipeableVideo: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    /// How far the video has been dragged up (negative) or down; the neighbor slides in alongside it.
    @Binding var dragOffset: CGFloat
    /// Off while the queue on screen isn't the one playing.
    var enabled = true
    /// Against the leading edge instead of centered, beside iPhone Duo's toolbar down the side (or the sideways
    /// player's column of buttons).
    var leading = false
    /// Fill the whole screen edge to edge, trimming the video's top and bottom if it has to: iPhone Duo's outer display,
    /// where the video runs under the toolbar down the side.
    var fills = false
    /// Replaces tap to pause, e.g. to bring back the controls in clear mode.
    var onTap: (() -> Void)?

    @State private var pressStart: Date?
    @State private var holdTask: Task<Void, Never>?
    /// Set once a touch moves far enough vertically to be a swipe rather than a tap or hold.
    @State private var isSwiping = false
    @State private var screenHeight: CGFloat = 800
    /// The video whose first frame covers the player after a swipe, until the player draws it.
    @State private var coverID: String?

    var body: some View {
        ZStack {
            videoStack
            gestureLayer
        }
        .task(id: playback.upNext?.id) {
            // Have the next video's first frame ready before a swipe starts.
            if let next = playback.upNext { await VideoStill.load(app.store.videoFile(next)) }
        }
        .onChange(of: playback.startedID) { _, id in
            // The player layer only reports the first video's first frame; later ones count once they're playing.
            if id == coverID { coverID = nil }
        }
    }

    /// The playing video and, during a swipe, the one sliding in above or below it. Both follow the finger.
    private var videoStack: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let width = leading && !fills ? min(geo.size.width, height * (playback.videoAspect ?? 9 / 16)) : geo.size.width
            ZStack {
                if playback.onExternalDisplay {
                    // Nothing slides in: the video is on the other display.
                } else if dragOffset < 0, let next = playback.upNext {
                    VideoStill(url: app.store.videoFile(next), fill: fills).offset(y: height + dragOffset)
                } else if dragOffset > 0, let previous = playback.previousVideo {
                    VideoStill(url: app.store.videoFile(previous), fill: fills).offset(y: -height + dragOffset)
                }
                ZStack {
                    VideoSurface(playback: playback, gravity: fills ? .resizeAspectFill : .resizeAspect,
                                 onReadyForDisplay: { coverID = nil })
                    if let current = playback.current, coverID == current.id, !playback.onExternalDisplay {
                        VideoStill(url: app.store.videoFile(current), fill: fills)
                    }
                }
                .frame(width: width, height: height)
                .clipped()
                .offset(y: playback.onExternalDisplay ? 0 : dragOffset)
            }
            .frame(width: width, height: height)  // At the leading edge (the reader's origin) when narrowed.
            .onAppear { screenHeight = height }
            .onChange(of: height) { _, newHeight in screenHeight = newHeight }
        }
    }

    /// Tap to pause, hold for 2×, swipe up for the next video and down for the previous one.
    private var gestureLayer: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if pressStart == nil {
                            pressStart = Date()
                            holdTask = Task {
                                try? await Task.sleep(for: .milliseconds(350))
                                if !Task.isCancelled { playback.holdFast(true) }
                            }
                        }
                        if abs(value.translation.height) > 20 || abs(value.translation.width) > 20 { holdTask?.cancel() }
                        let dy = value.translation.height
                        if !isSwiping, !playback.isHoldingFast, enabled, playback.current != nil,
                           abs(dy) > 10, abs(dy) > abs(value.translation.width) {
                            isSwiping = true
                        }
                        if isSwiping { dragOffset = followFinger(dy) }
                    }
                    .onEnded { value in
                        holdTask?.cancel()
                        pressStart = nil
                        if playback.isHoldingFast {
                            playback.holdFast(false)
                        } else if isSwiping {
                            endSwipe(value)
                        } else if abs(value.translation.height) < 12 && abs(value.translation.width) < 12 {
                            if let onTap { onTap() } else { playback.togglePlayPause() }
                        }
                        isSwiping = false
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Video")
            .accessibilityHint("Double-tap to play or pause")
            .accessibilityAction(named: "Next video") { playback.next() }
            .accessibilityAction(named: "Previous video") { playback.previous() }
            .accessibilityIdentifier("videoSurface")
    }

    /// The video tracks the finger, with rubber-band resistance where there's nothing to slide in.
    private func followFinger(_ dy: CGFloat) -> CGFloat {
        let hasNeighbor = dy < 0 ? playback.upNext != nil : playback.previousVideo != nil
        return hasNeighbor ? max(-screenHeight, min(screenHeight, dy)) : dy / 4
    }

    /// Past an eighth of the screen, or flicked, the neighbor finishes sliding in and plays; otherwise it springs back.
    private func endSwipe(_ value: DragGesture.Value) {
        let dy = value.translation.height
        let predicted = value.predictedEndTranslation.height
        let speed = value.velocity.height
        let goingUp = dy < 0
        let flicked = (abs(speed) > 250 && (speed < 0) == goingUp)
            || (abs(predicted) > screenHeight * 0.3 && (predicted < 0) == goingUp)
        let committed = abs(dy) > screenHeight * 0.12 || flicked
        let incoming = goingUp ? playback.upNext : playback.previousVideo
        guard committed, incoming != nil else {
            // Swiping up past the last video still finishes the mix, as before.
            if committed && goingUp { playback.next() }
            withAnimation(.spring(duration: 0.3)) { dragOffset = 0 }
            return
        }
        withAnimation(.spring(duration: 0.22, bounce: 0)) {
            dragOffset = goingUp ? -screenHeight : screenHeight
        } completion: {
            if goingUp { playback.next() } else { playback.previous() }
            // The incoming frame stays in place until the player draws the same frame underneath it.
            coverID = playback.current?.id
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { dragOffset = 0 }
        }
    }
}
