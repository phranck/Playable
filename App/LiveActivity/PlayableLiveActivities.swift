import SwiftUI
import WidgetKit

/// Entry point of the extension. Every further kind of card joins this list with its own attributes.
@main
struct PlayableLiveActivities: WidgetBundle {
    var body: some Widget {
        PlaybackLiveActivity()
        PreshowLiveActivity()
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
                    CardCover(name: state.cover, edge: 56, folder: .preshow)
                }
                DynamicIslandExpandedRegion(.center) {
                    PreshowTitle(state: state, isStale: isStale)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    PreshowIslandControls(podcast: context.attributes.podcast, state: state, isStale: isStale).padding(.top, 6)
                }
            } compactLeading: {
                CardCover(name: state.cover, edge: 25, folder: .preshow)
            } compactTrailing: {
                PreshowCompactStep(state: state, isStale: isStale)
            } minimal: {
                PreshowMinimalCover(state: state, isStale: isStale)
            }
            .keylineTint(isStale ? nil : Color(rgb: state.stepColor))
        }
    }
}
