//
//  Created by Frank Gregor on 03/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

typedef LWChannelListSection LWHeaderType;

/// The header above a grid section, showing how many streams are in it.
@interface LWChannelGridSectionHeaderView : NSView <NSCollectionViewElement>

@property (nonatomic) LWHeaderType headerSection;
@property (nonatomic) NSInteger numberOfStreams;

@end
