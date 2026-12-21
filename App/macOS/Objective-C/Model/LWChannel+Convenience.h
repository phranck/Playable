//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannel.h"

@interface LWChannel (Convenience)

+ (LWChannelState)channelStateForStateString:(NSString *_Nonnull)stateString;

/// The word the backend uses for that state, which is also what its localization keys are built from.
+ (NSString *_Nonnull)stateStringForChannelState:(LWChannelState)state;
+ (LWStreamingBackend)streamingBackendForBackendString:(NSString *_Nonnull)backendString;

@end
