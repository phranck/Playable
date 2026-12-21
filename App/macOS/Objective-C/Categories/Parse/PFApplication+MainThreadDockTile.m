//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <objc/runtime.h>

@import AppKit;
@import ParseCore;

/**
 Parse reads and writes the dock tile badge from whatever queue it happens to be on, and AppKit only
 allows the main one. `-[PFInstallation _objectWillSave]` calls `-[PFApplication iconBadgeNumber]`
 inside a Bolts continuation, so saving the installation trips the Main Thread Checker on every app
 start. The SDK's iOS branch hops to the main thread and caches the value; its macOS branch does
 neither, which is what this file supplies.

 The two accessors are replaced at load time because `PFApplication` is internal to the SDK: the app
 cannot subclass it, reach it through a configuration option, or keep Parse from asking it. Both are
 replaced rather than only the one Podlive reaches today, so the rule holds for any caller.

 This goes when the SDK carries the hop itself, which is tracked in
 https://github.com/phranck/Podlive-MacOS/issues/35.
 */

// PFApplication is not in the SDK's public headers, so the two accessors are declared here. The class
// itself is linked, which makes a rename upstream a link error rather than something noticed at run
// time.
@interface PFApplication : NSObject
@property (nonatomic, assign) NSInteger iconBadgeNumber;
@end


/// Answers a caller that is not on the main thread, where reading the dock tile is not allowed.
static NSInteger LWCachedBadgeNumber = 0;

/// Reads the number the dock tile is showing. Main thread only.
static NSInteger LWBadgeNumberFromDockTile(void) {
    // `NSApp` is nil until the application object exists, whilst `+sharedApplication` creates it.
    NSString *badgeLabel = NSApplication.sharedApplication.dockTile.badgeLabel;
    if (badgeLabel.length == 0) {
        return 0;
    }

    NSScanner *scanner = [NSScanner localizedScannerWithString:badgeLabel];
    NSInteger badgeNumber = 0;
    [scanner scanInteger:&badgeNumber];

    // A label that is not a number in full belongs to something other than a count.
    return (scanner.scanLocation == badgeLabel.length ? badgeNumber : 0);
}

static NSInteger LWIconBadgeNumber(id self, SEL _cmd) {
    if (NSThread.isMainThread) {
        LWCachedBadgeNumber = LWBadgeNumberFromDockTile();
    }

    return LWCachedBadgeNumber;
}

static void LWSetIconBadgeNumber(id self, SEL _cmd, NSInteger badgeNumber) {
    // The cache is written straight away so a read that follows on any thread reports the new number,
    // whilst the dock tile itself waits for the main queue.
    LWCachedBadgeNumber = badgeNumber;

    dispatch_block_t applyToDockTile = ^{
        NSApplication.sharedApplication.dockTile.badgeLabel = @(badgeNumber).stringValue;
    };

    if (NSThread.isMainThread) {
        applyToDockTile();
    }
    else {
        dispatch_async(dispatch_get_main_queue(), applyToDockTile);
    }
}


@implementation PFApplication (MainThreadDockTile)

+ (void)load {
    Method getter = class_getInstanceMethod(self, @selector(iconBadgeNumber));
    Method setter = class_getInstanceMethod(self, @selector(setIconBadgeNumber:));

    // NSLog rather than LWLogError, which Release compiles away: an accessor the SDK has renamed
    // leaves Parse touching AppKit from a background queue again, and that has to be visible wherever
    // it happens.
    if (!getter || !setter) {
        NSLog(@"[ERROR] PFApplication no longer carries the badge accessors, so Parse reads the dock tile off the main thread again");
        return;
    }

    method_setImplementation(getter, (IMP)LWIconBadgeNumber);
    method_setImplementation(setter, (IMP)LWSetIconBadgeNumber);

    // Seeds the cache for the case where something put a badge on the dock tile before Parse asked.
    dispatch_async(dispatch_get_main_queue(), ^{
        LWCachedBadgeNumber = LWBadgeNumberFromDockTile();
    });
}

@end
