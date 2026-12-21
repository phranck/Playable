//
//  Created by Frank Gregor on 30.12.14.
//  Copyright (c) 2014 LAYERED. All rights reserved.
//

@interface NSApplication (Tools)

/**
 Creates and returns a string with the value of `CFBundleName` of the main bundle.

 @return The value of `CFBundleName`.
 */
+ (NSString *)applicationName;

@end
