//
//  Created by Frank Gregor on 25.12.14.
//  Copyright (c) 2014 LAYERED. All rights reserved.
//

#import "NSString+Tools.h"

// MARK: - LWAdditions

@implementation NSString (Tools)

- (BOOL)isValidEmailAddress {
    if (self.length == 0) {
        return NO;
    }

    BOOL stricterFilter = YES; // Discussion http://blog.logichigh.com/2010/09/02/validating-an-e-mail-address/
    NSString *stricterFilterString = @"^[A-Z0-9a-z\\._%+-]+@([A-Za-z0-9-]+\\.)+[A-Za-z]{2,4}$";
    NSString *laxString = @"^.+@([A-Za-z0-9-]+\\.)+[A-Za-z]{2}[A-Za-z]*$";
    NSString *emailRegex = stricterFilter ? stricterFilterString : laxString;
    NSPredicate *emailTest = [NSPredicate predicateWithFormat:@"SELF MATCHES %@", emailRegex];
    return [emailTest evaluateWithObject:self];
}

+ (NSString *)stringFromTimeInterval:(NSTimeInterval)interval {
    NSInteger timeInterval = (NSInteger)interval;
    NSInteger seconds      = timeInterval % 60;
    NSInteger minutes      = (timeInterval / 60) % 60;
    NSInteger hours        = (timeInterval / 3600);
    return [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)hours, (long)minutes, (long)seconds];
}

@end

