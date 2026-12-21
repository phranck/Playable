//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import SwiftUI

/// The page the Acknowledgements button pushes into the right-hand column: what Podlive ships that
/// somebody else wrote, and the typeface it is set in.
struct AboutAcknowledgementsPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AboutMetrics.gapLarge) {
                AboutComponentsSection()
                AboutTypefaceSection()
            }
            .padding(.trailing, AboutMetrics.gapSmall)
            .frame(maxWidth: .infinity, alignment: .leading)
            .aboutContentShadow()
        }
        .scrollContentBackground(.hidden)
        .fadingScrollEdges()
    }
}

// MARK: - The components

private struct AboutComponentsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: AboutMetrics.gapSmall) {
            AboutSectionHeading(title: "Software by Others")

            ForEach(AboutContent.components) { component in
                AboutComponentRow(component: component)
            }
        }
    }
}

// MARK: - The typeface

private struct AboutTypefaceSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: AboutMetrics.gapSmall) {
            AboutSectionHeading(title: "Typeface")

            AboutComponentRow(component: AboutContent.typeface)
        }
    }
}

// MARK: - A component

/// One third-party component: its name as the link, with who wrote it and under which licence
/// underneath. A component that arrives inside another one is set a step in, so the libraries that
/// come with PlayableAirplay read as belonging to it rather than as further entries beside it.
private struct AboutComponentRow: View {
    let component: AboutComponent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            AboutComponentName(component: component)

            Text(verbatim: "\(component.author) · \(component.licence)")
                .font(.podliveRegular(AboutMetrics.captionSize))
                .foregroundStyle(AboutPalette.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, component.isNested ? AboutMetrics.gapMedium : 0)
    }
}

/// The name opens the project where the component says where it lives, and is plain text where it does
/// not. The address itself never goes on screen.
private struct AboutComponentName: View {
    let component: AboutComponent

    var body: some View {
        if let url = component.url {
            Link(component.name, destination: url)
                .font(.podliveMedium(AboutMetrics.bodySize))
        } else {
            Text(component.name)
                .font(.podliveMedium(AboutMetrics.bodySize))
                .foregroundStyle(AboutPalette.text)
        }
    }
}
