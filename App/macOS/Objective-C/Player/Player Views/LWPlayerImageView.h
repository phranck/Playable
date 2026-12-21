//
//  Created by Frank Gregor on 13/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//


typedef NS_ENUM(NSInteger, LWPlayerImageType) {
    LWPlayerImageTypeUndefined = -1,
    LWPlayerImageTypeTimer     = 0,
    LWPlayerImageTypeListener  = 1
};


@interface LWPlayerImageView : NSView

+ (instancetype)viewWithSize:(NSSize)viewSize;
+ (instancetype)viewWithSize:(NSSize)viewSize imageType:(LWPlayerImageType)imageType;
- (instancetype)initWithFrame:(NSRect)frameRect NS_UNAVAILABLE;

@property (nonatomic, assign) LWPlayerImageType imageType;
@property (nonatomic, strong) NSColor *tintColor;

@end
