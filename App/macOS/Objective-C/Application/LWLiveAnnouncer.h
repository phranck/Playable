//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

/**
 Says when a podcast nobody here follows goes live.

 A podcast somebody follows is announced by the backend: it sends a notification and the system shows
 it. Everything else reaches the app as a silent push, which shows and sounds nothing, and this is
 what turns one of those into a notification of its own. It carries the same words as the one the
 backend sends, from the same localization keys, so the two read the same on screen.

 How much it says is `otherLiveAnnouncement` in the settings, which starts at nothing, because this is
 a notification Podlive did not make before.

 Two things arrive for the same event, a silent push and a LiveQuery update, and both post
 `LWPushNotificationChannelStateUpdated`. This announces a state once per channel and ignores the
 second, so whichever comes first is the one heard.
 */
@interface LWLiveAnnouncer : NSObject

@property (class, nonatomic, readonly) LWLiveAnnouncer *sharedAnnouncer;

- (instancetype)init NS_UNAVAILABLE;

/// Starts watching for channels going live. Calling it twice changes nothing.
- (void)startListening;

/// Stops watching. Nothing is announced afterwards.
- (void)stopListening;

@end

NS_ASSUME_NONNULL_END
