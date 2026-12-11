import SwiftUI
import UIKit

// iPhone Duo: whether the system has put the bars down the side. Where the fold is, and whether the phone folds at
// all, come from SwiftUI's reserved regions (`GeometryProxy.reservedRegions(kind: .division)`), in PlayerScreen and
// RootView.

/// Whether the system sets bars down the side of the screen here (iPhone Duo's outer display, and its inner display
/// in landscape). Always false before iOS 27.1.
struct VerticalBarsReader: ViewModifier {
    @Binding var vertical: Bool

    func body(content: Content) -> some View {
        #if canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            content.modifier(EdgeReader(vertical: $vertical))
        } else {
            content
        }
        #else
        // Built with the iOS 27.0 SDK (Xcode 27.0), which doesn't have toolbarVerticalEdge.
        content
        #endif
    }

    // toolbarVerticalEdge is in the iOS 27.1 SDK (SwiftUI 8.0.85) and later.
    #if canImport(SwiftUI, _version: 8.0.85)
    @available(iOS 27.1, *)
    private struct EdgeReader: ViewModifier {
        @Environment(\.toolbarVerticalEdge) private var edge
        @Binding var vertical: Bool

        func body(content: Content) -> some View {
            content.onChange(of: edge, initial: true) { _, edge in vertical = edge != nil }
        }
    }
    #endif
}

extension View {
    /// With the bars down the side (`enabled`), moves this row down so its middle lines up with the front camera's
    /// reserved region, which the side strip's clock and Wi-Fi line up with too. Otherwise, or when the system reports
    /// no camera region, the row keeps a plain `margin` from the top.
    func alignedWithCamera(_ enabled: Bool, margin: CGFloat = 8) -> some View {
        modifier(CameraAlignment(enabled: enabled, margin: margin))
    }
}

private struct CameraAlignment: ViewModifier {
    let enabled: Bool
    let margin: CGFloat
    @State private var rowHeight: CGFloat = 0
    /// The camera region's middle, from the top of this row's container.
    @State private var cameraMidY: CGFloat?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = $0 }
            .padding(.top, enabled ? cameraMidY.map { max(margin, $0 - rowHeight / 2) } ?? margin : margin)
            .background {
                if enabled {
                    GeometryReader { geo in
                        Color.clear.onChange(of: Self.cameraMidY(geo), initial: true) { _, y in cameraMidY = y }
                    }
                }
            }
    }

    private static func cameraMidY(_ geo: GeometryProxy) -> CGFloat? {
        guard #available(iOS 27.1, *) else { return nil }
        // The camera nearest the top: it's only active while in use, so ask for inactive ones too.
        return geo.reservedRegions(kind: .occlusion, options: .includeInactive)
            .min { $0.frame.minY < $1.frame.minY }?.frame.midY
    }
}
