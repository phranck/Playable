//
//  LWShelfTag.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfTag.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kTop = 16, kHeight = 24, kPadding = 8, kRadius = 7, kLongest = 320;
/// The weight 650 of San Francisco.
static const NSFontWeight kWeight = 0.35;

@implementation LWShelfTag {
    CALayer *_line;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;

    self.opacity = 0;
    self.cornerRadius = kRadius;
    self.backgroundColor = NSColor.whiteColor.CGColor;
    self.shadowOpacity = 0.3F;
    self.shadowRadius = 3;
    self.shadowOffset = CGSizeMake(0, 1);
    _line = CALayer.layer;
    [self addSublayer:_line];
    return self;
}

- (void)showName:(NSString *)name at:(CGFloat)middle within:(CGFloat)limit scale:(CGFloat)scale {
    id line = [LWShelfPictures lineWithText:name font:[NSFont systemFontOfSize:12 weight:kWeight] tracking:0
                                      color:[NSColor colorWithShelfValue:0x15181c] upright:NO limit:kLongest scale:scale];
    let size = [LWShelfPictures sizeOfPicture:line scale:scale];
    let width = ceil(size.width) + 2 * kPadding;
    LWShelfAtOnce(^{
        self.frame = CGRectMake(round(MIN(limit - width - kPadding, MAX(kPadding, middle - width / 2))), kTop, width, kHeight);
        let path = CGPathCreateWithRoundedRect(self.bounds, kRadius, kRadius, NULL);
        self.shadowPath = path;
        CGPathRelease(path);
        self->_line.contents = line;
        self->_line.frame = CGRectMake(kPadding, round((kHeight - size.height) / 2 * scale) / scale, size.width, size.height);
    });
    LWShelfFade(self, 1, LWShelfFadeTime, 0);
}

- (void)hide { LWShelfFade(self, 0, LWShelfFadeTime, 0); }

@end
