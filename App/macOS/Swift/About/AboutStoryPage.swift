//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import SwiftUI

/**
 How Podlive came about, in phranck's own words. This is what the right-hand column shows until
 somebody asks for the acknowledgements.

 It scrolls, because the story is longer than a window anybody would want to open for it. It is set
 ranged left rather than centred, because centring reads well for one short paragraph and badly for
 six: every line then starts in a different place and the eye has to find the start of each one.
 */
struct AboutStoryPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AboutMetrics.gapSmall) {
                ForEach(Array(AboutContent.storyParagraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                }
            }
            // No tint, so a link keeps the system accent colour, which is the one colour this panel
            // takes from outside and the one thing on it that is not white.
            .font(.playableRegular(AboutMetrics.bodySize))
            .foregroundStyle(AboutPalette.text)
            .lineSpacing(3)
            .padding(.trailing, AboutMetrics.gapSmall)
            .frame(maxWidth: .infinity, alignment: .leading)
            .aboutContentShadow()
        }
        .scrollContentBackground(.hidden)
        .fadingScrollEdges()
    }
}
