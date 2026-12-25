//
//  LWChaptersFile.h
//  Reads the chapters a feed names in a file of its own.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWEpisode.h"

NS_ASSUME_NONNULL_BEGIN

/// The largest file with chapters that is loaded, in bytes.
FOUNDATION_EXPORT const NSUInteger LWChaptersFileLargestSize;

/**
 Reads a file with chapters as Podcasting 2.0 describes it.

 Somebody else has written it, so everything that is no chapter is left out: one without a title or a time, and one
 that asks not to be listed.

 @param data    The content of the file, a JSON object with `chapters`.
 @param address Where the file came from, which relative links belong to.
 @return The chapters in their order. Empty where there is none.
 */
FOUNDATION_EXPORT NSArray<LWEpisodeChapter *> *LWChaptersFromFile(NSData *data, NSURL *_Nullable address);

NS_ASSUME_NONNULL_END
