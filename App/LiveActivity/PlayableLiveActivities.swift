import SwiftUI
import WidgetKit

/// Entry point of the extension. Every further kind of card joins this list with its own attributes.
@main
struct PlayableLiveActivities: WidgetBundle {
    var body: some Widget {
        PreshowLiveActivity()
    }
}

/// Card and Dynamic Island for a favorite that is about to go live.
struct PreshowLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PreshowActivityAttributes.self) { context in
            PreshowCardView(podcast: context.attributes.podcast, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(.cardGround.opacity(0.87))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state, isStale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CardCover(name: state.cover, edge: 56)
                }
                DynamicIslandExpandedRegion(.center) {
                    PreshowTitle(state: state, isStale: isStale)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    PreshowIslandControls(podcast: context.attributes.podcast, state: state, isStale: isStale).padding(.top, 6)
                }
            } compactLeading: {
                CardCover(name: state.cover, edge: 25)
            } compactTrailing: {
                PreshowCompactStep(state: state, isStale: isStale)
            } minimal: {
                PreshowMinimalCover(state: state, isStale: isStale)
            }
            .keylineTint(isStale ? nil : Color(rgb: state.stepColor))
        }
    }
}
