import SwiftUI

/// Name, broadcast state and listeners in the expanded Dynamic Island.
struct PlaybackIslandTitle: View {
    /// Latest content from the app.
    let state: PlaybackCardState

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(state.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
            HStack(spacing: 10) {
                if let badge = state.badge { CardBadge(text: badge, color: state.badgeColor) }
                PlaybackListeners(state: state)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Running time at the right edge of the expanded Dynamic Island, centered on the cover.
struct PlaybackIslandClock: View {
    /// Latest content from the app.
    let state: PlaybackCardState
    /// True once the system no longer accepts updates.
    let isStale: Bool

    var body: some View {
        if !isStale {
            PlaybackClock(state: state)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(height: 56)
        }
    }
}

/// Running time beside the camera. A symbol stands in while there is no time to show.
struct PlaybackCompactClock: View {
    /// Latest content from the app.
    let state: PlaybackCardState
    /// True once the system no longer accepts updates.
    let isStale: Bool

    var body: some View {
        Group {
            if isStale || (state.startedAt == nil && state.stoppedClock == nil) {
                Image(systemName: "dot.radiowaves.left.and.right").accessibilityLabel(state.detail ?? state.title)
            } else {
                PlaybackClock(state: state)
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(Color.islandClock)
    }
}

/// Round cover with a ring in the color of the broadcast state, shown while another app shares the island.
struct PlaybackMinimalCover: View {
    /// Latest content from the app.
    let state: PlaybackCardState

    var body: some View {
        CardCover(name: state.cover, edge: 25)
            .clipShape(.circle)
            .padding(2)
            .overlay { Circle().strokeBorder(Color(rgb: state.badgeColor), lineWidth: 2) }
            .accessibilityElement()
            .accessibilityLabel(state.title)
    }
}
