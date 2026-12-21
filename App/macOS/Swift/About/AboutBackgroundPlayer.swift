//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import AVFoundation

/**
 Plays the clip behind the About panel, over and over, without sound.

 `AVPlayerLooper` is what makes the repeat seamless. Restarting a single item on its end notification
 leaves a visible gap, because the player has to seek back before it can draw again, whilst the looper
 keeps a second copy of the item queued behind the one playing.

 The picture runs forwards and then backwards, and nothing here does that. The reversed pass is written
 into the file, so this player only ever moves forwards. `AboutContent.backgroundClipURL` says how.

 The panel owns the playing and the stopping rather than the view, so the clip is not left running
 behind a window nobody can see.
 */
@MainActor
final class AboutBackgroundPlayer {
    /// The player to draw, or nil where no clip ships with the app.
    let player: AVQueuePlayer?

    private var looper: AVPlayerLooper?

    init(clipURL: URL?) {
        guard let clipURL else {
            player = nil
            return
        }

        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = true

        // Held for as long as the panel exists. Letting go of it empties the queue and the picture
        // stops at the end of the first pass.
        looper = AVPlayerLooper(player: queuePlayer, templateItem: AVPlayerItem(url: clipURL))

        player = queuePlayer
    }
}

// MARK: - API

extension AboutBackgroundPlayer {
    /// Starts the clip at the reduced rate. Setting the rate is what starts playback, so there is no
    /// separate `play()` that would run it at full speed for a frame first.
    func start() {
        player?.rate = AboutMetrics.backgroundPlaybackRate
    }

    func stop() {
        player?.pause()
    }
}
