//
//  Created by Frank Gregor on 04/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

/**
 Which appearance Playable runs in.

 The raw values are stored, so an existing choice keeps its meaning if this list ever grows.
 */
typedef NS_ENUM(NSInteger, LWApplicationAppearance) {
    LWApplicationAppearanceLight = 0,
    LWApplicationAppearanceDark  = 1,

    /// Whatever macOS is set to, including when it changes by itself at sunset.
    LWApplicationAppearanceAuto  = 2
};

@interface NSAppearance (Playable)

/**
 The appearance Playable runs in, remembered between launches.

 Setting it takes effect at once, across every window the app has open and every one it opens later.
 There is nothing to apply per window: the whole application carries one appearance, which is what
 AppKit is built around.

 A new installation follows the system.
 */
@property (class, nonatomic) LWApplicationAppearance applicationAppearance;

/**
 Hands the remembered appearance to AppKit.

 Called once at launch, before the first window is built.
 */
+ (void)applyApplicationAppearance;

@end
