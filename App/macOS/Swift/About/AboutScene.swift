//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import AVFoundation
import SwiftUI

/// Which of the two pages the right-hand column is showing.
enum AboutPage {
    case story
    case acknowledgements
}

/**
 The whole of the About panel: the background, the column down the left that stays put, and the column
 beside it that turns the page.

 The page change is a push rather than a fade, and it happens in the right-hand column alone. The story
 leaves towards the leading edge and comes back from it, whilst the acknowledgements arrive from the
 trailing edge and leave that way again, which is the movement a navigation stack makes and the reason
 somebody knows which way they just went. The icon, the version and the button do not move, so what
 changed is plain.
 */
struct AboutScene: View {
    let player: AVQueuePlayer?

    /// The window this scene is put into. Held so that a drag anywhere on the panel can move it, and
    /// so the plate's corner can be worked out from the window's own.
    let window: NSWindow

    @State private var page: AboutPage = .story

    var body: some View {
        ZStack {
            AboutBackgroundView(player: player)

            HStack(alignment: .top, spacing: 0) {
                AboutSidebar(page: $page)
                    .padding(.leading, AboutMetrics.horizontalInset)
                    .padding(.vertical, AboutMetrics.verticalInset)

                AboutPageContainer(page: page)
                    .padding(.horizontal, AboutMetrics.platePaddingHorizontal)
                    .padding(.vertical, AboutMetrics.platePaddingVertical)
                    .background(AboutPalette.plate,
                                in: RoundedRectangle(cornerRadius: WindowCorner.nestedRadius(of: window,
                                                                                            inset: AboutMetrics.plateInset),
                                                     style: .continuous))
                    .padding(.leading, AboutMetrics.columnGap)
                    .padding(.trailing, AboutMetrics.plateInset)
                    .padding(.vertical, AboutMetrics.plateInset)
            }
        }
        // Filled rather than sized. The window is titled so that it keeps its close button, and
        // `fullSizeContentView` then makes the content view taller than the content rectangle by the
        // height of the title bar. A scene pinned to that rectangle leaves the difference uncovered,
        // which showed as a dark strip along the bottom.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Without this the content is held clear of a title bar that is not drawn, and the panel sits
        // visibly low in its own window.
        .ignoresSafeArea()
        // The panel has no title bar to take hold of, so the whole of it is the handle.
        .movesWindowOnDrag(window)
    }
}

// MARK: - The pages

/// The right-hand column, and the only part of the panel that changes.
private struct AboutPageContainer: View {
    let page: AboutPage

    var body: some View {
        ZStack {
            if page == .story {
                AboutStoryPage()
                    .transition(.move(edge: .leading))
            } else {
                AboutAcknowledgementsPage()
                    .transition(.move(edge: .trailing))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Without this the page being pushed out is drawn across the sidebar on its way off.
        .clipped()
    }
}

// MARK: - The buttons

/**
 The one control in the panel, at the foot of the sidebar.

 There is no OK beside it. The panel is closed the way any window is, with its own close button, with
 Escape, or with Command W, so a button that only repeated that would be in the way of this one.
 */
struct AboutPageButton: View {
    @Binding var page: AboutPage

    var body: some View {
        Button(title) {
            turnThePage()
        }
        .controlSize(.large)
        .frame(maxWidth: .infinity)
    }
}

private extension AboutPageButton {
    /// It says where it goes rather than where it is, so it reads as Acknowledgements on the way in and
    /// as Back on the way out.
    var title: LocalizedStringKey {
        page == .story ? "Acknowledgements" : "Back"
    }

    func turnThePage() {
        withAnimation(.easeInOut(duration: AboutMetrics.pageTransitionDuration)) {
            page = (page == .story ? .acknowledgements : .story)
        }
    }
}
