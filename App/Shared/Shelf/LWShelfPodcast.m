//
//  LWShelfPodcast.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"
#import "LWWebAddress.h"

BOOL LWShelfBroadcastIsAudible(LWShelfBroadcast broadcast) {
    return broadcast == LWShelfBroadcastLive || broadcast == LWShelfBroadcastEnding;
}

@implementation LWShelfPodcast

- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name {
    if (!(self = [super init])) return nil;

    _identifier = [identifier copy];
    _bookID = _identifier;
    _name = [name copy];
    _text = @"";
    _creator = @"";

    return self;
}

// The system opens whatever it is handed, files and other apps as well, so nothing but pages of the web gets in here.
- (void)setWebsite:(NSURL *)website { _website = LWWebAddress(website.absoluteString, nil); }
- (void)setChat:(NSURL *)chat { _chat = LWWebAddress(chat.absoluteString, nil); }
- (void)setTwitter:(NSURL *)twitter { _twitter = LWWebAddress(twitter.absoluteString, nil); }

@end
