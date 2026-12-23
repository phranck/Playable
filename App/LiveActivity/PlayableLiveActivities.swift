import SwiftUI
import WidgetKit

/// Entry point of the extension. Every further kind of card joins this list with its own attributes.
@main
struct PlayableLiveActivities: WidgetBundle {
    var body: some Widget {
        PlaybackLiveActivity()
    }
}

/// Card and Dynamic Island for the playing podcast.
struct PlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlaybackActivityAttributes.self) { context in
            PlaybackCardView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(.cardGround)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CardCover(name: state.cover, edge: 56)
                }
                DynamicIslandExpandedRegion(.center) {
                    PlaybackIslandTitle(state: state)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PlaybackIslandClock(state: state, isStale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) { PlaybackButtons(state: state, showsTitles: true) }.padding(.top, 6)
                }
            } compactLeading: {
                CardCover(name: state.cover, edge: 25)
            } compactTrailing: {
                PlaybackCompactClock(state: state, isStale: context.isStale)
            } minimal: {
                PlaybackMinimalCover(state: state)
            }
            .keylineTint(Color(rgb: state.badgeColor))
        }
    }
}
