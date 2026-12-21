//
//  Created by Frank Gregor on 21/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import <Cocoa/Cocoa.h>
#import "LWApplicationDelegate.h"

int main(int argc, const char * argv[]) {
#if DEBUG
    // XCTest needs the AppKit event loop. The app delegate would start live subscriptions
    // at launch and save the current user and installation on termination.
    if (getenv("XCTestConfigurationFilePath") || getenv("XCInjectBundleInto")) {
        [NSApplication.sharedApplication run];
        return 0;
    }
#endif

    LWApplicationDelegate * NS_VALID_UNTIL_END_OF_SCOPE delegate = LWApplicationDelegate.new;
    let application = NSApplication.sharedApplication;
    application.delegate = delegate;
    [application run];
    application.delegate = nil;

    return 0;
}
