//
//  LWPlayerWindow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerWindow.h"
#import "Macros.h"

@implementation LWPlayerWindow

- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, 10, 10) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
                              backing:NSBackingStoreBuffered defer:NO];
    if (!self) return nil;

    // The device is graphite in the light appearance of the system as well.
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.titleVisibility = NSWindowTitleHidden;
    self.titlebarAppearsTransparent = YES;
    // The title bar would lie over the device and take its clicks.
    for (NSView *part in self.contentView.superview.subviews) part.hidden = part != self.contentView;
    self.releasedWhenClosed = NO;
    self.opaque = NO;
    self.backgroundColor = NSColor.clearColor;
    self.hasShadow = YES;
    self.tabbingMode = NSWindowTabbingModeDisallowed;
    self.collectionBehavior = NSWindowCollectionBehaviorManaged | NSWindowCollectionBehaviorFullScreenNone;
    self.animationBehavior = NSWindowAnimationBehaviorNone;
    return self;
}

- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return YES; }
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen { return frame; }

- (BOOL)isSeen { return self.isVisible && (self.occlusionState & NSWindowOcclusionStateVisible) != 0; }
- (BOOL)isMovedByHand { return (NSEvent.pressedMouseButtons & 1) != 0; }
- (void)announce:(NSString *)text { LWPostAnnouncement(text, self); }

@end
