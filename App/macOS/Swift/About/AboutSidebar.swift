//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import AppKit
import SwiftUI

/**
 The column down the left of the panel: the app icon, which version this is, what else phranck builds,
 and the button that turns the page beside it.

 It stays put whilst the column to its right changes, which is what makes the change read as turning a
 page rather than as opening a different window.
 */
struct AboutSidebar: View {
    @Binding var page: AboutPage

    var body: some View {
        VStack(spacing: AboutMetrics.gapLarge) {
            AboutIdentityView()
                .aboutContentShadow()

            // The projects take whatever height is left over and scroll inside it, so the icon above
            // and the button below stay where they are however long the list becomes.
            AboutProjectsView()
                .frame(maxHeight: .infinity)

            AboutPageButton(page: $page)
        }
        .frame(width: AboutMetrics.sidebarWidth, alignment: .top)
    }
}

// MARK: - Identity

/// The app icon with the version and the copyright underneath it, which is the one block a person
/// opens this panel to read.
private struct AboutIdentityView: View {
    var body: some View {
        VStack(spacing: AboutMetrics.gapSmall) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: AboutMetrics.logoSize, height: AboutMetrics.logoSize)
                .aboutLogoShadow()
                .accessibilityHidden(true)

            VStack(spacing: AboutMetrics.gapTight) {
                Text(AboutContent.versionLine)
                    .font(.playableMedium(AboutMetrics.captionSize))
                    .foregroundStyle(AboutPalette.text)

                AboutCopyrightView()
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The copyright, over two lines. Two views rather than one string with a break in it, because a break
/// inside a string is advice a layout may ignore, whilst two views cannot end up on one line.
private struct AboutCopyrightView: View {
    var body: some View {
        VStack(spacing: 2) {
            Text(AboutContent.copyright)
            Text(AboutContent.rightsReserved)
        }
        .font(.playableRegular(AboutMetrics.captionSize))
        .foregroundStyle(AboutPalette.dimmedText)
        .multilineTextAlignment(.center)
    }
}

// MARK: - Other projects

/// The list of other projects, which is the one part of the sidebar that scrolls.
///
/// The heading scrolls with it rather than staying put, because a heading that stands still above a
/// moving list reads as a label on the window instead of as the top of the list.
private struct AboutProjectsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AboutMetrics.gapMedium) {
                AboutSectionHeading(title: "Other Projects")

                ForEach(AboutContent.projects) { project in
                    AboutProjectRow(project: project)
                }
            }
            .padding(.trailing, AboutMetrics.gapSmall)
            .frame(maxWidth: .infinity, alignment: .leading)
            .aboutContentShadow()
        }
        .scrollContentBackground(.hidden)
        .fadingScrollEdges()
    }
}

/// One project: its name as the link, and what it is underneath. The address itself stays off the
/// screen, because a name that opens the right page says everything a URL beside it would.
private struct AboutProjectRow: View {
    let project: AboutProject

    var body: some View {
        VStack(alignment: .leading, spacing: AboutMetrics.gapTight) {
            Link(project.name, destination: project.url)
                .font(.playableMedium(AboutMetrics.bodySize))

            Text(project.summary)
                .font(.playableRegular(AboutMetrics.captionSize))
                .foregroundStyle(AboutPalette.text)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
