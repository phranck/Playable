//
//  LWShortcutBadge.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShortcutBadge.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kHeight = 22, kPadding = 6, kRadius = 7;
static const CGSize kUprightSize = {22, 36};
/// The distance between the middles of two keys that stand one above the other.
static const CGFloat kKeyStep = 14;
static const CGFloat kLongest = 120;
static const NSTimeInterval kAppearTime = 0.25, kVanishTime = 0.15;
static const CGFloat kStart = 0.5;

@implementation LWShortcutSpot

- (instancetype)initWithShortcut:(LWShortcut *)shortcut frame:(CGRect)frame upright:(BOOL)isUpright {
    if (!(self = [super init])) return nil;

    _shortcut = shortcut;
    _frame = frame;
    _upright = isUpright;
    return self;
}

@end

@implementation LWShortcutBadge

+ (NSFont *)font { return [NSFont systemFontOfSize:12 weight:LWShelfStrongWeight]; }

+ (CGSize)sizeForShortcut:(LWShortcut *)shortcut upright:(BOOL)isUpright {
    if (isUpright) return kUprightSize;
    return CGSizeMake(MAX(kHeight, ceil([shortcut.text sizeWithAttributes:@{NSFontAttributeName: self.font}].width) + 1 + 2 * kPadding), kHeight);
}

- (void)showSpot:(LWShortcutSpot *)spot scale:(CGFloat)scale contrast:(BOOL)needsContrast {
    let text = spot.shortcut.text;
    let keys = spot.isUpright ? @[[text substringToIndex:1], [text substringFromIndex:1]] : @[text];
    LWShelfAtOnce(^{
        self.opacity = 0;
        self.frame = spot.frame;
        self.cornerRadius = kRadius;
        self.backgroundColor = NSColor.whiteColor.CGColor;
        self.borderWidth = needsContrast ? 1 : 0.5;
        self.borderColor = [NSColor colorWithWhite:0 alpha:needsContrast ? 1 : 0.18].CGColor;
        self.shadowOpacity = 0.3F;
        self.shadowRadius = 3;
        self.shadowOffset = CGSizeMake(0, 1);
        let path = CGPathCreateWithRoundedRect(self.bounds, kRadius, kRadius, NULL);
        self.shadowPath = path;
        CGPathRelease(path);

        let size = self.bounds.size;
        for (NSUInteger i = 0; i < keys.count; i++) {
            id picture = [LWShelfPictures lineWithText:keys[i] font:LWShortcutBadge.font tracking:0 color:[NSColor colorWithShelfValue:0x15181c]
                                               upright:NO limit:kLongest scale:scale];
            let line = [LWShelfPictures sizeOfPicture:picture scale:scale];
            let middle = size.height / 2 + ((CGFloat)i - (CGFloat)(keys.count - 1) / 2) * kKeyStep;
            let key = CALayer.layer;
            key.contents = picture;
            key.contentsScale = scale;
            key.frame = CGRectMake(round((size.width - line.width) / 2 * scale) / scale, round((middle - line.height / 2) * scale) / scale, line.width, line.height);
            [self addSublayer:key];
        }
    });
}

- (void)appearGrowing:(BOOL)grows {
    LWShelfFade(self, 1, kVanishTime, 0);
    if (!grows) return;

    let grow = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    grow.fromValue = @(kStart);
    grow.duration = kAppearTime;
    // It swings a little beyond its size.
    grow.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2F :1.4F :0.4F :1];
    [self addAnimation:grow forKey:@"grow"];
}

- (void)vanish {
    LWShelfFade(self, 0, kVanishTime, 0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kVanishTime * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self removeFromSuperlayer]; });
}

@end
