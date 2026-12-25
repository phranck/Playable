//
//  LWPlayerAnalyzer.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerAnalyzer.h"
#import "LWShelfMotion.h"
#import "LWSpectrumView.h"
#import "Macros.h"

/// As many bars as the stream has bands.
static const NSUInteger kBands = 64;

/// The bars at rest.
static NSArray<NSNumber *> *Silence(void) {
    let bands = [NSMutableArray<NSNumber *> new];
    while (bands.count < kBands) [bands addObject:@0];
    return bands;
}

@implementation LWPlayerAnalyzer

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    _row = [[LWSpectrumView alloc] initWithFrame:self.bounds];
    _row.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _row.wantsLayer = YES;
    _row.accessibilityElement = NO;
    _row.tintColor = NSColor.whiteColor;
    _row.bands = Silence();
    [self addSubview:_row];
    self.layer.cornerRadius = 8;
    self.accessibilityLabel = NSLocalizedString(@"Change Sound Bar Style", @"VoiceOver label of the analyzer in the player");
    [self tellStyle];
    return self;
}

- (NSColor *)ink { return self.row.tintColor; }
- (void)setInk:(NSColor *)ink { self.row.tintColor = ink; }
- (LWSpectrumStyle)style { return self.row.style; }

- (void)setStyle:(LWSpectrumStyle)style {
    if (style == self.style) return;

    LWShelfDissolve(self.row.layer, LWShelfFadeTime);
    self.row.style = style;
    [self tellStyle];
    NSAccessibilityPostNotification(self, NSAccessibilityValueChangedNotification);
}

- (void)tellStyle {
    self.accessibilityValue = self.style == LWSpectrumStyleFromTheMiddle ? NSLocalizedString(@"From the Middle", @"VoiceOver value of the analyzer in the player")
                                                                         : NSLocalizedString(@"From the Bottom", @"VoiceOver value of the analyzer in the player");
}

- (void)showLevels:(NSArray<NSNumber *> *)bands {
    if (!bands) {
        LWShelfDissolve(self.row.layer, LWShelfFadeTime);
        // Without bands the marks forget their peaks.
        self.row.bands = @[];
    }
    self.row.bands = bands ?: Silence();
}

@end
