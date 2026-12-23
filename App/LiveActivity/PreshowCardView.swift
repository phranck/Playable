import AppIntents
import SwiftUI

/// Lock screen card with the podcast and Listen Live above the steps of the broadcast.
struct PreshowCardView: View {
    /// Podcast the button starts.
    let podcast: String
    /// Latest content from the app.
    let state: PreshowCardState
    /// True once the app has not confirmed the content for a while.
    let isStale: Bool

    var body: some View {
        VStack(spacing: 13) {
            HStack(spacing: 12) {
                CardCover(name: state.cover, edge: 52, folder: .preshow)
                PreshowTitle(state: state, isStale: isStale, lines: 2).frame(maxWidth: .infinity, alignment: .leading)
                if state.offersListening(isStale: isStale) { ListenLiveButton(podcast: podcast, title: state.listenTitle) }
            }
            PreshowSteps(state: state, isStale: isStale)
        }
        .foregroundStyle(.white)
        .padding(14)
    }
}

/// Name of the podcast above the most important fact that is still true.
struct PreshowTitle: View {
    /// Latest content from the app.
    let state: PreshowCardState
    /// True once the content is out of date.
    let isStale: Bool
    /// Most lines a long name may take.
    var lines = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.title).font(.system(size: 17, weight: .semibold)).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
            detail.font(.system(size: 14)).opacity(0.75).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(.white)
        .environment(\.locale, Locale(identifier: state.locale))
    }

    private var detail: Text {
        if let notice = state.currentNotice(isStale: isStale) { return Text(notice) }
        if isStale { return Text(state.lastKnown) }
        guard let since = state.since else { return Text(state.detail ?? " ") }
        /// The system counts on its own in the chosen language. Some languages continue behind the time.
        let parts = state.sinceFormat.components(separatedBy: "%@")
        let time = Text(.currentDate, format: .offset(to: since, allowedFields: [.hour, .minute, .second], maxFieldCount: 1, sign: .never))
        return Text("\(parts.first ?? "")\(time)\(parts.count > 1 ? parts[1] : "")")
    }
}

/// The only action of the card.
struct ListenLiveButton: View {
    /// Podcast to start.
    let podcast: String
    /// Translated name.
    let title: String

    var body: some View {
        Button(intent: ListenLiveIntent(podcast: podcast)) {
            HStack(spacing: 7) {
                Image(systemName: "play.fill").font(.system(size: 13))
                Text(title)
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
        }
        .buttonStyle(CardButtonStyle(isProminent: true))
        .fixedSize()
    }
}

/// Three equal bars. Out of date or over, none of them is marked as current.
struct PreshowSteps: View {
    /// Supplies the names and the current step.
    let state: PreshowCardState
    /// True once the content is out of date.
    let isStale: Bool

    var body: some View {
        HStack(spacing: 5) {
            ForEach(state.steps.indices, id: \.self) { index in
                let isCurrent = index == state.currentStep(isStale: isStale)
                VStack(alignment: .leading, spacing: 5) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isCurrent ? Color(rgb: state.stepColor) : .white.opacity(0.21))
                        .frame(height: 5)
                    Text(state.steps[index]).font(.system(size: 12, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7).opacity(isCurrent ? 1 : 0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .foregroundStyle(.white)
    }
}

extension PreshowCardState {
    /**
     Withholds a step that may no longer be true.
     - Parameter isStale: Whether the system considers the content out of date.
     - Returns: Position in `steps`, or `nil` when no step may be shown as current.
     */
    func currentStep(isStale: Bool) -> Int? {
        guard !isStale, let step, steps.indices.contains(step) else { return nil }
        return step
    }

    /**
     Brings the button back when the app was terminated during a tap.
     - Parameter isStale: Whether the system considers the content out of date.
     */
    func offersListening(isStale: Bool) -> Bool { canListen || isStale }

    /**
     Drops a notice of progress that nobody finishes any more. A result stays.
     - Parameter isStale: Whether the system considers the content out of date.
     */
    func currentNotice(isStale: Bool) -> String? { isStale && !canListen ? nil : notice }
}
