#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import "Manager Area/LWChannelManager.h"
#import "Authentication/LWLoginLogoutButton.h"
#import "Categories/Appkit/NSImage+Podlive.h"
#import "Application/LWApplicationViewController.h"

@interface LWApplicationViewController (FilterCheck)
- (void)setChannelFilterCriteria:(LWChannelFilterCriteria)criteria enabled:(BOOL)enabled;
- (void)showChannelFilterCriteriaAsSelected:(LWChannelFilterCriteria)criteria;
@end

// Preserve the production toolbar delegate and controls, but never load an account or the app view.
@interface LWToolbarFixture : LWApplicationViewController <NSToolbarDelegate>
@property (nonatomic, strong) LWLoginLogoutButton *testAccount;
@property (nonatomic) NSInteger chosenFilter;
@end
@implementation LWToolbarFixture
- (LWLoginLogoutButton *)authenticateButton {
    return self.testAccount;
}
- (void)applyChannelFilterCriteria:(LWChannelFilterCriteria)criteria {
    self.chosenFilter = criteria;
}
@end

@interface NSButton (SearchCheck)
- (void)setOpen:(BOOL)open animated:(BOOL)animated;
- (void)beginSearchInteraction;
- (void)stepOpening:(CADisplayLink *)link;
@end

@interface LWTestFrame : NSObject
@property CFTimeInterval timestamp;
@end
@implementation LWTestFrame
@end

@interface LWTestWindow : NSWindow
@property CGFloat testScale;
@end
@implementation LWTestWindow
- (CGFloat)backingScaleFactor {
    return self.testScale;
}
@end

static NSUInteger failures;

static void Check(BOOL condition, NSString *message) {
    NSLog(@"%@: %@", condition ? @"PASS" : @"FAIL", message);
    failures += !condition;
}

static void CheckSymbol(NSImage *image, CGFloat height) {
    Check(image.isTemplate && fabs(NSHeight(image.inkBounds) - height) <= 0.5,
          [NSString stringWithFormat:@"Toolbar symbol has a %.0f-point visible height and native tint (actual: %.1f)",
                                     height, NSHeight(image.inkBounds)]);
}

static NSBitmapImageRep *RenderButton(NSButton *button) {
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                       pixelsWide:ceil(NSWidth(button.bounds))
                                                                       pixelsHigh:ceil(NSHeight(button.bounds))
                                                                    bitsPerSample:8
                                                                  samplesPerPixel:4
                                                                         hasAlpha:YES
                                                                         isPlanar:NO
                                                                   colorSpaceName:NSDeviceRGBColorSpace
                                                                      bytesPerRow:0
                                                                     bitsPerPixel:0];
    [button layoutSubtreeIfNeeded];
    [button cacheDisplayInRect:button.bounds toBitmapImageRep:bitmap];
    return bitmap;
}

static NSColor *ButtonSurface(NSButton *button) {
    NSBitmapImageRep *bitmap = RenderButton(button);
    return [[bitmap colorAtX:2 y:bitmap.pixelsHigh / 2] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
}

static void CheckToolbarButtonAppearance(NSButton *button, BOOL feedback) {
    Check(!button.isBordered, @"Toolbar button does not draw a glass bezel");
    Check(fabs(NSHeight(button.bounds) - 36) < 0.01,
          @"Matte button has a 36-point height without native bezel alignment outsets");
    [button updateTrackingAreas];
    BOOL tracksHover = NO;
    for (NSTrackingArea *area in button.trackingAreas) {
        tracksHover |= area.owner == button && (area.options & NSTrackingMouseEnteredAndExited) &&
                       (area.options & NSTrackingInVisibleRect);
    }
    Check(tracksHover, @"Hover follows the visible button bounds, including the expanded search");
    NSEvent *enter = [NSEvent enterExitEventWithType:NSEventTypeMouseEntered
                                            location:NSZeroPoint
                                       modifierFlags:0
                                           timestamp:0
                                        windowNumber:button.window.windowNumber
                                             context:nil
                                         eventNumber:0
                                      trackingNumber:0
                                            userData:NULL];
    NSEvent *exit = [NSEvent enterExitEventWithType:NSEventTypeMouseExited
                                           location:NSZeroPoint
                                      modifierFlags:0
                                          timestamp:0
                                       windowNumber:button.window.windowNumber
                                            context:nil
                                        eventNumber:0
                                     trackingNumber:0
                                           userData:NULL];
    [button mouseExited:exit];
    NSColor *normal = ButtonSurface(button);
    Check(normal.alphaComponent > 0.95, @"Matte button surface is visible at rest");
    NSBitmapImageRep *bitmap = RenderButton(button);
    Check([bitmap colorAtX:0 y:0].alphaComponent < 0.1, @"Button surface has rounded corners");
    [button mouseEntered:enter];
    NSColor *hover = ButtonSurface(button);
    Check(feedback ? fabs(hover.redComponent - normal.redComponent) > 0.025
                   : fabs(hover.redComponent - normal.redComponent) < 0.001,
          feedback ? @"Closed button shows hover feedback" : @"Open search keeps its surface on hover");
    [button highlight:YES];
    NSColor *pressed = ButtonSurface(button);
    Check(feedback ? fabs(pressed.redComponent - hover.redComponent) > 0.025
                   : fabs(pressed.redComponent - normal.redComponent) < 0.001,
          feedback ? @"Closed button shows press feedback" : @"Open search keeps its surface when pressed");
    [button highlight:NO];
    [button mouseExited:exit];
    Check(fabs(ButtonSurface(button).redComponent - normal.redComponent) < 0.001,
          @"Leaving and releasing restores the idle surface");
}

static void CaptureControls(NSView *view, NSString *name) {
    NSString *directory = NSProcessInfo.processInfo.environment[@"PODLIVE_CHECK_IMAGES"];
    if (!directory)
        return;
    // Layer-cached snapshots omit the selected segment's Liquid Glass content. Capture only this
    // isolated test window from the compositor so the complete toolbar is visible for inspection.
    if (NSProcessInfo.processInfo.environment[@"PODLIVE_CHECK_ACTIVATE"]) {
        [NSApp activateIgnoringOtherApps:YES];
    }
    [view.window makeKeyAndOrderFront:nil];
    [view layoutSubtreeIfNeeded];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:0.2];
    while (deadline.timeIntervalSinceNow > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny
                                            untilDate:deadline
                                               inMode:NSDefaultRunLoopMode
                                              dequeue:YES];
        if (event)
            [NSApp sendEvent:event];
    }
    NSTask *capture = NSTask.new;
    capture.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/screencapture"];
    capture.arguments = @[
        @"-x", @"-o", [NSString stringWithFormat:@"-l%ld", (long)view.window.windowNumber],
        [directory stringByAppendingPathComponent:name]
    ];
    NSError *error = nil;
    BOOL launched = [capture launchAndReturnError:&error];
    if (launched)
        [capture waitUntilExit];
    Check(launched && capture.terminationStatus == 0, @"Complete test toolbar captured from the window compositor");
}

static void CheckRenderedBorder(CALayer *layer, CGFloat scale) {
    CALayer *fill = CALayer.layer;
    fill.frame = layer.bounds;
    fill.backgroundColor = [NSColor colorWithSRGBRed:0.2 green:0.3 blue:0.1 alpha:1.0].CGColor;
    [layer addSublayer:fill];
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                       pixelsWide:NSWidth(layer.bounds) * scale
                                                                       pixelsHigh:NSHeight(layer.bounds) * scale
                                                                    bitsPerSample:8
                                                                  samplesPerPixel:4
                                                                         hasAlpha:YES
                                                                         isPlanar:NO
                                                                   colorSpaceName:NSDeviceRGBColorSpace
                                                                      bytesPerRow:0
                                                                     bitsPerPixel:0];
    CGContextRef context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap].CGContext;
    CGContextScaleCTM(context, scale, scale);
    [layer renderInContext:context];
    NSColor *edge = [bitmap colorAtX:bitmap.pixelsWide / 2 y:0];
    NSColor *inside = [bitmap colorAtX:bitmap.pixelsWide / 2 y:3];
    Check(edge.redComponent > inside.redComponent && edge.greenComponent > inside.greenComponent &&
              edge.blueComponent > inside.blueComponent,
          @"Rendered border brightens the tint above the content sublayers");
    [fill removeFromSuperlayer];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (NSProcessInfo.processInfo.environment[@"PODLIVE_CHECK_ACTIVATE"]) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
            [NSApp finishLaunching];
        }
        // Only isolated controls are instantiated. No application delegate, account or backend is loaded.
        for (NSAppearanceName appearance in @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]) {
            [NSApp setAppearance:[NSAppearance appearanceNamed:appearance]];
            CheckSymbol([NSImage toolbarSymbolNamed:@"square.grid.3x3.topleft.filled" description:@"All"], 14);
            LWToolbarFixture *controller = LWToolbarFixture.new;
            controller.chosenFilter = NSNotFound;
            NSToolbarItem *filterItem = [controller toolbar:NSToolbar.new
                                      itemForItemIdentifier:@"ChannelFilterIdentifier"
                                  willBeInsertedIntoToolbar:YES];
            NSSegmentedControl *filter = (NSSegmentedControl *)filterItem.view;
            NSSegmentedControl *reference = [NSSegmentedControl
                segmentedControlWithImages:@[ [filter imageForSegment:0], [filter imageForSegment:1] ]
                              trackingMode:NSSegmentSwitchTrackingSelectOne
                                    target:nil
                                    action:nil];
            Check([filter isMemberOfClass:NSSegmentedControl.class],
                  @"Filter uses the standard AppKit control directly");
            Check(filter.intrinsicContentSize.width > reference.intrinsicContentSize.width &&
                      [filter widthForSegment:0] > 0 &&
                      fabs([filter widthForSegment:0] - [filter widthForSegment:1]) < 0.01,
                  [NSString
                      stringWithFormat:@"Filter segments are equally wide with extra room (actual: %.1f, native: %.1f)",
                                       filter.intrinsicContentSize.width, reference.intrinsicContentSize.width]);
            Check([filter isKindOfClass:NSSegmentedControl.class], @"Filter delegates drawing to NSSegmentedControl");
            if ([filter isKindOfClass:NSSegmentedControl.class]) {
                NSSegmentedControl *native = (NSSegmentedControl *)filter;
                Check([native imageForSegment:0].isTemplate && [native imageForSegment:1].isTemplate,
                      @"AppKit supplies the symbol colors");
                CheckSymbol([native imageForSegment:0], 14);
                CheckSymbol([native imageForSegment:1], 14);
                Check(![native isEnabledForSegment:1], @"Unavailable filter is natively disabled");
                [controller showChannelFilterCriteriaAsSelected:LWChannelFilterCriteriaSubscribed];
                Check(filter.selectedSegment == 0, @"Disabled filter cannot be selected");
                [controller setChannelFilterCriteria:LWChannelFilterCriteriaSubscribed enabled:YES];
                [controller showChannelFilterCriteriaAsSelected:LWChannelFilterCriteriaSubscribed];
                Check(filter.selectedSegment == 1 && controller.chosenFilter == NSNotFound,
                      @"Programmatic selection does not trigger a filter action");
                [native sendAction:native.action to:native.target];
                Check(controller.chosenFilter == 1, @"Native control action forwards the chosen filter");
                [controller showChannelFilterCriteriaAsSelected:(LWChannelFilterCriteria)42];
                Check(filter.selectedSegment == 1, @"Out-of-range selection is ignored");
                [controller showChannelFilterCriteriaAsSelected:LWChannelFilterCriteriaAvailable];
                [native sendAction:native.action to:native.target];
                Check(controller.chosenFilter == 0, @"Native control can switch back to all podcasts");
                [controller setChannelFilterCriteria:LWChannelFilterCriteriaSubscribed enabled:NO];
                Check(![native isEnabledForSegment:1], @"Subscription availability can disable the native segment");
                [controller setChannelFilterCriteria:LWChannelFilterCriteriaSubscribed enabled:YES];
            }

            __block NSUInteger accountActions = 0;
            LWLoginLogoutButton *account = [LWLoginLogoutButton buttonWithImage:nil
                                                                  actionHandler:^(NSButton *button) {
                                                                      accountActions++;
                                                                  }];
            account.symbolName = @"person.crop.circle.badge.questionmark";
            Check(account.image.isTemplate,
                  [NSString stringWithFormat:@"Account symbol is a template image in %@", appearance]);
            Check(!account.isBordered,
                  [NSString stringWithFormat:@"Account button is borderless in %@", appearance]);
            Check([account.contentTintColor isEqual:NSColor.controlTextColor],
                  [NSString stringWithFormat:@"Account symbol uses the control text color in %@ (actual: %@)",
                                             appearance, account.contentTintColor]);
            CheckSymbol(account.image, 16);
            Check(account.imageScaling == NSImageScaleNone, @"Account does not enlarge the normalized symbol");
            NSImage *avatar = [[NSImage alloc] initWithSize:NSMakeSize(32, 32)];
            account.image = avatar;
            Check(account.image == avatar && account.symbolName == nil, @"Photograph replaces the account symbol");
            account.symbolName = @"person.circle";
            CheckSymbol(account.image, 16);
            Check(account.image.isTemplate && !account.isBordered,
                  @"Account symbol is restored without glass after the photograph");

            controller.testAccount = account;
            NSArray<NSString *> *identifiers = [controller toolbarDefaultItemIdentifiers:NSToolbar.new];
            NSUInteger searchIndex = [identifiers indexOfObject:@"ToolbarSearchFieldIdentifier"];
            NSUInteger accountIndex = [identifiers indexOfObject:@"ToolbarLoginButtonIdentifier"];
            Check(searchIndex != NSNotFound && accountIndex == searchIndex + 2 &&
                      [identifiers[searchIndex + 1] isEqualToString:NSToolbarSpaceItemIdentifier],
                  @"Production toolbar separates search and account with a native fixed space");
            NSToolbarItem *item = [controller toolbar:NSToolbar.new
                                itemForItemIdentifier:@"ToolbarSearchFieldIdentifier"
                            willBeInsertedIntoToolbar:YES];
            NSButton *search = (NSButton *)item.view;
            BOOL animatedSearch = [search respondsToSelector:@selector(setOpen:animated:)];
            Check(animatedSearch, @"Search retains its custom expanding control");
            if (animatedSearch) {
                NSTextField *field = [search valueForKey:@"textField"];
                NSLayoutConstraint *width = [search valueForKey:@"widthConstraint"];
                CGFloat closedWidth = width.constant;
                Check(field.isHidden && ![[search valueForKey:@"open"] boolValue], @"Search starts collapsed");
                Check(field.delegate == (id)controller, @"Search retains live filtering and keyboard commands");
                CheckSymbol(search.image, 16);
                [search beginSearchInteraction];
                Check(width.constant == closedWidth, @"Opening starts without a width jump");
                LWTestFrame *frame = LWTestFrame.new;
                frame.timestamp = 100;
                [search stepOpening:(CADisplayLink *)frame];
                frame.timestamp = 100.08;
                [search stepOpening:(CADisplayLink *)frame];
                CGFloat intermediateWidth = width.constant;
                frame.timestamp = 102;
                [search stepOpening:(CADisplayLink *)frame];
                Check(intermediateWidth > closedWidth && fabs(intermediateWidth - width.constant) > 0.1,
                      @"Opening passes through intermediate widths");
                Check(!field.isHidden && [[search valueForKey:@"open"] boolValue], @"Opening reveals the search field");
                CGFloat openWidth = width.constant;
                [search setOpen:NO animated:YES];
                Check(field.isHidden, @"Closing hides the editable text immediately");
                frame.timestamp = 200;
                [search stepOpening:(CADisplayLink *)frame];
                frame.timestamp = 200.15;
                [search stepOpening:(CADisplayLink *)frame];
                Check(width.constant > closedWidth && width.constant < openWidth,
                      @"Closing passes through intermediate widths");
                frame.timestamp = 201;
                [search stepOpening:(CADisplayLink *)frame];
                Check(fabs(width.constant - closedWidth) < 0.01, @"Closing returns to the original width");
                [search setOpen:YES animated:YES];
                [search setOpen:NO animated:NO];
                Check([search valueForKey:@"openingLink"] == nil && field.isHidden && width.constant == closedWidth,
                      @"Interrupted opening cannot reopen a collapsed search");
                NSWindow *toolbarWindow = [[NSWindow alloc]
                    initWithContentRect:NSMakeRect(0, 0, 800, 120)
                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView |
                                        NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                                        NSWindowStyleMaskResizable
                                backing:NSBackingStoreBuffered
                                  defer:NO];
                toolbarWindow.releasedWhenClosed = NO;
                toolbarWindow.titleVisibility = NSWindowTitleHidden;
                toolbarWindow.titlebarAppearsTransparent = YES;
                toolbarWindow.toolbarStyle = NSWindowToolbarStyleUnified;
                toolbarWindow.appearance = [NSAppearance appearanceNamed:appearance];
                NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:NSUUID.UUID.UUIDString];
                toolbar.displayMode = NSToolbarDisplayModeIconOnly;
                toolbar.allowsUserCustomization = NO;
                toolbar.centeredItemIdentifiers = [NSSet setWithObject:@"ChannelFilterIdentifier"];
                toolbar.delegate = controller;
                account.frame = (NSRect){NSZeroPoint, account.intrinsicContentSize};
                filter.selectedSegment = 0;
                toolbarWindow.toolbar = toolbar;
                for (NSToolbarItem *toolbarItem in toolbar.items) {
                    if ([toolbarItem.view isKindOfClass:NSButton.class]) {
                        Check(!toolbarItem.isBordered,
                              [NSString stringWithFormat:@"Toolbar does not add glass behind %@",
                                                         toolbarItem.itemIdentifier]);
                    }
                }
                [toolbarWindow makeKeyAndOrderFront:nil];
                [toolbarWindow display];
                NSView *preview = toolbarWindow.contentView.superview;
                CaptureControls(preview, [appearance stringByAppendingString:@"-toolbar-closed.png"]);
                Check(search.window == toolbarWindow && account.window == toolbarWindow &&
                          filter.window == toolbarWindow,
                      @"Production controls are hosted in a complete native toolbar");
                CheckToolbarButtonAppearance(search, YES);
                CheckToolbarButtonAppearance(account, YES);
                [account performClick:nil];
                Check(accountActions == 1, @"Account retains the native button action");
                account.image = [NSImage imageWithSize:NSMakeSize(32, 32)
                                               flipped:NO
                                        drawingHandler:^BOOL(NSRect rect) {
                                            [NSColor.systemOrangeColor setFill];
                                            NSRectFill(rect);
                                            return YES;
                                        }];
                CheckToolbarButtonAppearance(account, YES);
                NSBitmapImageRep *portrait = RenderButton(account);
                NSColor *portraitCenter = [portrait colorAtX:portrait.pixelsWide / 2 y:portrait.pixelsHigh / 2];
                Check(portraitCenter.redComponent > portraitCenter.blueComponent + 0.2,
                      [NSString stringWithFormat:@"Avatar remains visible inside the matte action surface (%@)",
                                                 portraitCenter]);
                CaptureControls(preview, [appearance stringByAppendingString:@"-toolbar-avatar.png"]);
                account.symbolName = @"person.circle";
                NSEvent *hover = [NSEvent enterExitEventWithType:NSEventTypeMouseEntered
                                                        location:NSZeroPoint
                                                   modifierFlags:0
                                                       timestamp:0
                                                    windowNumber:toolbarWindow.windowNumber
                                                         context:nil
                                                     eventNumber:0
                                                  trackingNumber:0
                                                        userData:NULL];
                [search mouseEntered:hover];
                [account mouseEntered:hover];
                CaptureControls(preview, [appearance stringByAppendingString:@"-toolbar-hover.png"]);
                [search highlight:YES];
                [account highlight:YES];
                CaptureControls(preview, [appearance stringByAppendingString:@"-toolbar-pressed.png"]);
                [search highlight:NO];
                [account highlight:NO];
                [search mouseExited:hover];
                [account mouseExited:hover];
                Check(NSHeight(filter.bounds) - NSHeight([filter imageForSegment:0].inkBounds) >= 8,
                      @"Segmented control leaves vertical room around its visible symbol");
                [search setOpen:YES animated:NO];
                [preview layoutSubtreeIfNeeded];
                CheckToolbarButtonAppearance(search, NO);
                Check(field.focusRingType == NSFocusRingTypeExterior &&
                          NSEqualRects([field convertRect:field.focusRingMaskBounds toView:search], search.bounds),
                      @"Search uses a native focus outline around the whole capsule");
                [toolbarWindow makeKeyWindow];
                field.stringValue = @"Test";
                Check([toolbarWindow makeFirstResponder:field] && field.currentEditor != nil &&
                          toolbarWindow.firstResponder == field.currentEditor,
                      @"Expanded search accepts keyboard focus");
                CheckToolbarButtonAppearance(search, NO);
                CaptureControls(preview, [appearance stringByAppendingString:@"-toolbar-focused.png"]);
                if (NSProcessInfo.processInfo.environment[@"PODLIVE_CHECK_ACTIVATE"]) {
                    Check(NSApp.isActive && toolbarWindow.isKeyWindow,
                          [NSString stringWithFormat:@"Focus outline inspected in an active window (app: %d, key: %d)",
                                                     NSApp.isActive, toolbarWindow.isKeyWindow]);
                }
                CaptureControls(preview, [appearance stringByAppendingString:@"-toolbar-focused-settled.png"]);
                [toolbarWindow makeFirstResponder:nil];
                Check(field.currentEditor == nil && [[search valueForKey:@"open"] boolValue],
                      @"Search with a query remains open after losing input focus");
                CheckToolbarButtonAppearance(search, NO);
                field.stringValue = @"";
                Check(!search.isBordered, @"Expanded search remains without a glass bezel");
                CaptureControls(preview, [appearance stringByAppendingString:@"-toolbar-open.png"]);
                [search setOpen:NO animated:NO];
                [preview layoutSubtreeIfNeeded];
                CheckToolbarButtonAppearance(search, YES);
                [toolbarWindow close];
            }
        }
        // Exercise the production layout without constructing playback controls or reading user settings.
        NSView *player = [[NSClassFromString(@"LWPlayerView") alloc] initWithFrame:NSMakeRect(0, 0, 600, 72)];
        player.wantsLayer = YES;
        NSView *container = [[NSView alloc] initWithFrame:player.bounds];
        container.wantsLayer = YES;
        [player setValue:container forKey:@"contentContainer"];
        [player layout];
        Check(player.layer.shadowOpacity == 0 && player.layer.shadowPath == NULL,
              @"Main-window player does not create a shadow during layout");
        Check(container.layer.cornerRadius == 36, @"Player keeps its rounded content");
        player.frame = NSMakeRect(0, 0, 700, 80);
        [player layout];
        Check(player.layer.shadowOpacity == 0 && container.layer.cornerRadius == 40,
              @"Player stays shadow-free after resizing");
        LWTestWindow *window = [[LWTestWindow alloc] initWithContentRect:NSMakeRect(0, 0, 700, 80)
                                                               styleMask:NSWindowStyleMaskBorderless
                                                                 backing:NSBackingStoreBuffered
                                                                   defer:NO];
        window.testScale = 1;
        [window.contentView addSubview:player];
        CGFloat darkOpacity = 0;
        for (NSAppearanceName name in @[ NSAppearanceNameDarkAqua, NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]) {
            player.appearance = [NSAppearance appearanceNamed:name];
            [player layout];
            NSColor *rim = container.layer.borderColor ? [NSColor colorWithCGColor:container.layer.borderColor] : nil;
            rim = [rim colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            Check(rim && rim.redComponent == 1 && rim.greenComponent == 1 && rim.blueComponent == 1 &&
                      rim.alphaComponent > 0 && rim.alphaComponent < 1,
                  @"Player border brightens the actual background without replacing its color");
            if ([name isEqualToString:NSAppearanceNameDarkAqua])
                darkOpacity = rim.alphaComponent;
            else
                Check(rim.alphaComponent > darkOpacity,
                      @"Light appearance uses a stronger subtle highlight than dark appearance");
            for (NSNumber *scale in @[ @1, @2 ]) {
                window.testScale = scale.doubleValue;
                [player viewDidChangeBackingProperties];
                Check(fabs(container.layer.borderWidth * window.backingScaleFactor - 1) < 0.001,
                      @"Player border is one physical pixel after a backing-scale change");
                CheckRenderedBorder(container.layer, scale.doubleValue);
            }
        }
        NSLog(@"Window appearance checks: %lu failures", (unsigned long)failures);
        return failures ? 1 : 0;
    }
}
