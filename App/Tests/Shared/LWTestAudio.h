//
//  LWTestAudio.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWTestServer.h"

NS_ASSUME_NONNULL_BEGIN

/// An episode that exists only in the test.
@interface LWTestAudio : NSObject

/// @param seconds The length of the tone.
/// @return A WAV file with 8,000 samples per second and one channel.
+ (NSData *)toneOf:(NSTimeInterval)seconds;

/// @param file    The whole file.
/// @param request Names the part.
/// @return What a server that knows parts of files answers.
+ (LWTestAnswer *)answerWithFile:(NSData *)file forRequest:(NSURLRequest *)request;

@end

NS_ASSUME_NONNULL_END
