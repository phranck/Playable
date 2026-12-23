//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import SwiftUI

/// The line that names a block on either page, with the hairline that separates it from what came
/// before it.
struct AboutSectionHeading: View {
    let title: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: AboutMetrics.gapTight) {
            Text(title)
                .font(.playableBold(AboutMetrics.captionSize))
                .foregroundStyle(AboutPalette.text)

            Rectangle()
                .fill(AboutPalette.separator)
                .frame(height: AboutMetrics.separatorHeight)
        }
    }
}
