//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import SwiftUI

/**
 Every measurement, duration and type size the About panel uses.

 Nothing below this file states a value of its own, so the panel is retuned here instead of being hunted
 through six views. The two values phranck will reach for first are `backgroundDimming` and
 `backgroundPlaybackRate`, which is why both say what they cost rather than only what they are.
 */
enum AboutMetrics {

    // MARK: - Window

    /// Wider than it is tall, because the panel reads as two columns: what the app is beside the story
    /// of how it came about.
    static let windowSize = CGSize(width: 800, height: 500)

    // MARK: - Layout

    static let logoSize: CGFloat = 112

    /// The column down the left, which holds the icon, the version, the projects and the button. Wide
    /// enough for the copyright to sit on two lines rather than three, and no wider, because what is
    /// left over is where the reading happens.
    static let sidebarWidth: CGFloat = 300

    static let columnGap: CGFloat = 28

    static let horizontalInset: CGFloat = 20
    static let verticalInset: CGFloat = 20

    /// How far the plate stands off the window's own edge at the top, the bottom and the right. Less
    /// than the inset above, because the plate is a surface reaching towards the edge rather than
    /// content held away from it.
    static let plateInset: CGFloat = 8

    /// What keeps the text off the plate's own edge. Wider across than down, because a line of type
    /// running up to a vertical edge reads as colliding with it whilst a paragraph ending short of the
    /// bottom does not.
    static let platePaddingHorizontal: CGFloat = 26
    static let platePaddingVertical: CGFloat = 16

    /// How deep a scrolling view falls away at an edge, once it has been scrolled at least that far.
    static let scrollFadeLength: CGFloat = 24

    // The plate's own corner is not a token, because it follows from the window's, which depends on
    // the version of macOS drawing it. `WindowCorner.nestedRadius(of:inset:)` works it out and
    // `AboutWindowController` hands it to the scene.

    static let gapTight: CGFloat = 6
    static let gapSmall: CGFloat = 12
    static let gapMedium: CGFloat = 24
    static let gapLarge: CGFloat = 32

    static let separatorHeight: CGFloat = 1

    // MARK: - Type

    static let headingSize: CGFloat = 17
    static let bodySize: CGFloat = 15
    static let captionSize: CGFloat = 13

    // MARK: - Shadow

    /**
     The shadow the content casts on the clip.

     This is what carries legibility, rather than the wash below. A shadow darkens only what sits
     directly behind a glyph, whilst dimming darkens the whole picture to protect the few square
     centimetres that hold text, so trading one for the other buys a brighter clip at no cost to
     reading it.

     The icon takes the same shadow at a larger radius, which is what lifts it off the picture instead
     of leaving it pasted on.
     */
    /// Strong, because it is the only thing between white text and a sunlit meadow. At this setting the
    /// brightest pixel of the clip leaves white at 12.2:1 and the copyright at 6.9:1, with no wash over
    /// the picture at all. A darker clip would let this come down again.
    static let shadowOpacity: Double = 0.75
    static let textShadowRadius: CGFloat = 4
    static let textShadowOffset: CGFloat = 1
    static let logoShadowRadius: CGFloat = 16
    static let logoShadowOffset: CGFloat = 8

    // MARK: - Motion

    /// Long enough to read as a push and short enough not to be in the way of a second click.
    static let pageTransitionDuration: TimeInterval = 0.32

    // MARK: - Background

    /// How much black sits between the clip and the content.
    ///
    /// How much black sits between the clip and the content, and the answer is none. The clip plays as
    /// it was filmed and the shadow under the text carries the legibility on its own.
    ///
    /// Raising this is the coarse way to make text readable, because it darkens the whole picture to
    /// protect the few square centimetres that hold text. `shadowOpacity` is the fine one. Against the
    /// brightest pixel of this clip, white text with no shadow and no wash stands at 1.5:1, which is
    /// invisible, and with the shadow alone at 12.2:1.
    static let backgroundDimming: Double = 0.0

    /// The clip runs at the speed it was filmed at.
    static let backgroundPlaybackRate: Float = 1.0
}

/**
 The colours the About panel draws in.

 The panel stands on a dimmed clip, so it is a dark surface whatever appearance the rest of the app is
 in, and its text is white against that rather than following `labelColor`. The window is put into the
 dark appearance for the same reason, so that the buttons AppKit draws sit on the same surface.

 The three weights of white stay close together, because over a moving picture a line faded far down
 disappears into whichever frame is brightest. What separates a heading from a caption here is size and
 weight, and opacity only finishes the job.
 */
enum AboutPalette {
    /// Every piece of text in the panel, at full strength. Over a moving picture a faded line
    /// disappears into whichever frame is brightest, so what separates a heading from a caption here is
    /// size and weight rather than how far the white is drawn down.
    static let text = Color.white

    /// The copyright, and nothing else. It is the one line that is meant to be read once and then to
    /// stop asking for attention, so it is the one line drawn down. It is also what sets
    /// `AboutMetrics.backgroundDimming`, because it runs out of contrast before anything else does.
    static let dimmedText = Color.white.opacity(0.70)

    /// A line rather than text, so it answers to the eye instead of to a contrast ratio.
    static let separator = Color.white.opacity(0.24)

    /// What the reading column sits on. Dark enough to settle the text onto a surface, light enough
    /// that the picture still moves through it, and in neither case what makes the text legible: the
    /// shadow under the glyphs still is.
    static let plate = Color.black.opacity(0.3)

    /// What stands behind the content where no clip has been supplied. Dark enough on its own that the
    /// dimming above it changes little, so the panel reads the same either way.
    static let fallbackTop = Color(.sRGB, red: 0.09, green: 0.10, blue: 0.13)
    static let fallbackBottom = Color(.sRGB, red: 0.02, green: 0.02, blue: 0.04)
}

// MARK: - Shadow

extension View {
    /// The shadow the panel's content casts on the clip behind it. Applied to a whole page rather than
    /// to each line, so every glyph carries it and no line is forgotten.
    func aboutContentShadow() -> some View {
        shadow(color: .black.opacity(AboutMetrics.shadowOpacity),
               radius: AboutMetrics.textShadowRadius,
               y: AboutMetrics.textShadowOffset)
    }

    /// The same shadow at the radius the app icon wants. Wider and further down, because the icon is
    /// large enough that a text shadow would read as an outline around it rather than as height.
    func aboutLogoShadow() -> some View {
        shadow(color: .black.opacity(AboutMetrics.shadowOpacity),
               radius: AboutMetrics.logoShadowRadius,
               y: AboutMetrics.logoShadowOffset)
    }
}
