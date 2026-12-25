//
//  Created by Frank Gregor on 03/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@class LWChannelGridContent;

/// The header above a grid section, showing its period and how many podcasts are in it.
@interface LWChannelGridSectionHeaderView : NSView <NSCollectionViewElement>

/// Called when somebody clicks the heading of a section that collapses.
@property (nullable, nonatomic, copy) void (^toggleHandler)(void);

/**
 Shows the heading of one section.

 @param section  The section it stands above.
 @param content  What the grid shows, which decides the wording, the number and whether this heading can be clicked.
 @param expanded Whether the section is expanded. Only a heading that can be clicked reads it.
 */
- (void)showSection:(NSInteger)section ofContent:(nonnull LWChannelGridContent *)content expanded:(BOOL)expanded;

@end
