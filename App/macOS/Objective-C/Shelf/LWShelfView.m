//
//  LWShelfView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfView.h"
#import "LWAppLanguage.h"
#import "LWBookEpisodes.h"
#import "LWBookSpineView.h"
#import "LWBookView.h"
#import "LWCarriedBook.h"
#import "LWCoverColors.h"
#import "LWCoverPalette.h"
#import "LWShelfDigits.h"
#import "LWShelfLayout.h"
#import "LWShelfMenu.h"
#import "LWShelfMotion.h"
#import "LWShelfNotice.h"
#import "LWShelfPictures.h"
#import "LWShelfPlaces.h"
#import "LWShelfRow.h"
#import "LWShelfRowView.h"
#import "LWShelfWindow.h"
#import "LWSpineView.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSImage+Tools.h"
#import "NSView+ShelfOrder.h"
#import "NSView+WindowDrag.h"

static const NSTimeInterval kAppearanceTime = 0.5;
/// The shadows an open sheet throws to both sides: how wide and how dark.
static const CGFloat kSheetShadowWidth = 24, kSheetShadowStrength = 0.28;

/// How close to the end of a scrolled row a hand has to come until the row moves on, in points,
/// and how fast it moves there and right at the end, in points per second.
static const CGFloat kReach = 70, kSlowScroll = 150, kFastScroll = 900;

/// How much of the color of a book is in the sheet with its episodes, and the paper it is added to.
static const double kPaperShare = 0.13;
static const uint32_t kPaper = 0xffffff, kDarkPaper = 0x15181b;

/// What lies above what. The books stand below everything that can glide aside, so it uncovers them.
typedef NS_ENUM(NSInteger, LWShelfLevel) {
    LWShelfLevelWall = -1,
    LWShelfLevelBooks,
    /// The pages lie between this and the next one, by their number.
    LWShelfLevelPages = 0,
    LWShelfLevelLeftRail = 10,
    LWShelfLevelSheetShadow = 90,
    LWShelfLevelRightRail = 100,
    /// Each book that is pulled out lies above the one before.
    LWShelfLevelOut,
    LWShelfLevelPlayer = 100000,
    LWShelfLevelCarried,
    LWShelfLevelNotice,
    LWShelfLevelBadges
};

@interface LWShelfView ()
@property (nonatomic, strong) id<LWShelfSource> source;
@property (nonatomic, strong) LWShelfLayout *arrangement;
@property (nonatomic, copy) NSArray<LWSpineView *> *pages;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, LWShelfContentProvider> *providers;
@property (nonatomic, strong, nullable) NSView *player;
@property (nonatomic) CGFloat playerWidth;
/// The sheet that is on screen, which the state may have left already.
@property (nonatomic) LWShelfPage shownPage;
/// Counts the motions, so the end of a replaced one changes nothing.
@property (nonatomic) NSUInteger motion;
@property (nonatomic, readwrite) BOOL isGliding;
/// Whether the pictures for the next arrangement are still being painted, so nothing stands where it belongs yet.
@property (nonatomic) BOOL isPreparing;
/// Every spine on screen by the ID of its podcast, also those that are about to fade.
@property (nonatomic, strong) NSMutableDictionary<NSString *, LWBookSpineView *> *books;
/// The IDs in the shelf from left to right, as they were arranged last.
@property (nonatomic, copy) NSArray<NSString *> *order;
/// The books outside of their places by ID. During a swap there are two.
@property (nonatomic, strong) NSMutableDictionary<NSString *, LWBookView *> *outside;
/// The episodes of the books outside, by ID, as far as a podcast has any.
@property (nonatomic, strong) NSMutableDictionary<NSString *, LWBookEpisodes *> *episodes;
/// The painted front of the open podcast until its book takes it over, and what it shows.
@property (nonatomic, strong, nullable) LWBookFront *front;
@property (nonatomic, copy, nullable) NSString *frontLook, *askedFrontLook;
/// What the buttons of the front do, each an `LWFrontButton`, and those of the front that is asked for.
@property (nonatomic, copy) NSArray<NSNumber *> *frontButtons, *askedFrontButtons;
/// The podcast whose front offers all digits in place of its buttons.
@property (nonatomic, copy, nullable) NSString *choosingID;
@property (nonatomic) NSUInteger booksPulledOut;
@property (nonatomic, strong, nullable) id levels;
@property (nonatomic, strong, nullable) NSTimer *minute;
@property (nonatomic, weak, nullable) LWShelfNotice *notice;
/// The book in the hand of somebody who arranges the shelf.
@property (nonatomic, strong, nullable) LWCarriedBook *carried;
/// Books that were let go and glide to their places.
@property (nonatomic, strong) NSMutableArray<LWCarriedBook *> *landing;
/// Who was live when the server was asked last, by ID, or `nil` before its first answer.
@property (nonatomic, copy, nullable) NSSet<NSString *> *onAir;
@end

/// The buttons on a front. From `LWShelfFirstDigit` on, the digit itself is the button.
typedef NS_ENUM(NSUInteger, LWFrontButton) {
    LWFrontButtonListen, LWFrontButtonSubscribe, LWFrontButtonPin, LWFrontButtonDigit,
    LWFrontButtonWebsite = 100, LWFrontButtonTwitter, LWFrontButtonChat
};

/// The picture on a button that leads to a page of the podcast, or `nil` for any other button.
static NSString *LWLinkSign(NSUInteger button) {
    switch (button) {
        case LWFrontButtonWebsite: return @"detail-website";
        case LWFrontButtonTwitter: return @"detail-twitter";
        case LWFrontButtonChat: return @"detail-chat";
        default: return nil;
    }
}

/// What such a button leads to, for its tooltip and for VoiceOver.
static NSString *LWLinkName(NSUInteger button) {
    switch (button) {
        case LWFrontButtonWebsite: return NSLocalizedString(@"Website", @"Button on a front");
        case LWFrontButtonTwitter: return NSLocalizedString(@"Twitter", @"Button on a front");
        default: return NSLocalizedString(@"Chat", @"Button on a front");
    }
}

/// Edge length of such a picture, which leaves 7 points to every side of its button.
static const CGFloat kLinkSign = BOOK_BUTTON_HEIGHT - 2 * 7;

/// Whether two keys name the same cover, also where nobody knows either.
static BOOL LWIsSameKey(NSString *_Nullable one, NSString *_Nullable other) { return one == other || [one isEqualToString:other]; }

@implementation LWShelfView {
    CALayer *_wall, *_leftRail, *_rightRail;
    LWShelfRowView *_row;
    CALayer *_shadowBefore, *_shadowBehind;
    CALayer *_badges;
    CGFloat _paintedHeight, _paintedScale;
    /// Whether the left button went down on the shelf itself and did not move the window since.
    BOOL _isPressed;
    /// Where the hand is, in points of the shelf, and how far to the right of the middle it holds the book.
    CGPoint _hand;
    CGFloat _grip;
    /// Both groups as they stood when the book was lifted, and whether they are arranged in another way by now.
    NSArray<NSArray<NSString *> *> *_groupsBefore;
    BOOL _isRearranged;
    /// Whether the podcast of the carried book has an episode to play.
    BOOL _hasEpisodes;
    /// Runs as long as the hand is at the end of a scrolled row.
    CADisplayLink *_scroller;
}

- (instancetype)initWithSource:(id<LWShelfSource>)source {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _source = source;
    _state = LWShelfState.new;
    _providers = NSMutableDictionary.new;
    _openLink = ^(NSURL *address) { [NSWorkspace.sharedWorkspace openURL:address]; };
    self.wantsLayer = YES;
    self.layer.masksToBounds = YES;

    _wall = [self addLayerAtLevel:LWShelfLevelWall];
    _wall.backgroundColor = NSColor.shelfBackColor.CGColor;
    _leftRail = [self addLayerAtLevel:LWShelfLevelLeftRail];
    _rightRail = [self addLayerAtLevel:LWShelfLevelRightRail];
    _shadowBefore = [self addLayerAtLevel:LWShelfLevelSheetShadow];
    _shadowBehind = [self addLayerAtLevel:LWShelfLevelSheetShadow];
    _shadowBefore.opacity = _shadowBehind.opacity = 0;
    _books = NSMutableDictionary.new;
    _outside = NSMutableDictionary.new;
    _episodes = NSMutableDictionary.new;
    _order = @[];
    _landing = NSMutableArray.new;
    _prefersNoMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;

    @weakify(self);
    // The first view is also the last one a click reaches, so nobody meets a book that is scrolled below a page.
    _row = [[LWShelfRowView alloc] initWithFrame:NSZeroRect];
    _row.prefersNoMotion = _prefersNoMotion;
    _row.didScroll = ^(BOOL isGliding) { @strongify(self); [self followBooksAnimated:isGliding]; };
    [self addSubview:_row];
    _row.layer.zPosition = LWShelfLevelBooks;
    let pages = [NSMutableArray<LWSpineView *> new];
    for (LWShelfPage page = LWShelfPageToday; page <= LWShelfPageSearch; page++) {
        let spine = [[LWSpineView alloc] initWithPage:page];
        spine.toggle = ^(LWShelfPage asked) {
            @strongify(self);
            [self togglePage:asked];
        };
        [self addSubview:spine];
        spine.layer.zPosition = LWShelfLevelPages + page;
        [pages addObject:spine];
    }
    _pages = pages;

    [_state updatePodcasts:source.podcasts];
    [self announceBroadcasts];
    source.didChange = ^{
        @strongify(self);
        [self sourceDidChange];
    };
    source.didRefuse = ^(NSString *text) { @strongify(self); [self tell:text]; };

    let center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[NSApplicationDidBecomeActiveNotification, NSApplicationDidResignActiveNotification]) {
        [center addObserver:self selector:@selector(watchedDidChange) name:name object:nil];
    }
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(displayOptionsDidChange)
                                                           name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    return self;
}

- (LWShelfSorting *)sorting { return self.state.sorting; }

- (void)setSorting:(LWShelfSorting *)sorting {
    @weakify(self);
    sorting.colorOfBook = ^uint32_t(LWShelfPodcast *podcast) {
        @strongify(self);
        let spine = self.books[podcast.identifier];
        return spine ? spine.book.groundColor : [LWCoverPalette.sharedPalette colorsForPodcast:podcast.identifier name:podcast.name cover:NULL].ground;
    };
    let center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:LWShelfSortingDidChangeNotification object:nil];
    if (sorting) [center addObserver:self selector:@selector(sortBooks) name:LWShelfSortingDidChangeNotification object:sorting];
    self.state.sorting = sorting;
    [self arrangeAnimated:YES];
}

- (void)sortBooks {
    [self returnCarriedBook];
    [self.state sortBooks];
    [self arrangeAnimated:YES];
}

- (CALayer *)badges {
    if (!_badges) _badges = [self addLayerAtLevel:LWShelfLevelBadges];
    return _badges;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [_minute invalidate];
    if (_levels) [_source stopWatchingLevels:_levels];
}

- (CALayer *)addLayerAtLevel:(LWShelfLevel)level {
    let layer = CALayer.layer;
    layer.zPosition = level;
    [self.layer addSublayer:layer];
    return layer;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (BOOL)acceptsFirstResponder { return YES; }

// MARK: - What is open

- (void)setContentProvider:(LWShelfContentProvider)provider forPage:(LWShelfPage)page {
    self.providers[@(page)] = provider;
}

- (void)setPlayer:(NSView *)player width:(CGFloat)width {
    if (player != self.player) {
        [self.player removeFromSuperview];
        self.player = player;
        if (player) {
            [self addSubview:player];
            player.wantsLayer = YES;
            player.layer.zPosition = LWShelfLevelPlayer;
        }
    }
    self.playerWidth = player ? width : 0;
    [self arrangeAnimated:YES];
}

- (void)takeFocusOfPlayer {
    let owner = self.window.firstResponder;
    if (![owner isKindOfClass:NSView.class] || !self.player || ![(NSView *)owner isDescendantOf:self.player]) return;
    [self giveFocusTo:self.mainElement];
}

/// The heading of whatever is open, or else its spine, or else the first one.
- (NSView *)mainElement {
    let page = self.state.openPage;
    let heading = page == LWShelfPageNone ? nil : self.pages[page - 1].heading;
    let open = self.openSpineIndex;
    return heading ?: (open == NSNotFound ? self.spines.firstObject : self.spines[open]);
}

/// The player, where it has levels of its own.
- (NSView<LWShelfLevels> *)playerLevels { return [self.player conformsToProtocol:@protocol(LWShelfLevels)] ? (NSView<LWShelfLevels> *)self.player : nil; }

- (void)togglePage:(LWShelfPage)page {
    LWShelfNoteAction(self);
    // Whoever asks for the page behind a book gets a new one.
    for (LWSpineView *spine in self.pages) spine.keepsSheet = NO;
    [self.state togglePage:page];
    [self showWhatIsOpen];
}

- (void)toggleBook:(NSString *)identifier {
    LWShelfNoteAction(self);
    [self.state toggleBook:identifier];
    [self showWhatIsOpen];
}

- (void)openBookFromPage:(NSString *)identifier {
    LWShelfNoteAction(self);
    [self.state openBookFromPage:identifier];
    [self showWhatIsOpen];
}

- (void)showWhatIsOpen {
    [self returnCarriedBook];
    if (self.didOpen && (self.state.openPage != LWShelfPageNone || self.state.openBook)) self.didOpen();
    [self arrangeAnimated:YES];
}

- (void)suggest:(NSArray<NSString *> *)identifiers {
    self.state.suggestions = identifiers;
    let isIdle = self.state.openPage == LWShelfPageNone && !self.state.openBook;
    if (identifiers ? isIdle : self.state.openPage == LWShelfPageToday) [self.state togglePage:LWShelfPageToday];
    [self arrangeAnimated:YES];
}

- (void)close {
    LWShelfNoteAction(self);
    self.choosingID = nil;
    [self.state togglePage:LWShelfPageNone];
    [self arrangeAnimated:YES];
}

- (void)openEpisode:(int64_t)number ofPodcast:(NSString *)identifier {
    LWShelfNoteAction(self);
    [self.state openEpisode:number ofPodcast:identifier];
    [self showWhatIsOpen];
}

/// Shows an episode of the open podcast. The arrows never close it.
- (void)chooseEpisode:(int64_t)number isStep:(BOOL)isStep {
    LWShelfNoteAction(self);
    if (isStep && self.state.openEpisode == number) return;
    [self.state toggleEpisode:number];
    [self arrangeAnimated:YES];
}

- (BOOL)closeOneLevel {
    if (self.choosesDigit) {
        self.choosingID = nil;
        [self arrangeAnimated:YES];
        return YES;
    }
    let closesSheet = self.state.openEpisode != 0;
    if (![self.state closeOneLevel]) return NO;

    // Below the second sheet its book was open all along.
    if (closesSheet) [self arrangeAnimated:YES];
    else [self showWhatIsOpen];
    return YES;
}

/// Closes the open book also whilst its front offers the digits.
- (BOOL)putBack {
    self.choosingID = nil;
    return [self closeOneLevel];
}

- (NSView *)topmostLevel {
    if (self.carried) return self;
    if (self.playerLevels.isOpen) return self.player;
    let open = self.openSpineIndex;
    if (open != NSNotFound) return self.spines[open];
    // What was opened a moment ago may not have its place yet.
    return self.state.openPage != LWShelfPageNone || self.state.openBook ? self : nil;
}

- (BOOL)goBack {
    LWShelfNoteAction(self);
    if ([self returnCarriedBook]) return YES;
    let level = self.topmostLevel;
    return level && level == self.player ? [self.playerLevels closeOneLevel] : [self closeOneLevel];
}

- (BOOL)offersPage:(LWShelfPage)page { return self.providers[@(page)] != nil; }

/// Says who went live since the last look. Without the server nobody knows, so what was known before stays.
- (void)announceBroadcasts {
    if (self.source.supply != LWShelfSupplyReady) return;

    let onAir = [NSMutableSet<NSString *> new];
    let names = [NSMutableArray<NSString *> new];
    for (LWShelfPodcast *podcast in self.source.podcasts) {
        if (podcast.broadcast != LWShelfBroadcastLive) continue;
        [onAir addObject:podcast.identifier];
        let isFollowed = podcast.isSubscribed || podcast.isPinned;
        if (!isFollowed || !self.onAir || [self.onAir containsObject:podcast.identifier] || !self.isWatched) continue;
        [names addObject:podcast.name];
    }
    self.onAir = onAir;
    if (!names.count) return;

    // One after the other, each announcement would cut off the one before.
    NSString *format = names.count == 1 ? NSLocalizedString(@"%@ is live now.", @"VoiceOver announcement of the shelf")
                                        : NSLocalizedString(@"%@ are live now.", @"VoiceOver announcement of the shelf");
    LWShelfAnnounce([NSString stringWithFormat:format, [LWAppLanguage listOfNames:names]], self);
}

- (void)sourceDidChange {
    [self announceBroadcasts];
    let page = self.state.openPage;
    [self.state updatePodcasts:self.source.podcasts];
    [self loadMissingCovers];
    // An open podcast that is gone leads back to its page.
    if (self.state.openPage != page) [self showWhatIsOpen];
    else [self arrangeAnimated:YES];
    [self tellPlayer];
}

- (void)tell:(NSString *)text {
    [self.notice removeFromSuperview];
    let notice = [LWShelfNotice showText:text in:self withoutMotion:self.prefersNoMotion];
    notice.layer.zPosition = LWShelfLevelNotice;
    self.notice = notice;
}

/// Carries out something that opens nothing. Podcasts whose broadcast ended may leave with it.
- (void)request:(dispatch_block_t)request {
    LWShelfNoteAction(self);
    [self.state releaseEndedBroadcasts];
    request();
    [self arrangeAnimated:YES];
}

- (void)keyDown:(NSEvent *)event {
    let open = self.state.openBook.identifier;
    if ([self isTyping:event]) self.search(event.characters);
    else if (!(open && [self.episodes[open] useKey:event])) [super keyDown:event];
}

/// From left to right. A front lies above its neighbors, so its place alone would not tell where it belongs.
- (NSArray *)accessibilityChildren {
    let views = [self.spineViews mutableCopy];
    for (NSView *view in @[self.player ?: NSNull.null, self.notice ?: NSNull.null]) if ([view isKindOfClass:NSView.class] && view.superview == self) [views addObject:view];
    return NSAccessibilityUnignoredChildren(views);
}

/// The spines from left to right, each with everything that belongs to it.
- (NSArray<NSView *> *)spineViews {
    let views = [NSMutableArray<NSView *> new];
    for (LWSpineView *spine in self.pages) if ([self.arrangement frameOfPage:spine.page].size.width > 0) [views addObject:spine];
    for (NSString *identifier in self.order) [views addObject:self.outside[identifier].isOut ? self.outside[identifier] : self.books[identifier]];
    return views;
}

- (NSArray<NSView *> *)spines {
    let spines = [NSMutableArray<NSView *> new];
    for (NSView *view in self.spineViews) {
        if ([view isKindOfClass:LWSpineView.class]) [spines addObject:((LWSpineView *)view).hotspots.firstObject];
        else if ([view isKindOfClass:LWBookSpineView.class]) [spines addObject:((LWBookSpineView *)view).spine];
        else [spines addObject:((LWBookView *)view).heading ?: ((LWBookView *)view).spine.spine];
    }
    return spines;
}

- (NSUInteger)openSpineIndex {
    let page = self.state.openPage;
    let book = self.state.openBook.identifier;
    return [self.spineViews indexOfObjectPassingTest:^BOOL(NSView *view, NSUInteger index, BOOL *stop) {
        if ([view isKindOfClass:LWSpineView.class]) return ((LWSpineView *)view).page == page;
        let spine = [view isKindOfClass:LWBookView.class] ? ((LWBookView *)view).spine : (LWBookSpineView *)view;
        return [spine.podcast.identifier isEqualToString:book];
    }];
}

- (NSUInteger)focusedSpineIndex {
    let owner = self.window.firstResponder;
    if (![owner isKindOfClass:NSView.class]) return NSNotFound;
    return [self.spineViews indexOfObjectPassingTest:^BOOL(NSView *view, NSUInteger index, BOOL *stop) { return [(NSView *)owner isDescendantOf:view]; }];
}

- (BOOL)isWriting {
    let owner = self.window.firstResponder;
    return self.awaitsText || ([owner isKindOfClass:NSText.class] && ((NSText *)owner).isEditable);
}

- (BOOL)pressesFocus {
    let window = self.window;
    if (self.playerLevels.pressesFocus) return YES;
    return [window.firstResponder isKindOfClass:LWShelfHotspot.class] && [window isKindOfClass:LWShelfWindow.class] && ((LWShelfWindow *)window).isKeyboardInUse;
}

- (BOOL)awaitsText { return self.state.openPage == LWShelfPageSearch && (self.isPreparing || self.isGliding); }

- (BOOL)isTyping:(NSEvent *)event {
    if (!self.search || !event.characters.length || event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) return NO;
    let letter = [event.characters characterAtIndex:0];
    if ([NSCharacterSet.alphanumericCharacterSet characterIsMember:letter]) return YES;
    if (self.state.openPage != LWShelfPageSearch) return NO;

    // Outside of a text space belongs to the player. Whilst the search opens, its text is only on its way.
    if (letter == ' ') return self.awaitsText;
    let isFunctionKey = letter >= NSUpArrowFunctionKey && letter <= 0xf8ff;
    return !isFunctionKey && ![NSCharacterSet.controlCharacterSet characterIsMember:letter] && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:letter];
}

- (void)mouseDown:(NSEvent *)event { _isPressed = YES; }
- (void)pressWasTaken { _isPressed = NO; }

/// Between the books the pointer is over the wall, and there the row scrolls as well.
- (void)scrollWheel:(NSEvent *)event {
    let isInRow = _row.overflow > 0 && CGRectContainsPoint(_row.room, [self convertPoint:event.locationInWindow fromView:nil]);
    if (isInRow) [_row scrollWheel:event];
    else [super scrollWheel:event];
}

/// The end of a press that began on something else arrives here as well.
- (void)mouseUp:(NSEvent *)event {
    if (!_isPressed) return;

    _isPressed = NO;
    if ([self putBack]) return;
    [self.state releaseEndedBroadcasts];
    [self arrangeAnimated:YES];
}

// MARK: - Arranging

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self arrangeAnimated:NO];
}

- (void)viewDidEndLiveResize {
    [super viewDidEndLiveResize];
    [self paintBooks];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [LWBookRenderer.sharedRenderer useColorsOfScreen:self.window.colorSpace.CGColorSpace];
    [self arrangeAnimated:NO];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [LWBookRenderer.sharedRenderer useColorsOfScreen:self.window.colorSpace.CGColorSpace];
    let center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSWindowDidChangeOcclusionStateNotification object:nil];
    if (self.window) [center addObserver:self selector:@selector(watchedDidChange) name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    [self arrangeAnimated:NO];
    [self watchedDidChange];
}

- (LWShelfLayout *)currentArrangement {
    return [[LWShelfLayout alloc] initWithSize:self.bounds.size
                                          page:self.state.openPage
                                   playerWidth:self.playerWidth
                                          books:self.state.books.count > 0
                                         scale:self.window.backingScaleFactor ?: 1
                              hidesAllPodcasts:self.state.suggestions && ![[self.state.books valueForKey:@"isSubscribed"] containsObject:@YES]];
}

/**
 Shows the state.

 For a motion every picture is painted first. Then everything gets its final size at once and glides to its place.
 */
- (void)arrangeAnimated:(BOOL)isAnimated {
    if (self.bounds.size.width <= 0 || self.bounds.size.height <= 0) return;

    self.arrangement = [self currentArrangement];
    let motion = ++self.motion;
    [self createSpines];
    if (!isAnimated || !self.window) {
        [self showAnimated:NO];
        [self paintBooks];
        return;
    }

    self.isPreparing = YES;
    __block NSUInteger open = 1;
    @weakify(self);
    dispatch_block_t done = ^{
        @strongify(self);
        if (--open == 0 && motion == self.motion) [self showAnimated:YES];
    };
    let now = NSDate.date;
    // The front comes first, because the listener waits for it.
    if ([self paintFrontThen:done]) open++;
    for (LWShelfPodcast *podcast in self.state.books) {
        if ([self.books[podcast.identifier] prepareSize:[self sizeOfBook:podcast] scale:self.window.backingScaleFactor now:now completion:done]) open++;
    }
    done();
}

- (CGSize)sizeOfBook:(LWShelfPodcast *)podcast { return CGSizeMake([LWShelfRow widthOfBook:podcast.bookID], CGRectGetHeight(self.arrangement.books)); }

- (void)showAnimated:(BOOL)isAnimated {
    self.isPreparing = NO;
    let glides = isAnimated && !self.prefersNoMotion;
    self.isGliding = glides;
    if (isAnimated && !glides) LWShelfDissolve(self.layer, LWShelfFadeTime);

    LWShelfAtOnce(^{
        [self arrangeBooksAnimated:glides];
        [self arrangePagesAnimated:glides];
        for (LWSpineView *spine in self.pages) spine.keepsSheet = spine.page == self.state.pageBehind;
        [self arrangeRailsAnimated:glides];
        [self arrangeOutsideAnimated:glides];
        for (LWCarriedBook *book in self.landing) [book followSpineAnimated:glides];
    });
    [self stirBooks];
    [self scheduleMinute];
    if (!glides) {
        [self motionDidEnd];
        return;
    }
    [self endMotionAfter:LWShelfMotionTime];
}

/// Waits until everything has glided to its place. A book that leans again at the end of its way home takes longer.
- (void)endMotionAfter:(NSTimeInterval)time {
    let motion = self.motion;
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        if (!self || motion != self.motion) return;
        let left = self->_row.timeLeft;
        if (left > 0) [self endMotionAfter:left];
        else [self motionDidEnd];
    });
}

- (void)motionDidEnd {
    self.isGliding = NO;
    // The shelf moved under a pointer that may have rested.
    for (LWBookSpineView *spine in self.books.allValues) {
        [spine.spine refreshPointer];
        [spine.listen refreshPointer];
    }
    for (LWSpineView *spine in self.pages) {
        [spine removeSheet];
        spine.hidden = NSWidth(spine.frame) <= 0;
    }
    for (NSString *identifier in self.books.allKeys) {
        let spine = self.books[identifier];
        if ([self.order containsObject:identifier]) [spine settle];
        else if (!self.outside[identifier]) {
            [_row removeSpine:spine];
            [self.books removeObjectForKey:identifier];
        }
    }
    [self followBooksAnimated:NO];
    if (!self.carried) _row.remembersSides = NO;
    if (!self.landing.count) return;
    for (LWCarriedBook *book in self.landing) [book giveBack];
    [self.landing removeAllObjects];
    [self glideBooks];
}

/// Takes the books that are outside along with the row.
- (void)followBooksAnimated:(BOOL)isAnimated {
    for (LWCarriedBook *book in self.landing) [book followSpineAnimated:isAnimated];
    for (NSString *identifier in self.outside) [self.outside[identifier] followToPlace:[self placeOfFront:identifier] animated:isAnimated];
}

/// Gives a layer its place and lets it glide there from where it is seen.
- (void)move:(CALayer *)layer to:(CGRect)frame animated:(BOOL)isAnimated {
    let from = LWShelfSeenX(layer);
    layer.frame = frame;
    if (isAnimated) LWShelfGlide(layer, from + layer.anchorPoint.x * (frame.size.width - layer.bounds.size.width));
    else [layer removeAnimationForKey:@"glide"];
}

- (void)moveView:(NSView *)view to:(CGRect)frame animated:(BOOL)isAnimated {
    let from = LWShelfSeenX(view.layer);
    view.frame = frame;
    if (isAnimated) LWShelfGlide(view.layer, from);
    else [view.layer removeAnimationForKey:@"glide"];
}

- (NSView *)openContent { return self.shownPage == LWShelfPageNone ? nil : self.pages[self.shownPage - 1].content; }

- (void)arrangePagesAnimated:(BOOL)isAnimated {
    let open = self.state.openPage;
    let left = self.shownPage == LWShelfPageNone || self.shownPage == open ? nil : self.pages[self.shownPage - 1];
    [left closeSheetAnimated:isAnimated];
    [self arrangeSheetShadowsAnimated:isAnimated];

    for (LWSpineView *spine in self.pages) {
        let place = [self.arrangement frameOfPage:spine.page];
        if (place.size.width > 0) spine.hidden = NO;
        [self moveView:spine to:place animated:isAnimated && !spine.isHidden];
    }
    if (self.shownPage == open) return;

    self.shownPage = open;
    if (open == LWShelfPageNone) {
        if (!self.state.openBook) [self focus:left.hotspots.firstObject];
        return;
    }

    let spine = self.pages[open - 1];
    if ([spine reopenSheetAnimated:isAnimated]) {
        [self focus:spine.placeOfReturn];
        return;
    }
    let provider = self.providers[@(open)];
    let content = provider ? provider() : nil;
    [spine openSheetWithContent:content width:NSWidth(spine.frame) - LWShelfSpineWidthOfPage(open) animated:isAnimated];
    [self focus:spine.heading];
}

/// The shadows of a sheet are finished pictures that glide with its neighbors.
- (void)arrangeSheetShadowsAnimated:(BOOL)isAnimated {
    let open = self.state.openPage;
    let page = open == LWShelfPageNone ? self.shownPage : open;
    if (page == LWShelfPageNone) return;

    let place = [self.arrangement frameOfPage:page];
    let height = NSHeight(self.bounds);
    let spine = self.pages[page - 1];
    let was = CGRectOffset(spine.frame, LWShelfSeenX(spine.layer) - NSMinX(spine.frame), 0);
    _shadowBefore.frame = CGRectMake(CGRectGetMinX(place) - kSheetShadowWidth, 0, kSheetShadowWidth, height);
    _shadowBehind.frame = CGRectMake(CGRectGetMaxX(place), 0, kSheetShadowWidth, height);
    for (CALayer *shadow in @[_shadowBefore, _shadowBehind]) {
        let way = shadow == _shadowBefore ? CGRectGetMinX(was) - CGRectGetMinX(place) : CGRectGetMaxX(was) - CGRectGetMaxX(place);
        if (isAnimated) LWShelfGlide(shadow, shadow.position.x + way);
        else [shadow removeAnimationForKey:@"glide"];
        // The first page has nothing to its left.
        LWShelfFade(shadow, open != LWShelfPageNone && (shadow == _shadowBehind || CGRectGetMinX(place) > 0), isAnimated ? LWShelfMotionTime : 0, 0);
    }
}

- (void)arrangeRailsAnimated:(BOOL)isAnimated {
    let height = NSHeight(self.bounds), scale = self.window.backingScaleFactor;

    _wall.frame = self.bounds;
    [self move:_leftRail to:self.arrangement.leftRail animated:isAnimated];
    var rail = self.arrangement.rightRail;
    // Without a player it stands right outside, so that it can glide in and out.
    if (rail.size.width <= 0) rail.size.width = self.arrangement.leftRail.size.width;
    [self move:_rightRail to:rail animated:isAnimated];
    let player = self.arrangement.player;
    if ([self.playerLevels respondsToSelector:@selector(takeRoom:animated:)]) [self.playerLevels takeRoom:player animated:isAnimated];
    else if (self.player) [self moveView:self.player to:player animated:isAnimated];

    if (scale > 0 && (height != _paintedHeight || scale != _paintedScale)) {
        _paintedHeight = height;
        _paintedScale = scale;
        [self paintRails];
    }
}

- (void)paintRails {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        id rail = [LWShelfPictures railWithHeight:self->_paintedHeight scale:self->_paintedScale];
        self->_leftRail.contents = rail;
        self->_rightRail.contents = rail;
        [self->_row paintWithScale:self->_paintedScale];
        id sheet = [LWShelfPictures shadowWithWidth:kSheetShadowWidth strength:kSheetShadowStrength scale:self->_paintedScale];
        self->_shadowBefore.contents = self->_shadowBehind.contents = sheet;
        self->_shadowBefore.transform = CATransform3DMakeScale(-1, 1, 1);
    }];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    if (_paintedHeight <= 0) return;

    for (CALayer *layer in @[_leftRail, _rightRail]) LWShelfDissolve(layer, kAppearanceTime);
    LWShelfAtOnce(^{ [self paintRails]; });
    // Suggestions take their color from the fixed spines, and the sheet of the episodes lies on another paper.
    if (self.state.suggestions || self.state.openBook.hasEpisodes) [self paintBooks];
}

// MARK: - Books in the shelf

- (void)createSpines {
    for (LWShelfPodcast *podcast in self.state.books) {
        let identifier = podcast.identifier;
        let known = self.books[identifier];
        let actions = self.state.suggestions ? nil : [self actionsOfBook:identifier];
        if (known) {
            known.spine.accessibilityCustomActions = actions;
            known.podcast = podcast;
            known.suggestion = [self.state isSuggestion:podcast];
            known.hasDigit = [self.source digitOfPodcast:identifier] > 0;
            continue;
        }
        let spine = [[LWBookSpineView alloc] initWithPodcast:podcast];
        spine.prefersNoMotion = self.prefersNoMotion;
        spine.suggestion = [self.state isSuggestion:podcast];
        spine.hasDigit = [self.source digitOfPodcast:identifier] > 0;
        self.books[identifier] = spine;

        @weakify(self, spine);
        spine.spine.action = ^{ @strongify(self); [self toggleBook:identifier]; };
        spine.spine.accessibilityCustomActions = actions;
        spine.spine.hold = ^(NSEvent *press) { @strongify(self); [self liftBook:identifier press:press]; };
        spine.listen.action = ^{
            @strongify(self, spine);
            let isSuggestion = spine.isSuggestion;
            [self request:^{
                if (isSuggestion) [self.source toggleSubscription:identifier];
                else [self.source toggleListening:identifier];
            }];
        };
        spine.spine.contextMenu = spine.listen.contextMenu = ^NSMenu *{
            @strongify(self, spine);
            return self && spine ? [LWShelfMenu menuForPodcast:spine.podcast source:self.source] : nil;
        };
        [self loadCoverOfPodcast:podcast];
    }
}

- (void)loadCoverOfPodcast:(LWShelfPodcast *)podcast {
    @weakify(self);
    [self.source loadCoverOfPodcast:podcast.identifier completion:^(id cover) { @strongify(self); [self takeCover:cover ofPodcast:podcast]; }];
}

/// Asks once more for every cover that failed or changed. This happens only when the source has news, so nothing repeats by itself. A cover that stays gives its colors once more where the podcast got another book.
- (void)loadMissingCovers {
    for (LWShelfPodcast *podcast in self.state.books) {
        let spine = self.books[podcast.identifier];
        if (!spine) continue;

        if (!spine.book.cover || !LWIsSameKey(spine.coverKey, podcast.coverKey)) [self loadCoverOfPodcast:podcast];
        else if (![spine.book.identifier isEqualToString:podcast.bookID]) [self takeCover:(__bridge id)spine.book.cover ofPodcast:podcast];
    }
}

- (void)takeCover:(id)cover ofPodcast:(LWShelfPodcast *)podcast {
    @weakify(self);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        let colors = [LWCoverPalette.sharedPalette colorsForPodcast:podcast.identifier name:podcast.name cover:(__bridge CGImageRef)cover];
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            let spine = self.books[podcast.identifier];
            // A late answer never replaces a newer cover.
            if (!spine || (spine.book.cover && !LWIsSameKey(podcast.coverKey, spine.podcast.coverKey))) return;

            [spine setCover:cover ground:colors.ground ink:colors.ink];
            spine.coverKey = podcast.coverKey;
            [self paintBooks];
            // A book in the hand stays there. Once it is down, its color counts.
            if (self.sorting.kind == LWShelfOrderKindColor && !self.carried) [self sortBooks];
        });
    });
}

/// Paints whatever changed without any motion, for the size the arrangement gives it. During a motion it is shown at its end.
- (void)paintBooks {
    if (self.inLiveResize) return;

    let now = NSDate.date;
    @weakify(self);
    for (LWShelfPodcast *podcast in self.state.books) {
        let spine = self.books[podcast.identifier];
        dispatch_block_t show = ^{ @strongify(self); if (!self.isGliding && !self.isPreparing) [spine settle]; };
        if (![spine prepareSize:[self sizeOfBook:podcast] scale:self.window.backingScaleFactor now:now completion:show]) show();
    }
    dispatch_block_t show = ^{
        @strongify(self);
        let identifier = self.state.openBook.identifier;
        let book = identifier ? self.outside[identifier] : nil;
        if (book && self.front) [self giveFrontTo:book];
        else if (identifier) [self arrangeAnimated:YES];
    };
    [self paintFrontThen:show];
    [self scheduleMinute];
}

/// Hands the books to the row. One that is outside, on its way, in a hand or on air stands upright.
- (void)arrangeBooksAnimated:(BOOL)isAnimated {
    [self letGoOfLostBooks];
    let spines = [NSMutableArray<LWBookSpineView *> new];
    let upright = [NSMutableSet<NSString *> setWithArray:self.outside.allKeys];
    let open = self.state.openBook.identifier;
    if (open) [upright addObject:open];
    for (LWCarriedBook *book in self.booksInAir) [upright addObject:book.spine.podcast.identifier];
    for (LWShelfPodcast *podcast in self.state.books) {
        [spines addObject:self.books[podcast.identifier]];
        if (LWShelfBroadcastIsAudible(podcast.broadcast) && ![self.state isSuggestion:podcast]) [upright addObject:podcast.identifier];
    }
    self.order = [self.state.books valueForKey:@"identifier"];
    _row.frame = self.bounds;
    [_row arrangeSpines:spines upright:upright sides:[self.sorting sidesOfBooks:self.state.books] room:self.arrangement.shelf books:self.arrangement.books showing:open animated:isAnimated];
    for (LWBookSpineView *spine in spines) {
        if (!isAnimated) [spine stretch];
        [spine settle];
    }
}

/// Lets the books make room or lean again. An arrangement that is still being prepared does it anyway.
- (void)glideBooks {
    if (self.isPreparing) return;

    if (self.prefersNoMotion) LWShelfDissolve(_row.layer, LWShelfFadeTime);
    [self arrangeBooksAnimated:!self.prefersNoMotion];
    if (_row.timeLeft <= 0 || self.isGliding) return;
    self.isGliding = YES;
    [self endMotionAfter:_row.timeLeft];
}

// MARK: - Arranging by hand

/// Every book that is in the hand or on its way down.
- (NSArray<LWCarriedBook *> *)booksInAir { return self.carried ? [self.landing arrayByAddingObject:self.carried] : [self.landing copy]; }

- (LWCarriedBook *)landingBook:(NSString *)identifier {
    for (LWCarriedBook *book in self.landing) if ([book.spine.podcast.identifier isEqualToString:identifier]) return book;
    return nil;
}

/// Takes a book into the hand that holds the button down on it.
- (void)liftBook:(NSString *)identifier press:(NSEvent *)press {
    let spine = self.books[identifier];
    let window = [self.window isKindOfClass:LWShelfWindow.class] ? (LWShelfWindow *)self.window : nil;
    if (!window || self.carried || self.outside[identifier] || ![self.order containsObject:identifier] || self.state.suggestions) return;

    LWShelfNoteAction(self);
    let landing = [self landingBook:identifier];
    if (landing) {
        [self.landing removeObject:landing];
        [landing lift];
    }
    self.carried = landing ?: [[LWCarriedBook alloc] initWithSpine:spine shelf:self level:LWShelfLevelCarried];
    _row.remembersSides = YES;
    _hand = [self convertPoint:press.locationInWindow fromView:nil];
    _grip = _hand.x - self.carried.middle;
    _isRearranged = NO;
    let places = [[LWShelfPlaces alloc] initWithRow:_row.row book:identifier];
    _groupsBefore = [places groupsAtPlace:places.present];
    [self glideBooks];

    @weakify(self);
    _hasEpisodes = NO;
    [self.source loadEpisodesOfPodcast:identifier completion:^(NSArray<LWEpisode *> *episodes) {
        @strongify(self);
        if (!self || ![self.carried.spine.podcast.identifier isEqualToString:identifier]) return;
        self->_hasEpisodes = episodes.count > 0;
        [self tellPlayer];
    }];
    [window givePressTo:^(NSEvent *event) {
        @strongify(self);
        if (!event) [self returnCarriedBook];
        else if (event.type == NSEventTypeLeftMouseUp) [self letCarriedBookGo];
        else [self carryTo:[self convertPoint:event.locationInWindow fromView:nil]];
    }];
}

- (void)carryTo:(CGPoint)hand {
    _hand = hand;
    self.carried.middle = hand.x - _grip;
    [self makeRoom];
    [self scrollAtEnd];
    [self tellPlayer];
}

/// Tells the player whether it would play the carried book now.
- (void)tellPlayer {
    let isAudible = _hasEpisodes || LWShelfBroadcastIsAudible(self.carried.spine.podcast.broadcast);
    if (self.willPlay) self.willPlay(self.carried && isAudible && self.isCarriedOverPlayer);
}

/// Whether the book would stand in the row if it were let go now.
- (BOOL)isCarriedInRow {
    let middle = self.carried.middle;
    return NSPointInRect(_hand, self.bounds) && middle >= CGRectGetMinX(_row.room) && middle <= CGRectGetMaxX(_row.room);
}

/// Both groups with only the books that others have as well.
static NSArray<NSArray<NSString *> *> *Known(NSArray<NSArray<NSString *> *> *groups, NSArray<NSArray<NSString *> *> *others) {
    let isKnown = [NSPredicate predicateWithFormat:@"SELF IN %@", [others.firstObject arrayByAddingObjectsFromArray:others.lastObject]];
    return @[[groups.firstObject filteredArrayUsingPredicate:isKnown], [groups.lastObject filteredArrayUsingPredicate:isKnown]];
}

/// Opens the gap where the book is carried, or gives it back its own one where there is no place.
- (void)makeRoom {
    let identifier = self.carried.spine.podcast.identifier;
    let places = [[LWShelfPlaces alloc] initWithRow:_row.row book:identifier];
    // News may have sorted the others meanwhile.
    if (!_isRearranged && !self.isPreparing) _groupsBefore = [places groupsAtPlace:places.present];
    var place = places.present;
    var groups = _groupsBefore;
    if (self.isCarriedInRow) {
        place = [places placeNearestTo:self.carried.middle - CGRectGetMinX(_row.room) + _row.scroll after:place];
        groups = [places groupsAtPlace:place];
    }
    // Podcasts that came or went meanwhile say nothing about the place of the book.
    let isRearranged = ![Known(groups, _groupsBefore) isEqual:Known(_groupsBefore, groups)];
    if (isRearranged ? place == places.present : !_isRearranged) return;

    _isRearranged = isRearranged;
    if (isRearranged) [self arrangeGroups:groups moved:identifier];
    else {
        [self.sorting revert];
        [self.state sortBooks];
        [self glideBooks];
    }
}

/// Shows both groups in another order, which nobody keeps yet.
- (void)arrangeGroups:(NSArray<NSArray<NSString *> *> *)groups moved:(NSString *)identifier {
    let names = [self.sorting namesOfBooks:self.state.books];
    [self.sorting arrangeLeft:[names objectsForKeys:groups.firstObject notFoundMarker:@""] right:[names objectsForKeys:groups.lastObject notFoundMarker:@""]
                        moved:names[identifier]];
    [self.state sortBooks];
    [self glideBooks];
}

/// Points per second the row moves on, because the hand is at one of its ends.
- (CGFloat)scrollSpeed {
    if (!self.carried || !self.isCarriedInRow) return 0;

    let before = kReach - (_hand.x - CGRectGetMinX(_row.room)), behind = kReach - (CGRectGetMaxX(_row.room) - _hand.x);
    let depth = MAX(before, behind);
    let hasMore = before > behind ? _row.scroll > 0 : _row.scroll < _row.overflow;
    if (depth <= 0 || !hasMore) return 0;
    return (before > behind ? -1 : 1) * (kSlowScroll + (kFastScroll - kSlowScroll) * MIN(1, depth / kReach));
}

- (void)scrollAtEnd {
    if (self.scrollSpeed == 0) {
        [_scroller invalidate];
        _scroller = nil;
    }
    else if (!_scroller) {
        _scroller = [(self.window.screen ?: NSScreen.mainScreen) displayLinkWithTarget:self selector:@selector(scrollOn:)];
        [_scroller addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

- (void)scrollOn:(CADisplayLink *)link {
    [_row scrollBy:self.scrollSpeed * (link.targetTimestamp - link.timestamp)];
    [self makeRoom];
    [self scrollAtEnd];
}

/// Takes the book out of the hand, which has nothing to hold from then on.
- (LWCarriedBook *)emptyHand {
    let book = self.carried;
    self.carried = nil;
    [self scrollAtEnd];
    [self tellPlayer];
    [(LWShelfWindow *)self.window givePressTo:nil];
    return book;
}

- (BOOL)isCarriedOverPlayer {
    let player = self.arrangement.player;
    return NSPointInRect(_hand, self.bounds) && CGRectGetWidth(player) > 0 && self.carried.middle >= CGRectGetMinX(player);
}

/// Over the player the book is played and returns. Anywhere else it goes to the gap that waits for it.
- (void)letCarriedBookGo {
    [self makeRoom];
    let identifier = self.isCarriedOverPlayer ? self.carried.spine.podcast.identifier : nil;
    [self putCarriedBookDown];
    if (identifier) [self playBook:identifier];
}

/// Plays the broadcast of a podcast, or its latest episode. What plays already goes on.
- (void)playBook:(NSString *)identifier {
    if (LWShelfBroadcastIsAudible(self.books[identifier].podcast.broadcast)) {
        if (![self.source.listeningID isEqualToString:identifier]) [self.source toggleListening:identifier];
        return;
    }
    @weakify(self);
    [self.source loadEpisodesOfPodcast:identifier completion:^(NSArray<LWEpisode *> *episodes) {
        @strongify(self);
        let latest = episodes.firstObject;
        if (latest && self.source.listeningEpisode != latest.number) [self.source toggleEpisode:latest];
    }];
}

/// Lets the book glide into the gap that waits for it and keeps the order.
- (void)putCarriedBookDown {
    let book = [self emptyHand];
    if (!book) return;

    [self.landing addObject:book];
    [book putDown];
    if (_isRearranged) [self.sorting commit];
    else [self sortBooks];
}

- (BOOL)returnCarriedBook {
    if (!self.carried) return NO;

    if (_isRearranged) {
        [self.sorting revert];
        [self.state sortBooks];
        _isRearranged = NO;
    }
    [self putCarriedBookDown];
    return YES;
}

/// A podcast may leave the shelf whilst somebody holds its book. Its spine fades like any other one.
- (void)letGoOfLostBooks {
    let books = [self.state.books valueForKey:@"identifier"];
    for (LWCarriedBook *book in self.booksInAir) {
        if ([books containsObject:book.spine.podcast.identifier]) continue;
        if (book == self.carried) {
            [self emptyHand];
            [self.sorting revert];
            [self.state sortBooks];
        }
        [book giveBack];
        [self.landing removeObject:book];
    }
}

// MARK: - Arranging without a hand

- (NSString *)focusedBook {
    let index = self.focusedSpineIndex;
    let view = index == NSNotFound ? nil : self.spineViews[index];
    return [view isKindOfClass:LWBookSpineView.class] ? ((LWBookSpineView *)view).podcast.identifier : nil;
}

/// Every place of a book that can be moved right now, or `nil`.
- (LWShelfPlaces *)placesOfBook:(NSString *)identifier {
    let isThere = identifier && !self.carried && !self.outside[identifier] && !self.state.suggestions && [_row.row.books containsObject:identifier];
    return isThere ? [[LWShelfPlaces alloc] initWithRow:_row.row book:identifier] : nil;
}

- (BOOL)canMoveBook:(NSString *)identifier by:(NSInteger)step {
    let places = [self placesOfBook:identifier];
    return places && [places placeBeside:step] != NSNotFound;
}

- (BOOL)moveBook:(NSString *)identifier by:(NSInteger)step {
    if (![self canMoveBook:identifier by:step]) return NO;

    LWShelfNoteAction(self);
    let places = [self placesOfBook:identifier];
    let groups = [places groupsAtPlace:[places placeBeside:step]];
    _row.remembersSides = NO;
    [self arrangeGroups:groups moved:identifier];
    [self.sorting commit];
    [_row showBook:identifier animated:!self.prefersNoMotion];

    let isLeft = [groups.firstObject containsObject:identifier];
    let group = isLeft ? groups.firstObject : groups.lastObject;
    let index = [group indexOfObject:identifier];
    let first = isLeft ? NSLocalizedString(@"First book of the left group", @"VoiceOver, after a book was moved")
                       : NSLocalizedString(@"First book of the right group", @"VoiceOver, after a book was moved");
    let behind = isLeft ? NSLocalizedString(@"Behind %@, left group", @"VoiceOver, after a book was moved, name of the podcast before it")
                        : NSLocalizedString(@"Behind %@, right group", @"VoiceOver, after a book was moved, name of the podcast before it");
    LWShelfAnnounce(index == 0 ? first : [NSString stringWithFormat:behind, self.books[group[index - 1]].podcast.name], self);
    return YES;
}

/// What VoiceOver offers for a book besides opening it.
- (NSArray<NSAccessibilityCustomAction *> *)actionsOfBook:(NSString *)identifier {
    @weakify(self);
    return @[
        [[NSAccessibilityCustomAction alloc] initWithName:NSLocalizedString(@"Move Book to the Left", @"Main Menu Item Title and VoiceOver")
                                                  handler:^{ @strongify(self); return [self moveBook:identifier by:-1]; }],
        [[NSAccessibilityCustomAction alloc] initWithName:NSLocalizedString(@"Move Book to the Right", @"Main Menu Item Title and VoiceOver")
                                                  handler:^{ @strongify(self); return [self moveBook:identifier by:1]; }]
    ];
}

// MARK: - Books outside

- (CGRect)placeOfFront:(NSString *)identifier {
    if (![self.order containsObject:identifier]) return self.outside[identifier].place;

    let hasEpisode = self.state.openEpisode != 0 && [identifier isEqualToString:self.state.openBook.identifier];
    return [self.arrangement frontAround:[_row middleOfBook:identifier] withEpisode:hasEpisode];
}

- (BOOL)choosesDigit { return self.choosingID && self.state.openBook.isPinned && [self.choosingID isEqualToString:self.state.openBook.identifier]; }

- (NSArray<NSNumber *> *)buttonsForPodcast:(LWShelfPodcast *)podcast {
    let buttons = [NSMutableArray<NSNumber *> new];
    if (self.choosesDigit) {
        for (NSUInteger digit = LWShelfFirstDigit; digit <= LWShelfLastDigit; digit++) [buttons addObject:@(digit)];
        return buttons;
    }
    if (LWShelfBroadcastIsAudible(podcast.broadcast)) [buttons addObject:@(LWFrontButtonListen)];
    [buttons addObjectsFromArray:@[@(LWFrontButtonSubscribe), @(LWFrontButtonPin)]];
    if (podcast.isPinned) [buttons addObject:@(LWFrontButtonDigit)];
    if (podcast.website) [buttons addObject:@(LWFrontButtonWebsite)];
    if (podcast.twitter) [buttons addObject:@(LWFrontButtonTwitter)];
    if (podcast.chat) [buttons addObject:@(LWFrontButtonChat)];
    return buttons;
}

/// The titles of a button on a front, before and after pressing. One with a sign has empty ones.
- (NSArray<NSString *> *)titlesOfButton:(NSUInteger)button digit:(NSUInteger)digit {
    switch (button) {
        case LWFrontButtonListen: return @[NSLocalizedString(@"Listen live", @"Button on a front"), NSLocalizedString(@"Pause", @"Button on a front")];
        case LWFrontButtonSubscribe: return @[NSLocalizedString(@"Subscribe", @"Button on a front"), NSLocalizedString(@"Subscribed", @"Button on a front")];
        case LWFrontButtonPin: return @[NSLocalizedString(@"Put in Shelf", @"Button on a front"), NSLocalizedString(@"In Shelf", @"Button on a front")];
        default: break;
    }
    if (LWLinkSign(button)) return @[@"", @""];
    let number = button == LWFrontButtonDigit ? digit : button;
    NSString *title = number ? [NSString stringWithFormat:@"⌘%lu", number] : @"⌘…";
    return @[title, title];
}

/**
 Paints the front of the open podcast where the last one does not fit any more.

 @param done Called on the main thread when it is there.
 @return `NO` where nothing has to be painted. Then `done` is not called.
 */
- (BOOL)paintFrontThen:(dispatch_block_t)done {
    let podcast = self.state.openBook;
    let scale = self.window.backingScaleFactor;
    if (!podcast || ![self.state.books containsObject:podcast] || scale <= 0) {
        self.front = nil;
        self.askedFrontLook = nil;
        self.choosingID = nil;
        return NO;
    }
    if (!self.choosesDigit) self.choosingID = nil;
    let digit = [self.source digitOfPodcast:podcast.identifier];
    let buttons = [self buttonsForPodcast:podcast];
    let size = [self.arrangement frontAround:0].size;
    LWBook *book = [self.books[podcast.identifier].book copy];
    book.title = podcast.name;
    book.text = podcast.text;
    book.creator = podcast.creator;
    book.hasContents = podcast.hasEpisodes;
    let isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] == NSAppearanceNameDarkAqua;
    if (book.hasContents) book.paperColor = LWCoverColorsMix(book.groundColor, isDark ? kDarkPaper : kPaper, kPaperShare);
    let look = [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%lu|%x|%x|%d%x|%p|%g|%g|%g", podcast.identifier, podcast.name, podcast.creator, podcast.text,
                [buttons componentsJoinedByString:@" "], digit, book.groundColor, book.inkColor, book.hasContents, book.paperColor, book.cover, size.width, size.height, scale];
    let isShown = self.outside[podcast.identifier] && [look isEqualToString:self.frontLook];
    if (isShown || (self.front && [look isEqualToString:self.askedFrontLook])) return NO;

    self.front = nil;
    self.askedFrontLook = look;
    self.askedFrontButtons = buttons;
    let titles = [NSMutableArray<NSArray<NSString *> *> new];
    for (NSNumber *button in buttons) [titles addObject:[self titlesOfButton:button.unsignedIntegerValue digit:digit]];
    let filled = self.choosesDigit ? [buttons indexOfObject:@(digit)] : 0;
    @weakify(self);
    [LWBookRenderer.sharedRenderer paintFrontOfBook:book size:size scale:scale buttonTitles:titles filled:filled completion:^(LWBookFront *front) {
        @strongify(self);
        [front.buttons enumerateObjectsUsingBlock:^(LWBookButton *button, NSUInteger index, BOOL *stop) {
            let kind = buttons[index].unsignedIntegerValue;
            let sign = LWLinkSign(kind);
            if (!sign) return;
            NSImage *picture = [[NSImage imageNamed:sign] copy];
            picture.size = NSMakeSize(kLinkSign, kLinkSign);
            button.picture = [picture imageTintedWithColor:[NSColor colorWithShelfValue:[book buttonColorFilled:YES state:BOOK_BUTTON_IDLE]]];
            button.name = LWLinkName(kind);
        }];
        if ([look isEqualToString:self.askedFrontLook]) self.front = front;
        done();
    }];
    return YES;
}

- (void)giveFrontTo:(LWBookView *)book {
    let focused = [book.hotspots indexOfObjectIdenticalTo:(LWShelfHotspot *)self.window.firstResponder];
    let button = focused < self.frontButtons.count ? self.frontButtons[focused] : nil;
    [book showFront:self.front place:[self placeOfFront:book.spine.podcast.identifier]];
    [self frontWasTaken];
    [self giveEpisodesTo:book];
    if (!button || !book.isStanding) return;

    // Between a digit and the choice of one, the focus goes to the button that took the place of the other.
    let digit = @([self.source digitOfPodcast:book.spine.podcast.identifier]);
    for (NSNumber *next in @[button, self.choosesDigit ? digit : @(LWFrontButtonDigit), @(LWShelfFirstDigit)]) {
        let index = [self.frontButtons indexOfObject:next];
        if (index == NSNotFound) continue;
        [self focus:book.hotspots[index]];
        return;
    }
}

- (void)frontWasTaken {
    self.frontLook = self.askedFrontLook;
    self.frontButtons = self.askedFrontButtons;
    self.front = nil;
}

/// Puts the list onto a front with a sheet for it, in the colors the front has now.
- (void)giveEpisodesTo:(LWBookView *)book {
    let podcast = book.spine.podcast;
    let identifier = podcast.identifier;
    if (!podcast.hasEpisodes) {
        [self.episodes removeObjectForKey:identifier];
        book.contents = nil;
        return;
    }

    let known = self.episodes[identifier];
    let episodes = known ?: [[LWBookEpisodes alloc] initWithPodcast:podcast source:self.source];
    [episodes setGround:[NSColor colorWithShelfValue:book.spine.book.groundColor] ink:[NSColor colorWithShelfValue:book.spine.book.inkColor]];
    if (known) return;

    self.episodes[identifier] = episodes;
    @weakify(self, book);
    episodes.choose = ^(int64_t number, BOOL isStep) { @strongify(self); [self chooseEpisode:number isStep:isStep]; };
    episodes.didFillSheet = ^{ @strongify(self, book); if (book) [self laySheetOn:book animated:YES]; };
    episodes.didLoseEpisode = ^{ @strongify(self); if (self.state.openEpisode) [self chooseEpisode:0 isStep:NO]; };
    book.contents = episodes.page;
}

/// Lets the second sheet of a book come, stay or go, as the state asks for it.
- (void)laySheetOn:(LWBookView *)book animated:(BOOL)isAnimated {
    let identifier = book.spine.podcast.identifier;
    let episodes = self.episodes[identifier];
    let isOpen = [identifier isEqualToString:self.state.openBook.identifier];
    let last = episodes.open;
    episodes.podcast = book.spine.podcast;
    episodes.open = isOpen ? self.state.openEpisode : 0;

    let glides = isAnimated && !self.prefersNoMotion && self.window;
    let sheet = episodes.sheet;
    let isCovering = self.arrangement.episodePlace == LWShelfEpisodePlaceInsteadOfList;
    let owner = self.window.firstResponder;
    let isInSheet = book.sheet && [owner isKindOfClass:NSView.class] && [(NSView *)owner isDescendantOf:book.sheet];
    if (sheet && isAnimated && !glides && sheet != book.sheet) LWShelfDissolve(book.layer, LWShelfFadeTime);
    let isNew = sheet && book.isStanding && sheet != book.sheet;
    [book showSheet:sheet frame:[self.arrangement frameOfEpisodeOnFront:book.place.size list:book.contentsPlace] covering:isCovering animated:glides];
    if (isNew && isCovering) [self focus:sheet.heading];
    else if (isNew && self.window) NSAccessibilityPostNotificationWithUserInfo(self.window, NSAccessibilityLayoutChangedNotification, @{NSAccessibilityUIElementsKey: @[sheet.heading]});
    if (isInSheet && !sheet && isOpen) {
        if (last > 0) [episodes.page focusEpisode:last];
        else [self focus:book.heading];
    }
}

- (void)arrangeOutsideAnimated:(BOOL)isAnimated {
    let open = self.state.openBook.identifier;
    for (NSString *identifier in self.outside.allKeys) {
        let book = self.outside[identifier];
        [book followToPlace:[self placeOfFront:identifier] animated:isAnimated];
        if ([identifier isEqualToString:open] || !book.isOut) continue;
        [self laySheetOn:book animated:isAnimated];

        if (!open && self.state.openPage == LWShelfPageNone) [self focus:book.spine.spine];
        [book send:NO animated:isAnimated];
        // A guest has no place to return to, so it goes out on its way.
        if (isAnimated && ![self.order containsObject:identifier]) LWShelfFade(book.layer, 0, 0.3, BOOK_DURATION_MS / 1000.0 - 0.3);
    }
    if (!open) return;

    var book = self.outside[open];
    let landing = book ? nil : [self landingBook:open];
    let wait = isAnimated && !book ? MAX([_row timeUntilUpright:open], landing.timeLeft) : 0;
    if (wait > 0) {
        let motion = self.motion;
        @weakify(self);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @strongify(self);
            if (motion == self.motion) [self arrangeOutsideAnimated:YES];
        });
        return;
    }
    if (landing) {
        [landing giveBack];
        [self.landing removeObject:landing];
    }
    if (!book && self.front) {
        book = [[LWBookView alloc] initWithSpine:self.books[open] front:self.front place:[self placeOfFront:open]];
        [self frontWasTaken];
        self.outside[open] = book;
        [self operate:book identifier:open];
        [self giveEpisodesTo:book];
        [self addSubview:book];
        // The spine may still glide to its place. The book glides with it.
        let home = self.books[open];
        if (isAnimated) LWShelfGlide(book.layer, [_row seenLeftOfSpine:home] - NSMinX(home.place));
    }
    else if (book && self.front) [self giveFrontTo:book];
    if (!book) return;

    if (!book.isOut) {
        book.layer.zPosition = LWShelfLevelOut + (CGFloat)++self.booksPulledOut;
        LWShelfFade(book.layer, 1, 0, 0);
        [book send:YES animated:isAnimated];
    }
    [self laySheetOn:book animated:isAnimated];
}

- (void)operate:(LWBookView *)book identifier:(NSString *)identifier {
    @weakify(self, book);
    book.putBack = ^{
        @strongify(self);
        LWShelfNoteAction(self);
        // The second sheet leaves with its book.
        if (self.state.openEpisode) [self.state toggleEpisode:0];
        [self putBack];
    };
    book.showWholeText = ^{ @strongify(self); [self chooseEpisode:LWShelfWholeText isStep:NO]; };
    book.press = ^(NSUInteger index) {
        @strongify(self);
        if (index >= self.frontButtons.count) return;
        let button = self.frontButtons[index].unsignedIntegerValue;
        // What the address is now counts, not what it was when the book came out.
        let podcast = self.state.openBook;
        let address = button == LWFrontButtonWebsite ? podcast.website : button == LWFrontButtonTwitter ? podcast.twitter : button == LWFrontButtonChat ? podcast.chat : nil;
        if (button >= LWFrontButtonWebsite) {
            if (address) self.openLink(address);
            return;
        }
        [self request:^{
            switch (button) {
                case LWFrontButtonListen: [self.source toggleListening:identifier]; break;
                case LWFrontButtonSubscribe: [self.source toggleSubscription:identifier]; break;
                case LWFrontButtonPin: [self.source togglePin:identifier]; break;
                case LWFrontButtonDigit: self.choosingID = identifier; break;
                default:
                    self.choosingID = nil;
                    if (button != [self.source digitOfPodcast:identifier]) [self.source giveDigit:button toPodcast:identifier];
            }
        }];
    };
    book.didArrive = ^(BOOL isOut) {
        @strongify(self, book);
        if (isOut) {
            // Whatever lies behind the front has to forget the pointer.
            for (LWBookSpineView *spine in self.books.allValues) [spine.spine refreshPointer];
            [self focus:book.heading];
            [self laySheetOn:book animated:YES];
        }
        else if (self.outside[identifier] == book) {
            [self.outside removeObjectForKey:identifier];
            [self.episodes removeObjectForKey:identifier];
            if (![self.order containsObject:identifier]) {
                [self->_row removeSpine:self.books[identifier]];
                [self.books removeObjectForKey:identifier];
            }
            [self glideBooks];
        }
        [self stirBooks];
    };
}

/// Hands the focus over, unless it is in something that does not belong to the shelf.
- (void)focus:(NSView *)view {
    if (!view || !self.window) return;

    let owner = self.window.firstResponder;
    if ([owner isKindOfClass:NSView.class] && (![(NSView *)owner isDescendantOf:self] || (self.player && [(NSView *)owner isDescendantOf:self.player]))) return;
    [self giveFocusTo:view];
}

- (void)giveFocusTo:(NSView *)view {
    if (!view) return;
    [self.window makeFirstResponder:view];
    NSAccessibilityPostNotificationWithUserInfo(view, NSAccessibilityFocusedUIElementChangedNotification, nil);
    NSAccessibilityPostNotificationWithUserInfo(self.window, NSAccessibilityLayoutChangedNotification, @{NSAccessibilityUIElementsKey: @[view]});
}

// MARK: - What moves by itself

- (void)setPrefersNoMotion:(BOOL)prefersNoMotion {
    _prefersNoMotion = _row.prefersNoMotion = prefersNoMotion;
    for (LWBookSpineView *spine in self.books.allValues) spine.prefersNoMotion = prefersNoMotion;
    [self stirBooks];
}

- (void)displayOptionsDidChange {
    self.prefersNoMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    for (LWSpineView *page in self.pages) [page markEdge];
    for (NSString *identifier in self.order) [self.books[identifier] markEdge];
    // The notes on the books get stronger or weaker.
    [self paintBooks];
}

- (BOOL)isWatched { return [self.window isKindOfClass:LWShelfWindow.class] && ((LWShelfWindow *)self.window).isWatched; }

- (void)watchedDidChange {
    [self stirBooks];
    // Whilst nobody looked, the minutes went on.
    if (self.isWatched) [self paintBooks];
    else [self scheduleMinute];
}

/// Decides which bars move and which follow the sound.
- (void)stirBooks {
    let isAwake = self.isWatched && !self.prefersNoMotion;
    let listeningID = self.source.listeningID;
    for (NSString *identifier in self.books) {
        let spine = self.books[identifier];
        spine.listening = [identifier isEqualToString:listeningID];
        spine.awake = isAwake && !self.outside[identifier].isStanding;
    }

    let openBook = self.state.openBook;
    let book = openBook ? self.outside[openBook.identifier] : nil;
    if (book) {
        let pressed = NSMutableIndexSet.new;
        [self.frontButtons enumerateObjectsUsingBlock:^(NSNumber *button, NSUInteger index, BOOL *stop) {
            let kind = button.unsignedIntegerValue;
            if ((kind == LWFrontButtonListen && [openBook.identifier isEqualToString:listeningID]) || (kind == LWFrontButtonSubscribe && openBook.isSubscribed)
                || (kind == LWFrontButtonPin && openBook.isPinned)) [pressed addIndex:index];
        }];
        if (![pressed isEqualToIndexSet:book.pressed]) book.pressed = pressed;
        [self describeDigitsOf:book];
    }

    let watches = isAwake && listeningID && self.books[listeningID];
    if (watches && !self.levels) {
        @weakify(self);
        self.levels = [self.source watchLevels:^(NSArray<NSNumber *> *bands) {
            @strongify(self);
            let current = self.source.listeningID;
            if (current) [self.books[current] showLevels:bands];
        }];
    }
    else if (!watches && self.levels) {
        [self.source stopWatchingLevels:self.levels];
        self.levels = nil;
    }
}

/// Tells who has a digit, and what the button without one is for.
- (void)describeDigitsOf:(LWBookView *)book {
    if (book.hotspots.count <= self.frontButtons.count) return;

    [self.frontButtons enumerateObjectsUsingBlock:^(NSNumber *button, NSUInteger index, BOOL *stop) {
        let digit = button.unsignedIntegerValue;
        if (digit < LWFrontButtonDigit || digit >= LWFrontButtonWebsite) return;
        let hotspot = book.hotspots[index];
        NSString *choose = NSLocalizedString(@"Choose a digit", @"Button on a front, for the shortcut of the podcast");
        if (digit == LWFrontButtonDigit) {
            if ([self.source digitOfPodcast:book.spine.podcast.identifier] == 0) hotspot.accessibilityLabel = choose;
            hotspot.toolTip = hotspot.accessibilityHelp = choose;
            return;
        }
        let owner = [self.source podcastAtDigit:digit];
        NSString *name = nil;
        for (LWShelfPodcast *podcast in owner ? self.source.podcasts : @[]) if ([podcast.identifier isEqualToString:owner]) name = podcast.name;
        hotspot.toolTip = hotspot.accessibilityHelp = name;
    }];
}

/// Waits for the next moment in which the length of a broadcast reads differently.
- (void)scheduleMinute {
    [self.minute invalidate];
    self.minute = nil;
    if (!self.isWatched) return;

    var wait = HUGE_VAL;
    for (LWShelfPodcast *podcast in self.state.books) {
        if (podcast.liveSince && podcast.broadcast == LWShelfBroadcastLive) wait = MIN(wait, 60 - fmod(MAX(0, -podcast.liveSince.timeIntervalSinceNow), 60));
    }
    if (wait > 60) return;

    @weakify(self);
    self.minute = [NSTimer timerWithTimeInterval:wait + 0.1 repeats:NO block:^(NSTimer *timer) { @strongify(self); [self paintBooks]; }];
    self.minute.tolerance = 1;
    [NSRunLoop.mainRunLoop addTimer:self.minute forMode:NSRunLoopCommonModes];
}

@end
