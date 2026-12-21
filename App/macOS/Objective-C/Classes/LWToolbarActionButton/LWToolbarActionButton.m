#import "LWToolbarActionButton.h"
#import "LWConstants.h"

@interface LWToolbarActionButton ()
@property (nonatomic, strong) NSTrackingArea *hoverTrackingArea;
@property (nonatomic, assign) BOOL hovered;
@end

@implementation LWToolbarActionButton

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.bordered = NO;
        // Without a tint of its own an accessory-bar button draws its template icon paler than the
        // symbols in the native segmented control beside it, and the two then read as belonging to
        // different bars. The colour is the semantic one, so it still follows the appearance.
        self.contentTintColor = NSColor.controlTextColor;
    }
    return self;
}

// MARK: - Layout

- (NSSize)intrinsicContentSize {
    return NSMakeSize(kLWToolbarItemHeight, kLWToolbarItemHeight);
}

- (NSEdgeInsets)alignmentRectInsets {
    // The matte surface fills the bounds; native bezel outsets would stretch its circle.
    return NSEdgeInsetsZero;
}

// MARK: - Interaction

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverTrackingArea) {
        [self removeTrackingArea:self.hoverTrackingArea];
    }
    self.hoverTrackingArea = [[NSTrackingArea alloc]
        initWithRect:NSZeroRect
             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
               owner:self
            userInfo:nil];
    [self addTrackingArea:self.hoverTrackingArea];
    NSPoint mouse = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    self.hovered = self.window.isKeyWindow && NSPointInRect(mouse, self.visibleRect);
    self.needsDisplay = YES;
}

- (void)mouseEntered:(NSEvent *)event {
    self.hovered = YES;
    self.needsDisplay = YES;
}

- (void)mouseExited:(NSEvent *)event {
    self.hovered = NO;
    self.needsDisplay = YES;
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    self.hovered = NO;
    self.needsDisplay = YES;
}

// MARK: - Drawing

- (BOOL)showsInteractionFeedback {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    CGFloat contrast = 0.10;
    if (!self.enabled) {
        contrast = 0.05;
    } else if (self.showsInteractionFeedback) {
        if (self.highlighted) {
            contrast = 0.28;
        } else if (self.hovered) {
            contrast = 0.18;
        }
    }
    NSColor *fill = [NSColor.windowBackgroundColor blendedColorWithFraction:contrast ofColor:NSColor.labelColor];
    CGFloat radius = NSHeight(self.bounds) / 2;
    NSBezierPath *surface = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius];
    [fill setFill];
    [surface fill];
    [super drawRect:dirtyRect];
}

- (NSRect)focusRingMaskBounds {
    return self.bounds;
}

- (void)drawFocusRingMask {
    CGFloat radius = NSHeight(self.bounds) / 2;
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius] fill];
}

@end
