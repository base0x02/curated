import SwiftUI

/// Corner radii. Use one of these rather than a number, so similar things round alike.
enum Radius {
    /// Tiny labels on a thumbnail, such as a video's length.
    static let badge: CGFloat = 4
    /// Small thumbnails and highlights.
    static let small: CGFloat = 8
    /// Video thumbnails, choice tiles and text fields.
    static let tile: CGFloat = 12
    /// Square buttons and small cards.
    static let control: CGFloat = 14
    /// Home's cards and tiles.
    static let card: CGFloat = 20
    /// Floating panels over the player (Up Next, the finished card).
    static let panel: CGFloat = 24
    /// Onboarding's cards and the wide layout's floating sidebar.
    static let large: CGFloat = 28
    /// The mix picker.
    static let popup: CGFloat = 34
}

extension View {
    /// Liquid Glass in `shape`, optionally tinted and reacting to touch.
    func glassBackground<S: Shape>(in shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
        glassEffect(interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint), in: shape)
    }

    /// The rounded panel behind Home's tiles and creator cards, over the drifting color behind Home. A standard material
    /// rather than Liquid Glass, which Apple keeps for controls and navigation floating above the content.
    func cardBackground() -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return background(.ultraThinMaterial, in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.08)) }
            .contentShape(shape)
    }

    /// A Liquid Glass button, tinted when `prominent`.
    @ViewBuilder func glassButtonStyle(prominent: Bool = false) -> some View {
        Group {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        }
        .buttonBorderShape(.capsule)
    }
}
