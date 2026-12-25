//
//  LWShortcutRoom.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreGraphics/CoreGraphics.h>

/// A spine on which the badge of a shortcut can stand.
@protocol LWShortcutRoom <NSObject>

/// The area between the name and everything below it, in points of the spine. Badges stand at its lower end. Empty where nothing is painted yet.
@property (nonatomic, readonly) CGRect freeRoom;

@end
