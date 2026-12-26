//
//  Created by Frank Gregor on 07/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import Cocoa;
@import Foundation;

@class LWShelfInterface;

@interface LWApplicationDelegate : NSObject <NSApplicationDelegate>

/// The interface of the app, there from the start until the end.
@property (nonatomic, readonly) LWShelfInterface *shelf;

@end
