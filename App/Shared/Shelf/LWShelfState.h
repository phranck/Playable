//
//  LWShelfState.h
//  Which podcasts stand in the shelf and what is open.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/// The spines beside the books that open a sheet, from left to right.
typedef NS_ENUM(NSInteger, LWShelfPage) {
    /// No sheet is open.
    LWShelfPageNone,
    LWShelfPageToday,
    LWShelfPageSettings,
    LWShelfPageAllPodcasts,
    LWShelfPageBrowse,
    LWShelfPageSearch
};

/// The most podcasts the shelf chooses by itself. A guest stands there in addition.
FOUNDATION_EXPORT const NSUInteger LWShelfCapacity;

/// Stands in `openEpisode` for the whole description of the podcast, which lies on the same sheet as an episode.
FOUNDATION_EXPORT const int64_t LWShelfWholeText;

/**
 The state of the shelf without any view.

 At most one sheet or one podcast is open. A podcast whose broadcast ends keeps its place and its width until
 the listener does something, so nothing disappears from under the pointer.
 */
@interface LWShelfState : NSObject

/// The podcasts in the shelf in alphabetical order.
@property (nonatomic, copy, readonly) NSArray<LWShelfPodcast *> *books;

/// The open sheet, or `LWShelfPageNone`.
@property (nonatomic, readonly) LWShelfPage openPage;

/// The podcast that is pulled out, or `nil`.
@property (nonatomic, readonly, nullable) LWShelfPodcast *openBook;

/// The number of the episode on the second sheet of the open podcast, `LWShelfWholeText`, or 0.
@property (nonatomic, readonly) int64_t openEpisode;

/// The page the open podcast was opened from, which closing leads back to. `LWShelfPageNone` for one from the shelf.
@property (nonatomic, readonly) LWShelfPage pageBehind;

/**
 The podcasts offered to a listener who has none yet, or `nil` once that is over.

 They stand in the shelf beside the first subscriptions. Meanwhile all books are equally wide, and closing leads
 back to today, because nothing else explains the shelf.
 */
@property (nonatomic, copy, nullable) NSArray<NSString *> *suggestions;

/**
 Tells whether a book is only offered.

 @param podcast A podcast from `books`.
 @return `NO` as soon as the listener follows it.
 */
- (BOOL)isSuggestion:(LWShelfPodcast *)podcast;

/**
 Takes over what is known about all podcasts and fills the shelf anew.

 Subscribed podcasts on air come first, then pinned ones, then the other subscriptions with the latest
 activity. An open podcast that is gone is closed.

 @param podcasts Every known podcast, followed or not, in any order.
 */
- (void)updatePodcasts:(NSArray<LWShelfPodcast *> *)podcasts;

/**
 Opens a sheet in place of whatever is open, or closes it where it is open already.

 @param page The sheet. `LWShelfPageNone` closes whatever is open, also the page behind a podcast.
 */
- (void)togglePage:(LWShelfPage)page;

/**
 Pulls a podcast out in place of whatever is open, or puts it back where it is out already.

 A podcast from outside the shelf stands there as a guest until something else is opened.

 @param identifier The permanent ID of the podcast. An unknown one changes nothing.
 */
- (void)toggleBook:(NSString *)identifier;

/**
 Does the same out of the open page, and remembers that page. Anything else that opens forgets it.

 @param identifier The permanent ID of the podcast. An unknown one changes nothing.
 */
- (void)openBookFromPage:(NSString *)identifier;

/**
 Shows an episode of the open podcast on the second sheet, or takes the sheet away where it is there already.

 @param number The number of the episode or `LWShelfWholeText`. 0 only takes the sheet away.
 */
- (void)toggleEpisode:(int64_t)number;

/**
 Pulls a podcast out, unless it is out already, together with one of its episodes. An open page is remembered as with `-openBookFromPage:`.

 @param number     The number of the episode.
 @param identifier The permanent ID of the podcast. An unknown one changes nothing.
 */
- (void)openEpisode:(int64_t)number ofPodcast:(NSString *)identifier;

/**
 Closes exactly one level, as Escape does. The second sheet is one of its own, and below a podcast lies the page it was opened from.

 @return `NO` where nothing was open.
 */
- (BOOL)closeOneLevel;

/// Notes that the listener did something else in the window. Podcasts whose broadcast ended may leave now.
- (void)releaseEndedBroadcasts;

/**
 Tells whether a book takes the width of a running broadcast.

 @param podcast A podcast from `books`.
 @return `YES` for an audible broadcast and for one that ended since the last action.
 */
- (BOOL)isWide:(LWShelfPodcast *)podcast;

@end

NS_ASSUME_NONNULL_END
