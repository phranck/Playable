//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@interface NSDictionary (Playable)

/**
 Finds the place of a podcast in the sections the channel manager hands out.

 @param channelId Identifier of any of its registrations.
 @return Where the podcast stands, or nil where no section holds it.
 */
- (NSIndexPath *)indexPathForChannelWithId:(NSString *)channelId;

@end
