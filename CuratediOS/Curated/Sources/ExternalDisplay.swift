import SwiftUI

extension UIApplication {
    /// The app's own window scene, never the one on an external display.
    var mainWindowScene: UIWindowScene? {
        connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }
    }
}

/// With a display connected (AR glasses or a monitor by cable, or AirPlay mirroring), iOS shows `ExternalVideoView` on
/// it in place of the mirrored screen while a video is loaded, and the phone becomes its controls. The glasses button
/// (`ExternalDisplayButton`) goes back to mirroring. Before iOS 27 the screen stays mirrored.
struct ExternalDisplay: ViewModifier {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback

    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.background {
                DisplayRegistrar(app: app, playback: playback, enabled: app.videoOnExternalDisplay && playback.current != nil)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            content
        }
    }
}

/// Registers the external display's content. UIKit's registration rather than SwiftUI's `sceneAccessory`, since only
/// it says whether a display is connected while the screen is mirrored, which is when the glasses button is needed.
@available(iOS 27.0, *)
private struct DisplayRegistrar: UIViewControllerRepresentable {
    let app: AppState
    let playback: Playback
    let enabled: Bool

    func makeUIViewController(context: Context) -> Controller { Controller(app: app, playback: playback, enabled: enabled) }

    func updateUIViewController(_ controller: Controller, context: Context) { controller.setEnabled(enabled) }

    final class Controller: UIViewController {
        private let app: AppState
        private let playback: Playback
        private var enabled: Bool
        private var registration: UISceneAccessoryRegistration?

        init(app: AppState, playback: Playback, enabled: Bool) {
            self.app = app
            self.playback = playback
            self.enabled = enabled
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            let configuration = UISceneConfiguration()
            configuration.delegateClass = ExternalSceneDelegate.self
            ExternalSceneDelegate.app = app
            ExternalSceneDelegate.playback = playback
            registration = registerSceneAccessory(.externalNonInteractive(sceneConfiguration: configuration))
            registration?.isEnabled = enabled
        }

        func setEnabled(_ on: Bool) {
            enabled = on
            if let registration, registration.isEnabled != on { registration.isEnabled = on }
        }

        /// Called again whenever `isAvailable` changes.
        override func updateProperties() {
            super.updateProperties()
            let available = registration?.isAvailable ?? false
            // Not during the update itself: it changes what SwiftUI is drawing.
            DispatchQueue.main.async { [playback] in playback.displayAvailable(available) }
        }
    }
}

/// The external display's scene: a window with the video.
final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    static weak var app: AppState?
    static weak var playback: Playback?
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene, let app = Self.app, let playback = Self.playback else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ExternalVideoView().environment(app).environment(playback))
        window.isHidden = false
        self.window = window
        playback.externalScene(ObjectIdentifier(scene), showing: true)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        Self.playback?.externalScene(ObjectIdentifier(scene), showing: false)
    }
}

/// What the phone shows where the video would be while it's on the external display.
struct ExternalPlaceholder: View {
    @Environment(Playback.self) private var playback
    /// The mini player's thumbnail: just the glasses.
    var small = false

    var body: some View {
        ZStack {
            Color.black
            if small {
                Image(systemName: "eyeglasses").foregroundStyle(.white.opacity(0.7))
            } else if !playback.finished && !playback.awaitingNext {
                VStack(spacing: 12) {
                    Image(systemName: playback.isPlaying ? "eyeglasses" : "play.fill")
                        .font(.system(size: 44))
                        .frame(height: 52)
                    Text(playback.isPlaying ? "Playing on external display" : "Paused on external display")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(.white.opacity(0.7))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Switches a connected display between the video alone and mirroring the phone. Only there while one is connected.
struct ExternalDisplayButton: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    var touched: () -> Void = {}

    var body: some View {
        if playback.displayConnected {
            let on = app.videoOnExternalDisplay
            GlassIconButton(symbol: "eyeglasses", label: on ? "Mirror the phone on the external display" : "Show the video on the external display",
                            tint: on ? .accentColor : nil) {
                touched()
                app.videoOnExternalDisplay.toggle()
            }
        }
    }
}

/// The same, as a toolbar item (iPhone Duo's side toolbars).
struct ExternalDisplayItem: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback

    var body: some View {
        if playback.displayConnected {
            let on = app.videoOnExternalDisplay
            Button { app.videoOnExternalDisplay.toggle() } label: {
                Label(on ? "Mirror the Phone" : "Show Video on Display", systemImage: "eyeglasses")
            }
            .tint(on ? .accentColor : .white)
        }
    }
}

/// What the external display shows: the video on black (which AR glasses show as see-through), with a short video's
/// creator and caption over its bottom, as on the phone. Nothing on it can be touched.
struct ExternalVideoView: View {
    @Environment(Playback.self) private var playback
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            let isLong = playback.current?.isLong == true
            let aspect = playback.videoAspect ?? (isLong ? 16 / 9 : 9 / 16)
            let width = min(geo.size.width, geo.size.height * aspect)
            let height = width / aspect
            // The display is far larger in points than a phone, so the phone's sizes are scaled up to match.
            let scale = geo.size.height / 720
            ZStack(alignment: .bottomLeading) {
                PlayerSurface(playback: playback, pip: false, external: true)
                if let video = playback.current, !video.isLong, !playback.clearMode, !playback.finished {
                    ExternalCaption(video: video, scale: scale)
                        .frame(maxWidth: 640 * scale, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                }
            }
            .frame(width: width, height: height)
            .clipped()
            .frame(width: geo.size.width, height: geo.size.height)
            .onChange(of: geo.size, initial: true) { _, size in
                guard size.width > 0 else { return }
                Diagnostics.log("External display: showing video at \(Int(size.width))×\(Int(size.height)) points, \(displayScale)× scale")
            }
        }
        .background(.black)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

/// PlayerScreen's creator, caption and views, at the external display's size.
private struct ExternalCaption: View {
    @Environment(AppState.self) private var app
    @Environment(Playback.self) private var playback
    let video: Video
    let scale: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * scale) {
            HStack(spacing: 10 * scale) {
                AvatarView(username: video.creator, size: 36 * scale)
                VStack(alignment: .leading, spacing: scale) {
                    Text(app.library(video.creator, form: .short)?.creator.displayName ?? "@\(creatorHandle(video.creator))")
                        .font(.system(size: 17 * scale, weight: .semibold))
                    if let mode = playback.mode {
                        Text(playback.positionLabel(video, mode: mode))
                            .font(.system(size: 12 * scale))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let views = video.viewCount {
                    VStack(spacing: 2 * scale) {
                        Image(systemName: "eye").font(.system(size: 17 * scale))
                        Text(views.formatted(.number.notation(.compactName)))
                            .font(.system(size: 12 * scale, weight: .semibold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
            if !video.caption.isEmpty {
                Text(video.caption)
                    .font(.system(size: 15 * scale))
                    .lineLimit(playback.captionExpanded ? 12 : 2)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16 * scale)
        .padding(.top, 40 * scale)
        .padding(.bottom, 16 * scale)
    }
}
