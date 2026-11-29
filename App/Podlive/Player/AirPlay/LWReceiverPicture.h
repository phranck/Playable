//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 cocoa:naut. All rights reserved.
//

@class LWAirPlayReceiver;

NS_ASSUME_NONNULL_BEGIN

/**
 A picture of the actual speaker, where one can be had.

 Two sources, tried in that order. macOS keeps a photograph of every Apple device it knows, filed
 under the model identifier the device announces, so a HomePod or an Apple TV comes out of the system
 itself. A speaker that is not Apple's publishes a picture of itself instead, as part of the
 description a UPnP device serves, and asking it is better than keeping a set of pictures here that
 would go stale the day a new model appears.

 Nothing comes back for a speaker that is neither, and the answer to that is a drawn symbol rather
 than somebody else's hardware.

 Answers are held for as long as the application runs, including the answer that there is none, so a
 list that opens and closes asks the network once per speaker.
 */
@interface LWReceiverPicture : NSObject

/**
 Finds the best picture of a receiver.

 @param receiver The speaker to ask about.
 @param handler  Called on the main thread with the picture, or with nil where there is none. It is
                 called before this returns when the answer was already known, which is what keeps a
                 list from flickering every time it opens.
 */
+ (void)pictureForReceiver:(LWAirPlayReceiver *)receiver
         completionHandler:(void (^)(NSImage *_Nullable picture))handler;

@end

NS_ASSUME_NONNULL_END
