//
//  Created by Frank Gregor on 25.12.14.
//  Copyright (c) 2014 LAYERED. All rights reserved.
//

// MARK: - Tools

@interface NSString (Tools)

- (BOOL)isValidEmailAddress;

+ (NSString *)stringFromTimeInterval:(NSTimeInterval)interval;

@end
