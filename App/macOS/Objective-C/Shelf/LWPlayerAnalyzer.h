//
//  LWPlayerAnalyzer.h
//  The bars that show how loud each pitch is.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "NSUserDefaults+Playback.h"

@class LWSpectrumView;

NS_ASSUME_NONNULL_BEGIN

/**
 The row of bars of the menu bar player as a button for the keyboard, the pointer and VoiceOver.

 Pressing it is left to its `action`. It fills whatever size it gets and knows nothing about who delivers the levels.
 */
@interface LWPlayerAnalyzer : LWShelfHotspot

/// Draws the bars and marks.
@property (nonatomic, readonly) LWSpectrumView *row;

/// The color of the bars and marks. White until told otherwise.
@property (nonatomic, strong) NSColor *ink;

/// Whether the bars stand on the floor or grow from the middle. From the floor at first.
@property (nonatomic) LWSpectrumStyle style;

/**
 Shows the loudness.

 @param bands From low to high, each from 0 to 1, or `nil` to let everything rest.
 */
- (void)showLevels:(nullable NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
