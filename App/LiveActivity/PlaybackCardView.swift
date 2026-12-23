import AppIntents
import SwiftUI

/// Lock screen card with the cover on the left and the broadcast on the right. It is exactly 160 points high.
struct PlaybackCardView: View {
    /// Latest content from the app.
    let state: PlaybackCardState
    /// True once the system no longer accepts updates, so the clock can no longer be trusted.
    let isStale: Bool

    var body: some View {
        HStack(spacing: 14) {
            CardCover(name: state.cover, edge: 132)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    if let badge = state.badge { CardBadge(text: badge, color: state.badgeColor) }
                    Spacer(minLength: 0)
                    if !isStale { PlaybackClock(state: state).font(.system(size: 16, weight: .semibold)) }
                }
                Text(state.title).font(.system(size: 17, weight: .semibold)).lineLimit(1).padding(.top, 9)
                /// A missing or shrunken creator keeps its line, so the buttons never move.
                Text(state.detail ?? " ").font(.system(size: 14)).opacity(0.75)
                    .lineLimit(1).minimumScaleFactor(0.8).frame(height: 17).padding(.top, 2)
                HStack(spacing: 8) {
                    PlaybackButtons(state: state, showsTitles: false)
                    Spacer(minLength: 0)
                    PlaybackListeners(state: state)
                }
                .padding(.top, 12)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background { CardClouds(colors: state.colors) }
    }
}

/// Pause or Play next to Stop. Connecting offers Stop alone, just like the app.
struct PlaybackButtons: View {
    /// Supplies the actions, their names and the podcast they apply to.
    let state: PlaybackCardState
    /// The expanded Dynamic Island has room for words and stretches both buttons.
    let showsTitles: Bool

    var body: some View {
        if let primary = state.primary {
            button(primary, title: state.primaryTitle ?? "", symbol: primary == .pause ? "pause.fill" : "play.fill")
        }
        button(.stop, title: state.stopTitle, symbol: "stop.fill")
    }

    /// Builds one button. The symbol alone still speaks its title.
    private func button(_ button: PlaybackButton, title: String, symbol: String) -> some View {
        Button(intent: PlaybackCommandIntent(button: button, podcast: state.podcast)) {
            HStack(spacing: 7) {
                Image(systemName: symbol).frame(width: 18)
                if showsTitles { Text(title) }
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: showsTitles ? .infinity : nil, maxHeight: .infinity)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(title)
    }
}

/// Number of listeners behind a symbol.
struct PlaybackListeners: View {
    /// Supplies the number and its spoken form.
    let state: PlaybackCardState

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "person.2.fill").font(.system(size: 12))
            Text(state.listeners).font(.system(size: 14)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .foregroundStyle(.white.opacity(0.85))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.listenersLabel)
    }
}

/// Running time that counts without updates, or the reading at which it stopped. Empty while connecting.
struct PlaybackClock: View {
    /// Supplies the origin or the stopped reading.
    let state: PlaybackCardState

    var body: some View {
        if let start = state.startedAt {
            /// A running clock claims all available width, so an invisible sample reserves only what it needs.
            Text(start.timeIntervalSinceNow > -3600 ? "00:00" : "00:00:00").hidden().overlay(alignment: .trailing) {
                Text(timerInterval: start...Date.distantFuture, countsDown: false)
                    .multilineTextAlignment(.trailing)
                    .minimumScaleFactor(0.6)
            }
            .monospacedDigit()
            .lineLimit(1)
        } else if let clock = state.stoppedClock {
            Text(clock).monospacedDigit().lineLimit(1).opacity(0.75)
        }
    }
}
