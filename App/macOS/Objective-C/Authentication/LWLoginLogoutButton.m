//
//  Created by Frank Gregor on 11/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWLoginLogoutButton.h"
#import "NSImage+Playable.h"

@interface LWLoginLogoutButtonCell : NSButtonCell
@end

@implementation LWLoginLogoutButtonCell
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)controlView {
    LWLoginLogoutButton *button = (LWLoginLogoutButton *)controlView;
    if (button.symbolName.length > 0) {
        [super drawImage:image withFrame:frame inView:controlView];
        return;
    }
    // Leave the action surface visible around an avatar, including its hover and press feedback.
    NSRect portrait = NSInsetRect(button.bounds, 4, 4);
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithOvalInRect:portrait] addClip];
    // Toolbar cells desaturate even non-template images in inactive windows. Photographs keep
    // their colors; only symbols above use the native toolbar tint.
    CGFloat side = MIN(image.size.width, image.size.height);
    NSRect crop = NSMakeRect((image.size.width - side) / 2, (image.size.height - side) / 2, side, side);
    [image drawInRect:portrait
             fromRect:crop
            operation:NSCompositingOperationSourceOver
             fraction:(button.enabled ? 1.0 : 0.5)respectFlipped:YES
                hints:nil];
    [NSGraphicsContext restoreGraphicsState];
}
@end

@implementation LWLoginLogoutButton

+ (Class)cellClass {
    return LWLoginLogoutButtonCell.class;
}

+ (instancetype)buttonWithImage:(NSImage *)image actionHandler:(LWButtonActionhandler)actionHandler {
    let button = LWLoginLogoutButton.new;
    button.title = @"";
    button.imagePosition = NSImageOnly;
    button.bezelStyle = NSBezelStyleAccessoryBar;
    button.imageScaling = NSImageScaleProportionallyUpOrDown;
    button.wantsLayer = YES;
    button.image = image;
    button.actionHandler = actionHandler;

    return button;
}

// MARK: - Content

- (void)setSymbolName:(NSString *)symbolName {
    _symbolName = [symbolName copy];
    self.imageScaling = NSImageScaleNone;
    [super setImage:(symbolName.length > 0 ? [NSImage toolbarActionSymbolNamed:symbolName
                                                                   description:self.accessibilityLabel]
                                           : nil)];
    [self setNeedsLayout:YES];
}

- (void)setImage:(NSImage *)image {
    _symbolName = nil;
    self.imageScaling = NSImageScaleProportionallyUpOrDown;
    [super setImage:image];
    [self setNeedsLayout:YES];
}

@end
