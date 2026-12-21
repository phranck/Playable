//
//  Created by Frank Gregor on 25.12.14.
//  Copyright (c) 2014 LAYERED. All rights reserved.
//

// MARK: - Tools

@interface NSString (Tools)

- (BOOL)containsString:(NSString *)aString;
- (BOOL)containsString:(NSString *)aString ignoringCase:(BOOL)flag;
- (BOOL)isValidEmailAddress;
- (BOOL)isEmptyString;
- (BOOL)isNotEmptyString;

- (NSString *)sha256HEX;
- (NSString *)SHA1String;

+ (NSString *)stringFromTimeInterval:(NSTimeInterval)interval;

@end
