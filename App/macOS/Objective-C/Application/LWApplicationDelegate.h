//
//  Created by Frank Gregor on 07/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import Cocoa;
@import Foundation;

@class LWApplicationViewController;
@class LWPlayerViewController;

@interface LWApplicationDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, readonly) LWPlayerViewController *playerViewController;
@property (nonatomic, readonly) LWApplicationViewController *appViewController;

// MARK: - IBOutlets

- (void)populatePreferencesWindow:(id)sender;
- (void)populateMainWindow;

@end
