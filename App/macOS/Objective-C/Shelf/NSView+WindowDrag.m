//
//  NSView+WindowDrag.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "NSView+WindowDrag.h"

@implementation NSView (WindowDrag)
- (BOOL)keepsDragOfPress:(NSEvent *)press { return NO; }
- (void)pressBecameWindowDrag {}
@end

@implementation NSScroller (WindowDrag)
- (BOOL)keepsDragOfPress:(NSEvent *)press { return YES; }
@end

@implementation NSText (WindowDrag)
- (BOOL)keepsDragOfPress:(NSEvent *)press { return self.isSelectable; }
@end

@implementation NSTextField (WindowDrag)
- (BOOL)keepsDragOfPress:(NSEvent *)press { return self.isEnabled && self.isSelectable; }
@end
