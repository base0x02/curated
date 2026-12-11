import SwiftUI

// The app's shared look, following Apple's two layers: Liquid Glass only for controls and navigation (the system's
// toolbar, sidebar and inspector, plus our controls floating over the video), standard fills for everything else.
// - `cardBackground()`: a soft standard fill for cards inside the sidebar, which is already glass.
// - `card(highlighted:)`: a flat tint with a hairline edge, for content cards (Settings, sheets).
// - `glassPanel()`, `glassCircle`, `glassCapsule`: controls over the video, in clear glass (Apple's variant for media)
//   over a light dimming layer so their symbols stay legible on bright frames.

/// Corner radii. Use one of these rather than a number, so similar things round alike. Drawings (glyphs, the iPod and
/// phone pictures) keep their own proportions.
enum Radius {
    /// Tiny labels on a thumbnail, such as a video's length.
    static let badge: CGFloat = 4
    /// Small thumbnails, selection highlights, tooltips.
    static let small: CGFloat = 6
    /// Pickers, pills, swatches and other small controls.
    static let control: CGFloat = 8
    /// Video thumbnails, mix squares, text fields and choice tiles.
    static let tile: CGFloat = 12
    /// Cards.
    static let card: CGFloat = 14
    /// Floating panels and messages over the player.
    static let panel: CGFloat = 18
}

extension View {
    /// A card inside the sidebar: a standard fill, since the sidebar under it is already glass.
    func cardBackground() -> some View {
        background(.fill.quaternary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    /// A content card: a soft rounded panel with a hairline edge.
    func card(highlighted: Bool = false) -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(highlighted ? 0.07 : 0.045),
                        in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(highlighted ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.08),
                                  lineWidth: highlighted ? 1.5 : 1)
            }
    }

    /// A Liquid Glass button, tinted when `prominent`.
    @ViewBuilder func glassButtonStyle(prominent: Bool = false) -> some View {
        Group {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        }
        .buttonBorderShape(.capsule)
    }

    /// A panel floating over the video, in clear glass.
    func glassPanel() -> some View {
        videoGlass(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    }

    /// A round control floating over the video, in clear glass. A `tint` colors the glass.
    func glassCircle(tint: Color? = nil) -> some View {
        videoGlass(in: Circle(), tint: tint)
    }

    /// A pill floating over the video, in clear glass. A `tint` colors the glass.
    func glassCapsule(tint: Color? = nil) -> some View {
        videoGlass(in: Capsule(), tint: tint)
    }

    /// Clear Liquid Glass over a dimming layer: Apple's guidance for controls over photos and video.
    private func videoGlass(in shape: some Shape, tint: Color? = nil) -> some View {
        background(Color.black.opacity(tint == nil ? 0.22 : 0), in: shape)
            .glassEffect(.clear.tint(tint), in: shape)
    }
}
