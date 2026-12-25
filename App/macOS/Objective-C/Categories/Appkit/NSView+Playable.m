//
//  Created by Frank Gregor on 05.01.15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

#import <objc/runtime.h>
#import <CoreImage/CoreImage.h>

#import "NSView+Playable.h"
#import "NSColor+Playable.h"
#import "NSUserDefaults+Playable.h"

@implementation NSView (Playable)

+ (void)load {
    static dispatch_once_t once_token;
    dispatch_once(&once_token,  ^{
        Class class = [self class];

        // init:
        SEL orignalInitSelector = @selector(init);
        SEL swizzledInitSelector = @selector(init_ccn);
        Method originalInitMethod = class_getInstanceMethod(class, orignalInitSelector);
        Method swizzledInitMethod = class_getInstanceMethod(class, swizzledInitSelector);

        BOOL didAddMethod = class_addMethod(class, orignalInitSelector,
                                            method_getImplementation(swizzledInitMethod),
                                            method_getTypeEncoding(swizzledInitMethod));

        if (didAddMethod) {
            class_replaceMethod(class, swizzledInitSelector,
                                method_getImplementation(originalInitMethod),
                                method_getTypeEncoding(originalInitMethod));
        } else {
            method_exchangeImplementations(originalInitMethod, swizzledInitMethod);
        }

        // initWithFrame:
        SEL orignalInitWithFrameSelector = @selector(initWithFrame:);
        SEL swizzledInitWithFrameSelector = @selector(init_ccn_WithFrame:);
        Method originalInitWithFrameMethod = class_getInstanceMethod(class, orignalInitWithFrameSelector);
        Method swizzledInitWithFrameMethod = class_getInstanceMethod(class, swizzledInitWithFrameSelector);

        didAddMethod = class_addMethod(class, orignalInitWithFrameSelector,
                                       method_getImplementation(swizzledInitWithFrameMethod),
                                       method_getTypeEncoding(swizzledInitWithFrameMethod));

        if (didAddMethod) {
            class_replaceMethod(class, swizzledInitWithFrameSelector,
                                method_getImplementation(originalInitWithFrameMethod),
                                method_getTypeEncoding(originalInitWithFrameMethod));
        } else {
            method_exchangeImplementations(originalInitWithFrameMethod, swizzledInitWithFrameMethod);
        }
    });
}

// MARK: - Method Swizzling

- (instancetype)init_ccn_WithFrame:(NSRect)frame {
    self = [self init_ccn_WithFrame:frame];
    if (!self) return nil;

    [self _configureComponent];

    return self;
}

- (instancetype)init_ccn {
    self = [self init_ccn];
    if (!self) return nil;

    [self _configureComponent];

    return self;
}

- (void)_configureComponent {
    self.wantsLayer = YES;
}

// MARK: - Managing Views

+ (NSVisualEffectView *)frostedBackgroundView {
    let frostedView = NSVisualEffectView.new;
    frostedView.translatesAutoresizingMaskIntoConstraints = NO;
    frostedView.material = NSVisualEffectMaterialHUDWindow;
    frostedView.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    frostedView.state = NSVisualEffectStateActive;

    return frostedView;
}

- (void)desaturateWhilstWindowIsInactive {
    let center = NSNotificationCenter.defaultCenter;
    let names = @[ NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification,
                   NSWindowDidBecomeMainNotification, NSWindowDidResignMainNotification ];

    for (NSNotificationName name in names) {
        [center removeObserver:self name:name object:nil];
    }
    [center removeObserver:self name:LWDidChangeDesaturationSettingNotification object:nil];

    if (!self.window) {
        return;
    }

    for (NSNotificationName name in names) {
        [center addObserver:self selector:@selector(updateWindowActivityDesaturation) name:name object:self.window];
    }

    // The setting can be turned round whilst the window sits there, and every view that follows it has
    // to let its colour back in at that moment rather than at the next time the window is left.
    [center addObserver:self selector:@selector(updateWindowActivityDesaturation) name:LWDidChangeDesaturationSettingNotification object:nil];

    [self updateWindowActivityDesaturation];
}

- (void)updateWindowActivityDesaturation {
    // A window that has never been on screen counts as the active one, so nothing is drawn colourless
    // before the window has even appeared.
    let active = (self.window == nil || self.window.isKeyWindow || self.window.isMainWindow);
    let colourless = (!active && NSUserDefaults.standardUserDefaults.desaturatesWhenWindowIsInactive);

    self.wantsLayer = YES;
    self.contentFilters = (colourless ? @[ [CIFilter filterWithName:@"CIPhotoEffectMono"] ] : @[]);
}

- (void)addVibrancyBlendingMode:(NSVisualEffectBlendingMode)mode {
    Class vibrantClass = [NSVisualEffectView class];
    if (vibrantClass) {
        NSVisualEffectView *vibrant = [[vibrantClass alloc] initWithFrame:self.bounds];
        [vibrant setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
        // uncomment for dark mode instead of light mode
//        [vibrant setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameVibrantDark]];
        [vibrant setBlendingMode:mode];
        [self addSubview:vibrant positioned:NSWindowBelow relativeTo:nil];
    }
}

// MARK: - Custom Accessors

- (NSColor *)backgroundColor {
    return objc_getAssociatedObject(self, @selector(backgroundColor));
}

- (void)setBackgroundColor:(NSColor *)backgroundColor {
    objc_setAssociatedObject(self, @selector(backgroundColor), backgroundColor, OBJC_ASSOCIATION_COPY_NONATOMIC);
    self.wantsLayer = YES;
    self.layer.backgroundColor = backgroundColor.CGColor;
    [self setNeedsDisplay:YES];
}

@end
