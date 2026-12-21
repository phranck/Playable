//
//  Created by Frank Gregor on 30.12.14.
//  Copyright (c) 2014 LAYERED. All rights reserved.
//

#import "NSApplication+Tools.h"

@implementation NSApplication (LWAppKit)

+ (NSString *)applicationName {
    return [[NSBundle mainBundle] infoDictionary][@"CFBundleName"];
}

@end
