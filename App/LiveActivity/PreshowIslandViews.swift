import SwiftUI

/// Steps beside the button. Stacked, they would exceed the height of the expanded Dynamic Island.
struct PreshowIslandControls: View {
    /// Podcast the button starts.
    let podcast: String
    /// Latest content from the app.
    let state: PreshowCardState
    /// True once the content is out of date.
    let isStale: Bool

    var body: some View {
        HStack(spacing: 14) {
            PreshowSteps(state: state, isStale: isStale)
            if state.offersListening(isStale: isStale) { ListenLiveButton(podcast: podcast, title: state.listenTitle) }
        }
        .frame(minHeight: 36)
    }
}

/// Current step beside the camera. A symbol stands in while it is unknown.
struct PreshowCompactStep: View {
    /// Latest content from the app.
    let state: PreshowCardState
    /// True once the content is out of date.
    let isStale: Bool

    var body: some View {
        Group {
            if let step = state.currentStep(isStale: isStale) {
                Text(state.steps[step]).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Color(rgb: state.stepColor))
            } else {
                Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(.white.opacity(0.6))
                    .accessibilityLabel(state.currentNotice(isStale: isStale) ?? state.lastKnown)
            }
        }
        .font(.system(size: 14, weight: .semibold))
    }
}

/// Round cover with a ring in the color of the step, shown while another card shares the island.
struct PreshowMinimalCover: View {
    /// Latest content from the app.
    let state: PreshowCardState
    /// True once the content is out of date.
    let isStale: Bool

    var body: some View {
        CardCover(name: state.cover, edge: 25, folder: .preshow)
            .clipShape(.circle)
            .padding(2)
            .overlay {
                Circle().strokeBorder(state.currentStep(isStale: isStale) == nil ? .white.opacity(0.35) : Color(rgb: state.stepColor), lineWidth: 2)
            }
            .accessibilityElement()
            .accessibilityLabel(state.title)
    }
}
