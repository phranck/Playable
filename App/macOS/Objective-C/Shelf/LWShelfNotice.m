//
//  LWShelfNotice.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfNotice.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kHeight = 46, kRadius = 22, kPadding = 22, kBottom = 30;
static const NSTimeInterval kSlideTime = 0.35, kStayTime = 6;

@implementation LWShelfNotice {
    LWShelfLettering *_line;
}

+ (instancetype)showText:(NSString *)text in:(NSView *)view withoutMotion:(BOOL)prefersNoMotion {
    let notice = [[self alloc] initWithText:text room:NSWidth(view.bounds) - 2 * kBottom];
    let size = notice.frame.size;
    [notice setFrameOrigin:NSMakePoint(round((NSWidth(view.bounds) - size.width) / 2), NSHeight(view.bounds) - kBottom - size.height)];
    [view addSubview:notice];
    [notice appearWithoutMotion:prefersNoMotion];
    if (view.window) {
        NSAccessibilityPostNotificationWithUserInfo(view.window, NSAccessibilityAnnouncementRequestedNotification, @{NSAccessibilityAnnouncementKey: text});
    }

    @weakify(notice);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kStayTime * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ @strongify(notice); [notice hide]; });
    return notice;
}

- (instancetype)initWithText:(NSString *)text room:(CGFloat)room {
    let line = [[LWShelfLettering alloc] initWithText:text font:[NSFont systemFontOfSize:15] limit:room - 2 * kPadding];
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, ceil(line.width) + 2 * kPadding, kHeight)])) return nil;

    _line = line;
    _text = [text copy];
    self.wantsLayer = YES;
    // In the flipped shelf the free edges keep it in the middle of the lower edge.
    self.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin;
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityStaticTextRole;
    self.accessibilityValue = text;
    return self;
}

- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { return nil; }

- (void)drawRect:(NSRect)dirtyRect {
    [NSColor.shelfTextColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:kRadius yRadius:kRadius] fill];
    [_line drawAtLeft:kPadding middle:NSMidY(self.bounds) color:NSColor.shelfPaperColor];
}

- (void)appearWithoutMotion:(BOOL)prefersNoMotion {
    LWShelfFade(self.layer, 0, 0, 0);
    LWShelfFade(self.layer, 1, prefersNoMotion ? LWShelfFadeTime : kSlideTime, 0);
    if (prefersNoMotion) return;

    let slide = [CABasicAnimation animationWithKeyPath:@"position.y"];
    slide.additive = YES;
    slide.fromValue = @(kHeight + kBottom);
    slide.toValue = @0;
    slide.duration = kSlideTime;
    slide.timingFunction = LWShelfCurve();
    [self.layer addAnimation:slide forKey:@"slide"];
}

- (void)hide {
    LWShelfFade(self.layer, 0, LWShelfFadeTime, 0);
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LWShelfFadeTime * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        [self removeFromSuperview];
    });
}

@end
