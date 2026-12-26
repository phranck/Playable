//
//  LWShelfAccessTests.m
//  The shelf for whoever uses no pointer: the order of everything, the focus and what VoiceOver says.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWLiveCard.h"
#import "LWPodcastRow.h"
#import "LWPodcastTile.h"
#import "LWSearchSheet.h"
#import "LWShelfHeading.h"
#import "LWShelfPlayerFixture.h"
#import "LWPlayerHost.h"
#import "LWShelfScrollView.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfStage.h"
#import "LWSpineView.h"
#import "LWAirPlaySpeakerSearch.h"
#import "LWSettingsView.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "XCTestCase+Playable.h"

static NSString *Key(unichar key) { return [NSString stringWithCharacters:&key length:1]; }

@interface LWShelfAccessTests : XCTestCase
@property (nonatomic) LWShelfStage *stage;
@property (nonatomic) LWShelfPlayer *player;
@property (nonatomic) LWPlayerHost *host;
@property (nonatomic) LWQuietPlayer *transport;
@property (nonatomic) NSTimeInterval now;
@property (nonatomic, readonly) NSView *owner;
@end

@implementation LWShelfAccessTests

- (void)setUp {
    self.continueAfterFailure = NO;
    let example = [LWShelfExample exampleWithSubscriptions:6 others:8];
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:NO];
    self.stage.shelf.prefersNoMotion = YES;
    let settings = [[LWShelfSettings alloc] initWithDefaults:[[NSUserDefaults alloc] initWithSuiteName:self.className] system:LWSettingsSystem.new users:LWUserManager.sharedManager];
    [self.stage.shelf setContentProvider:^NSView *{ return [settings makeView]; } forPage:LWShelfPageSettings];
}

- (void)tearDown {
    [self.stage close];
    self.host = nil;
    self.stage = nil;
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:self.className];
}

- (void)listen {
    self.transport = LWQuietPlayer.new;
    self.now = 100;
    @weakify(self);
    self.player = [[LWShelfPlayer alloc] initWithPlayer:self.transport clock:^{ @strongify(self); return self.now; }];
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return LWQuietBrowser.new; }];
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    let sound = [[LWShelfSound alloc] initWithPlayer:self.transport search:search defaults:defaults];
    self.host = [[LWPlayerHost alloc] initWithPlayer:self.player sound:sound defaults:defaults];
    [self.host enterShelf:self.stage.shelf];
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [self.stage wait:0.25];
}

/// Who has the focus. The editor of a field counts as its field.
- (NSView *)owner {
    let owner = self.stage.window.firstResponder;
    if ([owner isKindOfClass:NSTextView.class] && ((NSTextView *)owner).isFieldEditor) return (NSView *)((NSTextView *)owner).delegate;
    return [owner isKindOfClass:NSView.class] ? (NSView *)owner : nil;
}

- (void)press:(NSString *)key { [self.stage press:key modifiers:0]; }
- (void)back { [self.stage press:@"\x19" modifiers:NSEventModifierFlagShift]; }

- (void)open:(LWShelfPage)page {
    [self.stage.shelf togglePage:page];
    [self.stage wait:0.3];
}

- (void)openBook:(NSString *)identifier {
    [self.stage.shelf toggleBook:identifier];
    [self.stage wait:0.4];
}

/// Whoever gets the focus with the tabulator key until it comes around.
- (NSArray<NSView *> *)wayOfTheTabulator {
    let way = [NSMutableArray<NSView *> new];
    [self.stage.window makeFirstResponder:self.stage.shelf];
    for (NSUInteger i = 0; i < 200; i++) {
        [self press:@"\t"];
        let owner = self.owner;
        if (!owner || owner == way.firstObject) break;
        // The story takes the key once for each of its links, and the device once for each of its controls.
        let isNextLink = owner == way.lastObject && ([owner isKindOfClass:NSTextView.class] || [owner isKindOfClass:LWDevice.class]);
        if (!isNextLink) [way addObject:owner];
    }
    return way;
}

/// Names tell in a failure what is wrong, and with the class they are unique enough.
- (NSString *)namesOf:(NSArray<NSView *> *)views {
    let names = [NSMutableArray<NSString *> new];
    for (NSView *view in views) [names addObject:[NSString stringWithFormat:@"%@ %@", view.class, view.accessibilityLabel]];
    return [names componentsJoinedByString:@" | "];
}

/// Every element of VoiceOver that takes the focus, in its order.
- (NSArray<NSView *> *)viewsOfVoiceOver {
    let views = [NSMutableArray<NSView *> new];
    for (id element in self.stage.elements) {
        let view = [element isKindOfClass:NSCell.class] ? ((NSCell *)element).controlView : element;
        if ([view isKindOfClass:NSView.class] && ((NSView *)view).canBecomeKeyView) [views addObject:view];
    }
    return views;
}

// MARK: - The order

- (void)testTheTabulatorReachesEverythingInTheOrderOfVoiceOver {
    [self listen];
    for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse), @(LWShelfPageSearch), @(LWShelfPageSettings)]) {
        [self open:page.integerValue];
        let way = [self wayOfTheTabulator];
        XCTAssertGreaterThan(way.count, 8U, @"%@", page);
        // Rows further down come only whilst the way leads to them.
        let isEndless = page.integerValue == LWShelfPageAllPodcasts || page.integerValue == LWShelfPageBrowse;
        if (!isEndless) XCTAssertEqualObjects([self namesOf:way], [self namesOf:self.viewsOfVoiceOver], @"%@", page);
        for (NSView *view in [self.stage viewsOfClass:LWShelfHotspot.class in:self.stage.shelf]) {
            let isReached = !view.canBecomeKeyView || [way containsObject:view];
            XCTAssertTrue(isReached, @"%@ on %@", view.accessibilityLabel, page);
        }
    }
}

- (void)testTheTabulatorReachesEverySettingInTheOrderOfVoiceOver {
    [self open:LWShelfPageSettings];
    LWSettingsView *settings = [self.stage viewsOfClass:LWSettingsView.class in:self.stage.shelf].firstObject;
    XCTAssertGreaterThan(settings.spines.count, 1U);
    for (NSUInteger i = 0; i < settings.spines.count; i++) {
        [settings openSectionAtIndex:i];
        [self.stage wait:0.1];
        let way = [self namesOf:self.wayOfTheTabulator], order = [self namesOf:self.viewsOfVoiceOver];
        XCTAssertEqualObjects(way, order, @"section %lu", i);
    }
}

- (void)testTheWayBackIsTheSame {
    [self open:LWShelfPageToday];
    let way = [self wayOfTheTabulator];
    [self.stage.window makeFirstResponder:way.firstObject];
    for (NSView *view in way.reverseObjectEnumerator) {
        [self back];
        XCTAssertEqual(self.owner, view);
    }
}

- (void)testEverythingGoesFromLeftToRight {
    [self listen];
    [self openBook:@"p1"];
    let elements = self.stage.elements;
    let book = self.stage.booksOutside.firstObject;
    let front = [elements indexOfObject:(id)book.heading];
    let before = [elements indexOfObject:(id)[self.stage spineOf:@"p0"].spine], after = [elements indexOfObject:(id)[self.stage spineOf:@"p2"].spine];
    XCTAssertNotEqual(front, NSNotFound);
    XCTAssertLessThan(before, front);
    XCTAssertLessThan(front, after);
    XCTAssertGreaterThan([elements indexOfObject:(id)self.host.slot], after);
}

- (void)testInASheetTheOrderGoesFromTopToBottom {
    [self open:LWShelfPageBrowse];
    [self scrollBy:2400];
    let rows = [self.stage.elements filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id element, NSDictionary *bindings) {
        return [element isKindOfClass:NSView.class] && [((NSView *)element).superview isKindOfClass:LWPodcastRow.class] && [element class] == LWShelfHotspot.class;
    }]];
    XCTAssertGreaterThan(rows.count, 4U);
    var last = -HUGE_VAL;
    for (NSView *row in rows) {
        let top = NSMinY(row.superview.frame);
        XCTAssertGreaterThan(top, last);
        last = top;
    }
}

- (void)scrollBy:(CGFloat)way {
    LWShelfScrollView *scroll = [self.stage viewsOfClass:LWShelfScrollView.class in:self.stage.shelf].firstObject;
    for (CGFloat top = 0; top < way; top += 200) [scroll.contentView scrollToPoint:NSMakePoint(0, MIN(top, NSHeight(scroll.documentView.frame) - NSHeight(scroll.contentView.bounds)))];
}

- (void)testTheTabulatorLeavesATextField {
    [self open:LWShelfPageSearch];
    [self.stage press:@"a" modifiers:0];
    [self.stage wait:0.2];
    LWSearchSheet *sheet = (LWSearchSheet *)self.stage.sheet;
    XCTAssertEqual(self.owner, sheet.field);
    [self press:@"\t"];
    let first = [self.stage viewsOfClass:LWShelfHotspot.class in:sheet].firstObject;
    XCTAssertEqual(self.owner, first, @"%@ instead of %@", self.owner.accessibilityLabel, first.accessibilityLabel);
    [self back];
    XCTAssertEqual(self.owner, sheet.field);
}

- (void)testWhatTheTabulatorReachesComesIntoView {
    [self open:LWShelfPageBrowse];
    let rows = [self.stage viewsOfClass:LWPodcastRow.class in:self.stage.sheet];
    [self.stage.window makeFirstResponder:((LWPodcastRow *)rows.firstObject).hotspot];
    for (NSUInteger i = 0; i < 20; i++) {
        [self press:@"\t"];
        let owner = self.owner;
        XCTAssertEqual(NSHeight(owner.visibleRect), NSHeight(owner.bounds), @"%lu %@", i, owner.accessibilityLabel);
    }
}

// MARK: - The keys of the pages

- (void)testReturnTakesAPodcastIntoTheShelfWhilstBrowsing {
    self.stage.example.obeys = YES;
    [self open:LWShelfPageBrowse];
    [self press:Key(NSDownArrowFunctionKey)];
    LWPodcastRow *row = (LWPodcastRow *)self.owner.superview;
    XCTAssertTrue([row isKindOfClass:LWPodcastRow.class]);
    while (row.podcast.isSubscribed) {
        [self press:Key(NSDownArrowFunctionKey)];
        row = (LWPodcastRow *)self.owner.superview;
    }
    let identifier = row.podcast.identifier;
    [self press:@"\r"];
    XCTAssertEqualObjects(self.stage.example.requests, @[[@"subscribe " stringByAppendingString:identifier]]);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageBrowse);

    [self press:@"\r"];
    XCTAssertEqual(self.stage.example.requests.count, 1U, @"Return never cancels a subscription");
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, identifier);
}

- (void)testArrowsAndReturnInToday {
    [self open:LWShelfPageToday];
    let cards = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet];
    for (LWLiveCard *card in cards) {
        [self press:Key(NSDownArrowFunctionKey)];
        XCTAssertEqual(self.owner, card.hotspot);
    }
    [self press:Key(NSUpArrowFunctionKey)];
    LWLiveCard *card = cards[cards.count - 2];
    XCTAssertEqual(self.owner, card.hotspot);
    [self press:@"\r"];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, [@"listen " stringByAppendingString:card.podcast.identifier]);
}

- (void)testArrowsAndReturnInAllPodcasts {
    [self open:LWShelfPageAllPodcasts];
    let tiles = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet];
    [self press:Key(NSDownArrowFunctionKey)];
    XCTAssertEqual(self.owner, ((LWPodcastTile *)tiles[0]).hotspot);
    [self press:Key(NSRightArrowFunctionKey)];
    [self press:Key(NSRightArrowFunctionKey)];
    [self press:Key(NSLeftArrowFunctionKey)];
    LWPodcastTile *tile = tiles[1];
    XCTAssertEqual(self.owner, tile.hotspot);
    [self press:@"\r"];
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, tile.podcast.identifier);
}

/// The editor of the field asks with the command, whatever event the app is at.
- (void)testTheArrowDownLeadsFromTheSearchToTheFirstHit {
    [self open:LWShelfPageSearch];
    [self.stage press:@"a" modifiers:0];
    [self.stage wait:0.2];
    LWSearchSheet *sheet = (LWSearchSheet *)self.stage.sheet;
    XCTAssertEqual(self.owner, sheet.field);
    [self.stage.window.firstResponder doCommandBySelector:@selector(moveDown:)];
    XCTAssertEqual(self.owner, [self.stage viewsOfClass:LWShelfHotspot.class in:sheet].firstObject);
}

- (void)testTheArrowUpLeadsBackIntoTheSearch {
    [self open:LWShelfPageSearch];
    [self.stage press:@"a" modifiers:0];
    [self.stage wait:0.2];
    LWSearchSheet *sheet = (LWSearchSheet *)self.stage.sheet;
    [self press:@"\t"];
    [self press:Key(NSUpArrowFunctionKey)];
    XCTAssertEqual(self.owner, sheet.field);
}

// MARK: - The focus

- (void)testTheFrameComesWithTheKeyboardAndGoesWithTheMouse {
    let spine = [self.stage spineOf:@"p1"].spine;
    [self.stage.window makeFirstResponder:spine];
    XCTAssertEqual(spine.layer.borderWidth, 0);
    // An arrow with nowhere to go still tells that the keyboard is in use.
    [self press:Key(NSUpArrowFunctionKey)];
    XCTAssertEqual(self.owner, spine);
    XCTAssertGreaterThan(spine.layer.borderWidth, 0);

    [self.stage.window sendEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(-50, -50) modifierFlags:0 timestamp:0
                                                windowNumber:self.stage.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
    XCTAssertEqual(spine.layer.borderWidth, 0);
}

- (void)testTheFocusGoesToTheHeadingAndBackToTheSpine {
    let shelf = self.stage.shelf;
    [self open:LWShelfPageToday];
    XCTAssertEqualObjects(self.owner.accessibilityRole, @"AXHeading");
    XCTAssertTrue([self.owner isDescendantOf:self.stage.sheet]);
    [self open:LWShelfPageToday];
    XCTAssertEqual(self.owner, shelf.spines.firstObject);

    [self openBook:@"p1"];
    XCTAssertEqual(self.owner, self.stage.booksOutside.firstObject.heading);
    [self openBook:@"p1"];
    XCTAssertEqual(self.owner, [self.stage spineOf:@"p1"].spine);
}

- (void)testStoppingThePlayerHandsItsFocusToTheShelf {
    let shelf = self.stage.shelf;
    NSDictionary<NSString *, dispatch_block_t> *scenes = @{
        @"nothing": ^{}, @"today": ^{ [self open:LWShelfPageToday]; }, @"book": ^{ [self openBook:@"p1"]; }
    };
    for (NSString *scene in scenes) for (NSNumber *isLarge in @[@NO, @YES]) {
        [self listen];
        scenes[scene]();
        if (isLarge.boolValue) [self.host togglePlayerSize:nil];
        [self.stage wait:0.3];
        [self.stage.window makeFirstResponder:self.host.device];
        XCTAssertEqual(self.owner, self.host.device);
        [self.host stopPlayer:nil];
        [self.stage wait:0.3];

        XCTAssertFalse(self.host.isShown);
        XCTAssertTrue(self.host.device.isHidden);
        let open = shelf.openSpineIndex;
        NSView *expected = shelf.spines[open == NSNotFound ? 0 : open];
        if ([scene isEqualToString:@"today"]) XCTAssertEqualObjects(self.owner.accessibilityRole, @"AXHeading");
        else XCTAssertEqual(self.owner, expected, @"%@ %@", scene, isLarge);
        XCTAssertFalse(self.owner.isHiddenOrHasHiddenAncestor);
        [shelf close];
        [self.stage wait:0.3];
    }
}

// MARK: - Contrast

/// Whether every spine on screen has a line around it.
- (NSArray<NSNumber *> *)edges {
    let edges = [NSMutableArray<NSNumber *> new];
    for (NSView *view in self.stage.shelf.spines) {
        __block var width = view.superview.layer.borderWidth;
        for (CALayer *layer in view.superview.layer.sublayers) if (layer != view.layer) width = MAX(width, layer.borderWidth);
        [edges addObject:@(width)];
    }
    return edges;
}

- (void)testMoreContrastDrawsALineBetweenAllSpinesAndFillsTheText {
    [self increaseContrast:NO];
    [self open:LWShelfPageSettings];
    XCTAssertEqualObjects([NSSet setWithArray:self.edges], [NSSet setWithObject:@0]);
    XCTAssertLessThan([NSColor.shelfSecondaryTextColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace].alphaComponent, 0.7);
    let picture = [self.stage spineOf:@"p1"].picture;

    [self increaseContrast:YES];
    [self.stage wait:0.4];
    XCTAssertEqualObjects([NSSet setWithArray:self.edges], [NSSet setWithObject:@1]);
    XCTAssertEqual([NSColor.shelfSecondaryTextColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace].alphaComponent, 1);
    // The spine is painted in the background, which takes as long as the Mac needs.
    XCTAssertTrue([self.stage waitFor:^BOOL{ return [self.stage spineOf:@"p1"].picture != picture; }], @"The note on the spine gets stronger");
    LWSettingsView *settings = [self.stage viewsOfClass:LWSettingsView.class in:self.stage.shelf].firstObject;
    for (LWShelfHotspot *spine in settings.spines) XCTAssertEqual([[spine.superview.layer.sublayers valueForKeyPath:@"@max.borderWidth"] doubleValue], 1);
    if (NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"]) [self.stage keep:@"contrast-settings-1480-light"];
}

/// Here the shelf begins with more contrast instead of getting it later.
- (void)testMoreContrastInTheDark {
    [self.stage close];
    [self increaseContrast:YES];
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:[LWShelfExample exampleWithSubscriptions:6 others:8] dark:YES];
    self.stage.shelf.prefersNoMotion = YES;
    [self open:LWShelfPageToday];
    [self.stage wait:0.4];
    XCTAssertEqualObjects([NSSet setWithArray:self.edges], [NSSet setWithObject:@1]);
    if (NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"]) [self.stage keep:@"contrast-today-1480-dark"];
}

// MARK: - VoiceOver

- (void)checkNamesOn:(NSString *)place {
    for (id<NSAccessibility> element in self.stage.elements) {
        if ([@[NSAccessibilityStaticTextRole, NSAccessibilityScrollBarRole, NSAccessibilityValueIndicatorRole] containsObject:element.accessibilityRole]) continue;
        if ([element.accessibilityParent isKindOfClass:NSScroller.class]) continue;
        let name = element.accessibilityLabel.length ? element.accessibilityLabel : element.accessibilityTitle;
        XCTAssertGreaterThan(name.length, 0U, @"%@ %@ on %@", element, element.accessibilityRole, place);
    }
}

- (void)testEveryElementHasAName {
    [self listen];
    for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse), @(LWShelfPageSearch), @(LWShelfPageSettings)]) {
        [self open:page.integerValue];
        [self checkNamesOn:page.description];
    }
    LWSettingsView *settings = [self.stage viewsOfClass:LWSettingsView.class in:self.stage.shelf].firstObject;
    XCTAssertNotNil(settings);
    for (NSUInteger i = 0; i < settings.spines.count; i++) {
        [settings openSectionAtIndex:i];
        [self.stage wait:0.1];
        [self checkNamesOn:[NSString stringWithFormat:@"section %lu", i]];
    }
    [self openBook:@"p1"];
    [self checkNamesOn:@"a book"];
}

- (void)testASpineTellsEverythingAboutItsPodcast {
    let podcast = self.stage.example.podcasts[1];
    podcast.pinned = YES;
    [self.stage.example announceChange];
    [self.stage wait:0.3];
    let spine = [self.stage spineOf:@"p1"];
    let label = [NSString stringWithFormat:NSLocalizedString(@"Live for %@", nil), @""];
    XCTAssertTrue([spine.spine.accessibilityLabel hasPrefix:[@"Chaosradio, " stringByAppendingString:label]], @"%@", spine.spine.accessibilityLabel);
    XCTAssertTrue([spine.spine.accessibilityLabel hasSuffix:NSLocalizedString(@"In Shelf", nil)]);
    XCTAssertEqualObjects(spine.spine.accessibilityRole, NSAccessibilityButtonRole);
    XCTAssertFalse(spine.spine.isAccessibilityExpanded);
    let listen = [NSString stringWithFormat:NSLocalizedString(@"Listen to %@ live", nil), @"Chaosradio"];
    XCTAssertEqualObjects(spine.listen.accessibilityLabel, listen);
}

- (void)testAPodcastThatGoesLiveIsAnnouncedOnce {
    XCTAssertEqualObjects(self.stage.announcements, @[], @"What is on air at the start is no news");
    let podcast = self.stage.example.podcasts[4];
    podcast.broadcast = LWShelfBroadcastLive;
    podcast.liveSince = NSDate.date;
    [self.stage.example announceChange];
    [self.stage.example announceChange];
    [self.stage wait:0.2];
    let text = [NSString stringWithFormat:NSLocalizedString(@"%@ is live now.", nil), podcast.name];
    XCTAssertEqualObjects(self.stage.announcements, @[text]);

    // Others go live all the time.
    self.stage.example.podcasts.lastObject.broadcast = LWShelfBroadcastLive;
    [self.stage.example announceChange];
    XCTAssertEqual(self.stage.announcements.count, 1U);
}

- (void)testSeveralPodcastsThatGoLiveTogetherAreAnnouncedInOneSentence {
    for (NSNumber *index in @[@4, @5]) {
        self.stage.example.podcasts[index.unsignedIntegerValue].broadcast = LWShelfBroadcastLive;
        self.stage.example.podcasts[index.unsignedIntegerValue].liveSince = NSDate.date;
    }
    [self.stage.example announceChange];
    [self.stage wait:0.2];
    XCTAssertEqual(self.stage.announcements.count, 1U, @"%@", self.stage.announcements);
    for (NSNumber *index in @[@4, @5]) XCTAssertTrue([self.stage.announcements.lastObject containsString:self.stage.example.podcasts[index.unsignedIntegerValue].name]);
    let end = [NSString stringWithFormat:NSLocalizedString(@"%@ are live now.", nil), @""];
    XCTAssertTrue([self.stage.announcements.lastObject hasSuffix:end], @"%@", self.stage.announcements);
    let german = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:@"de" ofType:@"lproj"]];
    XCTAssertEqualObjects([german localizedStringForKey:@"%@ are live now." value:nil table:nil], @"%@ sind jetzt live.");
}

- (void)testAServerThatComesBackAnnouncesNobody {
    self.stage.example.supply = LWShelfSupplyUnreachable;
    [self.stage.example announceChange];
    self.stage.example.supply = LWShelfSupplyReady;
    [self.stage.example announceChange];
    [self.stage wait:0.2];
    XCTAssertEqualObjects(self.stage.announcements, @[]);
}

- (void)testAFailureOfThePlayerIsAnnounced {
    [self listen];
    [self.transport.lastStream arrive];
    [self.stage wait:0.1];
    XCTAssertEqualObjects(self.stage.announcements, @[]);
    [self.transport.lastStream breakOff];
    [self.stage wait:0.1];
    XCTAssertEqualObjects(self.stage.announcements, @[NSLocalizedString(@"Reconnecting", nil)]);
    for (NSUInteger i = 0; i < 130; i++) {
        self.now += 1;
        [self.player carryOut];
    }
    [self.stage wait:0.1];
    XCTAssertEqualObjects(self.stage.announcements, (@[NSLocalizedString(@"Reconnecting", nil), NSLocalizedString(@"Nothing is coming in right now.", nil)]));
}

@end
