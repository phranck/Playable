//
//  Created by Frank Gregor on 25.12.14.
//  Copyright (c) 2014 LAYERED. All rights reserved.
//

#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonHMAC.h>
#import "NSString+Tools.h"


NSString* HEXStringOfCArray(unsigned char *cArray, CC_LONG length) {
    NSMutableString *hexString = [NSMutableString stringWithCapacity:length * 2];
    for (CC_LONG index = 0; index < length; index++) {
        [hexString appendFormat:@"%02x", cArray[index]];
    }
    return [hexString copy];
}

// MARK: - LWAdditions

@implementation NSString (Tools)

- (BOOL)containsString:(NSString *)aString {
    return [self containsString:aString ignoringCase:NO];
}

- (BOOL)containsString:(NSString *)aString ignoringCase:(BOOL)flag {
    unsigned mask = (flag ? NSCaseInsensitiveSearch : 0);
    NSRange range = [self rangeOfString:aString options:mask];
    return (range.length > 0);
}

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

- (BOOL)isEmptyString {
    return [self isEqualToString:@""];
}

- (BOOL)isNotEmptyString {
    return ![self isEmptyString];
}

- (NSString *)sha256HEX {
    const char *cStr = [self UTF8String];
    unsigned char result[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(cStr, (CC_LONG)strlen(cStr), result);
    return HEXStringOfCArray(result, CC_SHA256_DIGEST_LENGTH);
}

- (NSString*)SHA1String {
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    NSData *stringBytes = [self dataUsingEncoding:NSUTF8StringEncoding];
    if (CC_SHA1([stringBytes bytes], (CC_LONG)[stringBytes length], digest)) {
        return HEXStringOfCArray(digest, CC_SHA1_DIGEST_LENGTH);
    }
    return nil;
}

+ (NSString *)stringFromTimeInterval:(NSTimeInterval)interval {
    NSInteger timeInterval = (NSInteger)interval;
    NSInteger seconds      = timeInterval % 60;
    NSInteger minutes      = (timeInterval / 60) % 60;
    NSInteger hours        = (timeInterval / 3600);
    return [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)hours, (long)minutes, (long)seconds];
}

@end

