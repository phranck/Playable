//
//  Created by Frank Gregor on 23.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import SwiftUI

extension View {
    /**
     Fades this scrolling view out at whichever edge has more content beyond it.

     Apply to the `ScrollView` itself rather than to its content, because what is faded is the window
     onto the content and not the content itself.

     At the top of a list the edge is hard, which is what says there is nothing above. It reaches its
     full depth within the first few points of scroll, so it is there as soon as the list moves whilst
     still arriving rather than appearing.

     Nothing here is animated. An animation on this is what made it arrive after the scroll rather than
     with it, and the ramp below does the softening an animation was there for.
     */
    func fadingScrollEdges(length: CGFloat = AboutMetrics.scrollFadeLength) -> some View {
        modifier(FadingScrollEdges(length: length))
    }
}

/// How deep the fade is at each edge, in points.
private struct ScrollFadeDepth: Equatable {
    var above: CGFloat = 0
    var below: CGFloat = 0
}

private struct FadingScrollEdges: ViewModifier {
    let length: CGFloat

    @State private var depth = ScrollFadeDepth()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: ScrollFadeDepth.self) { geometry in
                ScrollFadeDepth(above: FadingScrollEdges.depth(beyond: geometry.visibleRect.minY, length: length),
                                below: FadingScrollEdges.depth(beyond: geometry.contentSize.height - geometry.visibleRect.maxY,
                                                               length: length))
            } action: { _, newDepth in
                depth = newDepth
            }
            .mask {
                ScrollFadeMask(depth: depth)
            }
    }
}

private extension FadingScrollEdges {
    /// How far a list has to move before its edge is fully soft. Short, because the fade saying there
    /// is more beyond the edge is wanted the moment the list moves, and a ramp over the fade's own
    /// depth leaves it invisible for the first dozen points.
    static let ramp: CGFloat = 6

    static func depth(beyond hidden: CGFloat, length: CGFloat) -> CGFloat {
        guard hidden > 0 else { return 0 }

        return min(hidden / ramp, 1) * length
    }
}

/// Opaque through the middle and falling away at each end by however deep that end's fade has grown.
private struct ScrollFadeMask: View {
    let depth: ScrollFadeDepth

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: depth.above)

            Color.black

            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: depth.below)
        }
    }
}
