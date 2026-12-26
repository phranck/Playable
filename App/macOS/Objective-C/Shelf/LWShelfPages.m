//
//  LWShelfPages.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPages.h"
#import "LWAllPodcastsSheet.h"
#import "LWBrowseSheet.h"
#import "LWSearchSheet.h"
#import "LWShelfLists.h"
#import "LWShelfSearch.h"
#import "LWTodaySheet.h"
#import "Macros.h"
#import "NSUserDefaults+Playable.h"

/// How many podcasts are offered at the first start.
static const NSUInteger kSuggestions = 14;

@interface LWShelfPages ()
@property (nonatomic, weak) LWShelfView *shelf;
@property (nonatomic, strong) id<LWShelfSource> source;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, weak) LWSearchSheet *searchSheet;
@property (nonatomic) LWShelfFilter filter;
@property (nonatomic) LWShelfOrder order;
@property (nonatomic, copy) NSString *text;
@end

@implementation LWShelfPages

+ (instancetype)fillShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source defaults:(NSUserDefaults *)defaults after:(LWShelfPages *)last {
    let pages = [[self alloc] initWithShelf:shelf source:source defaults:defaults];
    if (last) {
        pages.filter = last.filter;
        pages.order = last.order;
        pages.text = last.text;
    }
    // The shelf keeps these blocks and with them the pages. Neither keeps the shelf.
    [shelf setContentProvider:^NSView *{ return [[LWTodaySheet alloc] initWithShelf:pages.shelf source:source]; } forPage:LWShelfPageToday];
    [shelf setContentProvider:^NSView *{ return [pages wall]; } forPage:LWShelfPageAllPodcasts];
    [shelf setContentProvider:^NSView *{ return [pages list]; } forPage:LWShelfPageBrowse];
    [shelf setContentProvider:^NSView *{ return [pages search]; } forPage:LWShelfPageSearch];
    shelf.search = ^(NSString *letters) { [pages type:letters]; };
    [pages suggestIfNeeded];
    return pages;
}

- (instancetype)initWithShelf:(LWShelfView *)shelf source:(id<LWShelfSource>)source defaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _shelf = shelf;
    _source = source;
    _defaults = defaults;
    _text = @"";
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sourceDidChange) name:LWShelfSourceDidChangeNotification object:source];
    return self;
}

- (NSView *)wall {
    let sheet = [[LWAllPodcastsSheet alloc] initWithShelf:self.shelf source:self.source filter:self.filter];
    sheet.didFilter = ^(LWShelfFilter filter) { self.filter = filter; };
    return sheet;
}

- (NSView *)list {
    let sheet = [[LWBrowseSheet alloc] initWithShelf:self.shelf source:self.source order:self.order grid:self.defaults.browsesInGrid];
    sheet.didOrder = ^(LWShelfOrder order) { self.order = order; };
    sheet.didSwitch = ^(BOOL showsGrid) { self.defaults.browsesInGrid = showsGrid; };
    return sheet;
}

- (NSView *)search {
    let sheet = [[LWSearchSheet alloc] initWithShelf:self.shelf source:self.source text:self.text];
    sheet.didSearch = ^(NSString *text) { self.text = text; };
    self.searchSheet = sheet;
    return sheet;
}

/**
 Begins a search, or goes on with it.

 @param letters What was typed outside of the field, or an empty text for the field alone.
 */
- (void)type:(NSString *)letters {
    if (self.shelf.state.openPage != LWShelfPageSearch) {
        if (letters.length) self.text = [LWShelfSearch searchableText:letters];
        [self.shelf togglePage:LWShelfPageSearch];
        return;
    }
    // Fast fingers are ahead of the sheet, which opens only after everything is painted. One that waited behind a book takes the text already.
    self.text = [LWShelfSearch searchableText:[self.text stringByAppendingString:letters]];
    if (letters.length) [self.searchSheet searchFor:self.text];
    if (self.searchSheet.window) [self.searchSheet focusField];
}

- (void)sourceDidChange {
    if (self.shelf.state.suggestions) [self endSuggestionsIfAnswered];
    else [self suggestIfNeeded];
}

/// An account that brings subscriptions answers the question of the first start. What the plus added does not, because more may follow.
- (void)endSuggestionsIfAnswered {
    let toggled = self.source.toggledIDs;
    for (LWShelfPodcast *podcast in [LWShelfLists subscriptionsAmong:self.source.podcasts]) {
        if ([toggled containsObject:podcast.identifier]) continue;
        [self.shelf suggest:nil];
        return;
    }
}

/// Whoever follows nothing gets suggestions, but only once it is certain that they follow nothing.
- (void)suggestIfNeeded {
    if (self.source.supply != LWShelfSupplyReady) return;

    let podcasts = self.source.podcasts;
    if (!podcasts.count || [LWShelfLists subscriptionsAmong:podcasts].count) return;
    [self.shelf suggest:[[LWShelfLists suggestionsAmong:podcasts limit:kSuggestions] valueForKey:@"identifier"]];
}

@end
