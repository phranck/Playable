//
//  LWPlayerHostTests.m
//  The player in the shelf and in its own window: its places, its commands and what it needs.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWAirPlaySpeakerSearch.h"
#import "LWPlayerHost.h"
#import "LWPlayerTint.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerWords.h"
#import "LWShelfStage.h"
#import "Macros.h"
#import "NSUserDefaults+Device.h"
#import "NSUserDefaults+Playable.h"
#import "NSUserDefaults+Playback.h"
#import <libproc.h>
#import <sys/resource.h>

static NSString *const kSuite = @"LWPlayerHostTests";
/// The screen of these tests, where no real one is.
static const NSRect kScreen = {{-9000, 0}, {2560, 1400}};

/// The free window as nobody sees it. It never becomes key and never comes to the front.
@interface LWQuietPlayerWindow : LWPlayerWindow
/// Whether it pretends that somebody sees it. `YES` at first.
@property (nonatomic) BOOL inSight;
@property (nonatomic) BOOL moved, pretendsToBeKey;
/// How often it was asked to come to the front.
@property (nonatomic) NSUInteger calls;
@end

@implementation LWQuietPlayerWindow
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.alphaValue = 0;
    self.ignoresMouseEvents = YES;
    _inSight = YES;
    return self;
}
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
- (BOOL)isKeyWindow { return self.pretendsToBeKey; }
- (void)makeKeyWindow {}
- (void)orderFront:(id)sender { [self orderBack:sender]; }
- (void)makeKeyAndOrderFront:(id)sender { self.calls++; [self orderBack:sender]; }
- (void)announce:(NSString *)text {}
- (BOOL)isSeen { return self.isVisible && self.inSight; }
- (BOOL)isMovedByHand { return self.moved; }
- (void)setInSight:(BOOL)inSight {
    _inSight = inSight;
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidChangeOcclusionStateNotification object:self];
}
@end

/// Brings a painted cover and counts who listens to the loudness.
@interface LWStagePlayer : LWShelfPlayer
@property (nonatomic) BOOL hasNoCover;
@property (nonatomic) NSUInteger watchers;
@property (nonatomic, copy) void (^levels)(NSArray<NSNumber *> *);
@end

@implementation LWStagePlayer

- (void)loadCoverDrawnAt:(CGFloat)edge completion:(void (^)(id))completion {
    if (self.hasNoCover) return;
    let image = [NSImage imageWithSize:NSMakeSize(600, 600) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        [[NSColor colorWithSRGBRed:0.12 green:0.42 blue:0.45 alpha:1] setFill];
        NSRectFill(rect);
        [[NSColor colorWithSRGBRed:0.96 green:0.75 blue:0.27 alpha:1] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(rect, 120, 120)] fill];
        return YES;
    }];
    completion((__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil]);
}

- (id)watchLevels:(void (^)(NSArray<NSNumber *> *))handler {
    self.watchers++;
    self.levels = handler;
    return @"levels";
}

- (void)stopWatchingLevels:(id)token { self.watchers--; }

@end

@interface LWDevice ()
- (void)tickAt:(CFTimeInterval)time;
@end

@interface LWPlayerHostTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@property (nonatomic, strong) LWQuietPlayer *transport;
@property (nonatomic, strong) LWQuietBrowser *browser;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWStagePlayer *player;
@property (nonatomic, strong) LWShelfSound *sound;
@property (nonatomic, strong) LWPlayerHost *host;
@property (nonatomic, readonly) LWQuietPlayerWindow *free;
@property (nonatomic) NSTimeInterval now;
/// The address of the chat of every broadcast, at first `nil`.
@property (nonatomic, copy, nullable) NSString *chat;
@end

@implementation LWPlayerHostTests

- (void)setUp {
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [self.defaults removePersistentDomainForName:kSuite];
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    self.defaults.playerVolume = 0.7F;
}

- (void)tearDown {
    self.host = nil;
    [self.stage close];
    [self.defaults removePersistentDomainForName:kSuite];
}

/// Opens a shelf with a player in it. Motions are off unless a test turns them on.
- (void)open {
    [self.stage close];
    self.now = 1000;
    self.transport = LWQuietPlayer.new;
    self.browser = LWQuietBrowser.new;
    let browser = self.browser;
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:0.05 browserFactory:^{ return browser; }];
    self.sound = [[LWShelfSound alloc] initWithPlayer:self.transport search:search defaults:self.defaults];
    @weakify(self);
    self.player = [[LWStagePlayer alloc] initWithPlayer:self.transport clock:^{ @strongify(self); return self.now; }];
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:16 dark:NO];
    self.stage.shelf.prefersNoMotion = YES;
    [self makeHost];
}

- (void)makeHost {
    self.host = [[LWPlayerHost alloc] initWithPlayer:self.player sound:self.sound defaults:self.defaults];
    self.host.makesWindow = ^LWPlayerWindow *{ return [LWQuietPlayerWindow new]; };
    self.host.screens = ^{ return @[@(kScreen)]; };
    [self.host enterShelf:self.stage.shelf];
}

- (LWQuietPlayerWindow *)free { return (LWQuietPlayerWindow *)self.host.window; }

- (void)hear { [self hear:NSUUID.UUID.UUIDString]; }

/// Plays a broadcast. The same one again would pause.
/// A book over the player holds the play key down, which stays so where something plays.
- (void)testABookOverThePlayerSinksThePlayKey {
    [self open];
    [self hear:@"Freak Show"];
    let key = self.host.device.playKey;
    let shade = ^{ return ((CALayer *)[key valueForKey:@"shade"]).opacity; };
    self.stage.shelf.willPlay(YES);
    self.stage.shelf.willPlay(NO);
    XCTAssertEqual(shade(), 1, @"It plays");
    [self.transport pause];
    XCTAssertEqual(shade(), 0);
    self.stage.shelf.willPlay(YES);
    XCTAssertEqual(shade(), 1);
    XCTAssertFalse(key.latched);
    self.stage.shelf.willPlay(NO);
    XCTAssertEqual(shade(), 0);
}

- (void)hear:(NSString *)name {
    let podcast = LWQuietPodcast(name);
    LWQuietChat(podcast, self.chat);
    podcast.listenerCount = 214;
    [self.transport setupPlayerWithChannel:podcast];
    [self.transport.lastStream arrive];
    self.now += 2490;
    [self.player carryOut];
    [self settle];
}

- (void)hearEpisode {
    [self.transport playEpisode:LWQuietEpisode(1)];
    [self.transport.lastEpisodeStream arrive];
    [self settle];
}

/// The books are painted in the background before anything takes its place.
- (void)settle { [self.stage wait:0.25]; }

/// Changes the place of the player and waits for the end of the way.
- (void)takeOut {
    [self.host togglePlayerPlace:nil];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return !self.host.isGliding; }]);
    [self settle];
}

- (void)toggleSize {
    [self.player toggleLarge];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return !self.host.isGliding; }]);
    [self settle];
}

/// The upper left corner of the plate on the screen.
- (NSPoint)corner {
    let device = self.host.device;
    let plate = device.plate;
    let seen = [device.window convertRectToScreen:[device convertRect:NSMakeRect(CGRectGetMinX(plate), NSHeight(device.bounds) - CGRectGetMaxY(plate), plate.size.width, plate.size.height) toView:nil]];
    return NSMakePoint(NSMinX(seen), NSMaxY(seen));
}

// MARK: - In the shelf

- (void)testItComesWithTheFirstPodcastAndGoesWithStop {
    [self open];
    XCTAssertFalse(self.host.isShown);
    XCTAssertTrue(self.host.device.isHidden);
    for (NSUInteger round = 0; round < 2; round++) {
        [self hear];
        XCTAssertFalse(self.host.device.isHidden);
        XCTAssertEqual(CGRectGetMaxX(self.host.device.plate), 1480 - LWSlotGap);
        XCTAssertEqual(self.host.device.plate.size.width, LWSmallWidth);
        [self.host stopPlayer:nil];
        [self settle];
        XCTAssertTrue(self.host.device.isHidden);
    }
}

- (void)testItTakesUpWhatPlaysAlready {
    [self open];
    [self hear];
    [self toggleSize];
    [self makeHost];
    [self settle];
    XCTAssertEqual(self.host.device.plate.size.width, LWLargeWidth);
    XCTAssertTrue(self.host.device.large);
}

- (void)testClosingTheShelfKeepsTheSound {
    [self open];
    [self hear];
    [self.stage close];
    [self settle];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
}

- (void)testTheMenuBarGetsTheColorOfTheCoverAlsoWithoutAWindow {
    let standard = NSUserDefaults.standardUserDefaults;
    let isTinted = standard.tintsMenuBarPlayer;
    [self addTeardownBlock:^{ standard.tintsMenuBarPlayer = isTinted; }];
    standard.tintsMenuBarPlayer = YES;
    // Another test may have left its podcast.
    [LWPlayerTint.sharedTint takeColor:nil];
    [self open];
    [self.stage.window orderOut:nil];
    [self hear];
    XCTAssertNotNil(LWPlayerTint.sharedTint.color);
    [self.player stop];
    [self settle];
    XCTAssertNil(LWPlayerTint.sharedTint.color);
}

- (void)testTheLargePlayerClosesTheSettings {
    [self open];
    [self hear];
    [self.stage.shelf togglePage:LWShelfPageSettings];
    [self settle];
    [self toggleSize];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
    XCTAssertTrue(self.host.device.large);
}

- (void)testWhateverOpensInTheShelfMakesThePlayerSmall {
    [self open];
    [self hear];
    [self.host togglePlayerSpeakers:nil];
    [self settle];
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self settle];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
    XCTAssertEqual(self.host.device.plate.size.width, LWSmallWidth);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageToday);
}

- (void)testTheSpeakersCloseAnOpenBookAndThePageBehindIt {
    [self open];
    [self hear];
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage.shelf openBookFromPage:@"p1"];
    [self.stage wait:1];
    [self toggleSize];
    XCTAssertNotNil(self.stage.shelf.state.openBook);
    [self.host togglePlayerSpeakers:nil];
    [self settle];
    XCTAssertNil(self.stage.shelf.state.openBook);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
}

- (void)testAPodcastThatIsGoneMakesThePlayerSmallOverItsPage {
    [self open];
    [self hear];
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage.shelf openBookFromPage:@"p1"];
    [self.stage wait:1];
    [self toggleSize];
    let example = self.stage.example;
    example.podcasts = [example.podcasts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"identifier != 'p1'"]];
    [example announceChange];
    [self settle];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageBrowse);
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall, @"Browse needs the whole width");
}

- (void)testItLooksForSpeakersOnlyWhilstTheyCanBeSeen {
    [self open];
    [self hear];
    XCTAssertEqual(self.browser.starts, 0);
    [self.host togglePlayerSpeakers:nil];
    [self settle];
    XCTAssertEqual(self.browser.starts, 1);
    self.stage.watched = NO;
    XCTAssertEqual(self.browser.stops, 1);
    self.stage.watched = YES;
    XCTAssertEqual(self.browser.starts, 2);
    [self.host togglePlayerSize:nil];
    [self settle];
    XCTAssertEqual(self.browser.stops, 2);
}

- (void)testTheDisplaysRestWhilstNobodyLooks {
    [self open];
    [self hear];
    [self toggleSize];
    XCTAssertTrue(self.host.device.awake);
    XCTAssertEqual(self.player.watchers, 1);
    self.stage.watched = NO;
    XCTAssertFalse(self.host.device.awake);
    XCTAssertEqual(self.player.watchers, 0);
    self.stage.watched = YES;
    XCTAssertEqual(self.player.watchers, 1);
}

- (void)testItSaysWhyNothingIsHeard {
    [self open];
    [self hear];
    let before = self.stage.announcements.count;
    [self.transport.lastStream breakOff];
    [self settle];
    XCTAssertEqual(self.stage.announcements.count, before + 1);
    XCTAssertEqualObjects(self.stage.announcements.lastObject, [LWShelfPlayerWords messageOfPlayer:self.player]);
}

- (void)testARefusedSpeakerIsAnnouncedOnce {
    [self open];
    [self hear];
    [self.host togglePlayerSpeakers:nil];
    [self.browser report:@[LWQuietSpeaker(@"kitchen", @"Kitchen")]];
    self.transport.refusal = [NSError errorWithDomain:LWAirPlayOutputErrorDomain code:LWAirPlayOutputErrorPairingRefused userInfo:nil];
    let before = self.stage.announcements.count;
    for (NSUInteger time = 1; time < 3; time++) {
        [self.sound toggleOutput:@"kitchen"];
        self.sound.level = 0.3F;
        [self settle];
        XCTAssertEqual(self.stage.announcements.count, before + time, @"Once for every try");
        XCTAssertEqualObjects(self.stage.announcements.lastObject, self.sound.note);
    }
}

// MARK: - Outside of the shelf

- (void)testItLeavesTheShelfAndComesBackAtTheSamePlace {
    [self open];
    [self hear];
    [self toggleSize];
    let inside = self.corner;
    [self takeOut];
    XCTAssertTrue(self.host.isReleased);
    XCTAssertTrue(self.defaults.playerIsReleased);
    XCTAssertEqual(self.host.device.window, self.free);
    XCTAssertTrue(self.free.isVisible);
    XCTAssertEqual(NSWidth(self.free.frame), LWLargeWidth + 2 * LWFreeRim);
    XCTAssertEqual(NSHeight(self.free.frame), LWLargeHeight + 2 * LWFreeRim);
    XCTAssertTrue(NSContainsRect(kScreen, self.free.frame));
    XCTAssertFalse(self.host.isOpen, @"The shelf has no level to close there");
    XCTAssertFalse([self.stage.elements containsObject:(id)self.host.slot]);

    [self takeOut];
    XCTAssertFalse(self.host.isReleased);
    XCTAssertFalse(self.defaults.playerIsReleased);
    XCTAssertFalse(self.free.isVisible);
    XCTAssertEqual(self.host.device.window, self.stage.window);
    XCTAssertEqual(self.corner.x, inside.x);
    XCTAssertEqual(self.corner.y, inside.y);
}

- (void)testItGoesOnWithoutTheShelf {
    [self open];
    [self hear];
    [self takeOut];
    [self.stage.window orderOut:nil];
    [self settle];
    XCTAssertTrue(self.free.isVisible);
    XCTAssertTrue(self.host.device.awake);
    __block NSUInteger shown = 0;
    self.host.showsShelf = ^{ shown++; [self.stage.window orderBack:nil]; };
    [self takeOut];
    XCTAssertEqual(shown, 1U);
    XCTAssertEqual(self.host.device.window, self.stage.window);
}

- (void)testItRestsWhilstNobodySeesItsWindow {
    [self open];
    [self hear];
    [self toggleSize];
    [self takeOut];
    self.stage.watched = NO;
    XCTAssertTrue(self.host.device.awake);
    self.free.inSight = NO;
    XCTAssertFalse(self.host.device.awake);
    XCTAssertEqual(self.player.watchers, 0);
}

- (void)testItIsAlwaysLargeOutsideOfTheShelf {
    [self open];
    [self hear];
    [self takeOut];
    XCTAssertTrue(self.host.device.large);
    XCTAssertEqual(self.host.device.plate.size.width, LWLargeWidth);
    XCTAssertEqual(self.host.device.plate.size.height, LWLargeHeight);
    XCTAssertEqual(NSWidth(self.free.frame), LWLargeWidth + 2 * LWFreeRim);
    self.free.pretendsToBeKey = YES;
    [self.host togglePlayerSize:nil];
    [self toggleSize];
    XCTAssertFalse([self.host closeOneLevel]);
    XCTAssertTrue(self.host.device.large);
    XCTAssertTrue(CGRectIsNull([self.host.device areaOfPart:LWDevicePartCover]), @"The cover has nothing to change there");

    [self.host stopPlayer:nil];
    [self hear];
    XCTAssertTrue(self.host.device.large, @"The next podcast as well");
    [self takeOut];
    XCTAssertTrue(self.host.device.large);
    [self toggleSize];
    XCTAssertEqual(self.host.device.plate.size.width, LWSmallWidth, @"In the shelf it can be small again");
}

- (void)testItLeavesTheShelfWithoutItsSpeakers {
    [self open];
    [self hear];
    [self.host togglePlayerSpeakers:nil];
    [self settle];
    XCTAssertEqual(self.browser.starts, 1);
    [self takeOut];
    XCTAssertFalse(self.player.state.showsSpeakers);
    XCTAssertEqual(self.host.device.plate.size.width, LWLargeWidth);
    XCTAssertEqual(self.browser.stops, 1);
}

- (void)testAReleasedPlayerIsLargeAtTheNextStart {
    self.defaults.playerIsReleased = YES;
    [self open];
    [self hear];
    XCTAssertTrue(self.host.device.large);
    XCTAssertEqual(NSWidth(self.free.frame), LWLargeWidth + 2 * LWFreeRim);
}

- (void)testItsUpperLeftCornerStaysWhilstTheSpeakersOpenAndClose {
    [self open];
    [self hear];
    [self takeOut];
    let before = self.corner;
    for (NSUInteger round = 0; round < 2; round++) {
        [self.player toggleSpeakers];
        XCTAssertTrue([self.stage waitFor:^BOOL{ return !self.host.isGliding; }]);
        [self settle];
        XCTAssertEqual(self.corner.x, before.x);
        XCTAssertEqual(self.corner.y, before.y);
    }
}

- (void)testTheEdgeOfTheScreenPushesItOnlyWhilstTheSpeakersAreOpen {
    [self open];
    [self hear];
    [self toggleSize];
    self.defaults.playerPlace = @(NSMakePoint(NSMaxX(kScreen) - 600, 1000));
    [self takeOut];
    let before = self.corner;
    XCTAssertEqual(before.x, NSMaxX(kScreen) - 600);
    [self.host togglePlayerSpeakers:nil];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return !self.host.isGliding; }]);
    XCTAssertEqual(NSMaxX(self.free.frame), NSMaxX(kScreen));
    self.free.pretendsToBeKey = YES;
    [self.host togglePlayerSpeakers:nil];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return !self.host.isGliding; }]);
    XCTAssertEqual(self.corner.x, before.x);
}

- (void)testItRemembersOnlyWhereAHandPutIt {
    [self open];
    [self hear];
    [self takeOut];
    XCTAssertNil(self.defaults.playerPlace);
    [self.free setFrameOrigin:NSMakePoint(-8000, 300)];
    XCTAssertNil(self.defaults.playerPlace, @"The system moved it");
    self.free.moved = YES;
    [self.free setFrameOrigin:NSMakePoint(-8100, 320)];
    let place = self.corner;
    XCTAssertTrue(NSEqualPoints(self.defaults.playerPlace.pointValue, place));

    // The next start of the app.
    [self.free orderOut:nil];
    [self makeHost];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.free.isVisible; }]);
    XCTAssertTrue(NSEqualPoints(self.corner, place));
    XCTAssertEqual(self.free.calls, 0U, @"It takes the keyboard from nobody");
}

- (void)testAPlaceOnAMissingDisplayMovesToTheMainOne {
    let size = CGSizeMake(508, 690);
    NSArray<NSValue *> *one = @[@(NSMakeRect(0, 0, 1440, 900))], *two = [one arrayByAddingObject:@(NSMakeRect(1440, 0, 1920, 1080))];
    let there = NSMakePoint(2000, 1000);
    XCTAssertTrue(NSEqualPoints([LWPlayerHost seenCorner:there size:size onScreens:two], there));
    XCTAssertTrue(NSEqualPoints([LWPlayerHost seenCorner:there size:size onScreens:one], NSMakePoint(932, 900)));
    let partly = NSMakePoint(1300, 500);
    XCTAssertTrue(NSEqualPoints([LWPlayerHost seenCorner:partly size:size onScreens:one], partly));
}

- (void)testStopTakesTheWindowAwayAndTheNextPodcastBringsItBack {
    [self open];
    [self hear];
    [self takeOut];
    let calls = self.free.calls;
    [self.host stopPlayer:nil];
    [self settle];
    XCTAssertFalse(self.free.isVisible);
    XCTAssertFalse(self.host.device.awake);
    [self hear];
    XCTAssertTrue(self.free.isVisible);
    XCTAssertTrue(self.host.isReleased);
    XCTAssertEqual(self.free.calls, calls);
}

- (void)testTheShelfDoesNotTouchAReleasedPlayer {
    [self open];
    [self hear];
    [self toggleSize];
    [self takeOut];
    [self.stage.shelf togglePage:LWShelfPageSettings];
    [self settle];
    XCTAssertTrue(self.host.device.large);
    [self.host togglePlayerSpeakers:nil];
    [self settle];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageSettings);
}

- (void)testTheShortcutBringsItsWindowForward {
    [self open];
    [self hear];
    [self takeOut];
    let calls = self.free.calls;
    [self.host togglePlayerSize:nil];
    XCTAssertEqual(self.free.calls, calls + 1);
    let size = [self itemFor:@selector(togglePlayerSize:)];
    XCTAssertTrue([self.host validateMenuItem:size]);
    self.free.pretendsToBeKey = YES;
    XCTAssertFalse([self.host validateMenuItem:size], @"There it has nothing to do");
}

- (void)testTheShortcutForTheSpeakersClosesOnlyWhatIsInFront {
    [self open];
    [self hear];
    [self takeOut];
    let calls = self.free.calls;
    [self.host togglePlayerSpeakers:nil];
    XCTAssertEqual(self.free.calls, calls + 1, @"The next key has to reach them");
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge);
    XCTAssertTrue(self.player.state.showsSpeakers);
    [self.host togglePlayerSpeakers:nil];
    XCTAssertEqual(self.free.calls, calls + 2, @"Behind other windows it only comes forward");
    XCTAssertTrue(self.player.state.showsSpeakers);
    self.free.pretendsToBeKey = YES;
    [self.host togglePlayerSpeakers:nil];
    XCTAssertEqual(self.free.calls, calls + 2);
    XCTAssertFalse(self.player.state.showsSpeakers);
}

- (void)testTheShortcutForTheSpeakersShowsAClosedShelf {
    [self open];
    [self hear];
    __block NSUInteger shown = 0;
    self.host.showsShelf = ^{ shown++; self.stage.watched = YES; };
    self.stage.watched = NO;
    [self.host togglePlayerSpeakers:nil];
    XCTAssertEqual(shown, 1U);
    XCTAssertTrue(self.player.state.showsSpeakers, @"Closed speakers open along with it");
    self.stage.watched = NO;
    [self.host togglePlayerSpeakers:nil];
    XCTAssertEqual(shown, 2U);
    XCTAssertTrue(self.player.state.showsSpeakers, @"Open ones stay");
    [self.host togglePlayerSpeakers:nil];
    XCTAssertEqual(shown, 2U);
    XCTAssertFalse(self.player.state.showsSpeakers);
}

- (void)testItStaysInFrontWhereTheListenerWantsIt {
    [self open];
    [self hear];
    [self takeOut];
    XCTAssertEqual(self.free.level, NSNormalWindowLevel);
    [self.host togglePlayerInFront:nil];
    XCTAssertEqual(self.free.level, NSFloatingWindowLevel);
    XCTAssertTrue(self.defaults.playerStaysInFront);
    [self.host togglePlayerInFront:nil];
    XCTAssertEqual(self.free.level, NSNormalWindowLevel);
}

- (void)testASecondPressOnTheWayIsIgnored {
    [self open];
    [self hear];
    self.stage.shelf.prefersNoMotion = NO;
    [self.host togglePlayerPlace:nil];
    XCTAssertTrue(self.host.isGliding);
    [self.host togglePlayerPlace:nil];
    XCTAssertTrue(self.host.isReleased);
    XCTAssertTrue([self.stage waitFor:^BOOL{ return !self.host.isGliding; }]);
    XCTAssertTrue(self.host.isReleased);
}

- (void)testANewShelfOnTheWayBackGetsThePlayer {
    [self open];
    [self hear];
    [self takeOut];
    self.stage.shelf.prefersNoMotion = NO;
    [self.host togglePlayerPlace:nil];
    [self.host enterShelf:self.stage.shelf];
    [self settle];
    XCTAssertFalse(self.host.isReleased);
    XCTAssertEqual(self.host.device.superview, self.host.slot);
    XCTAssertEqual(self.host.device.window, self.stage.window);
}

// MARK: - The menu

- (NSMenuItem *)itemFor:(SEL)action {
    for (NSMenuItem *item in self.host.newMenuItem.submenu.itemArray) if (item.action == action) return item;
    return nil;
}

- (void)testTheMenuReachesThePlayerAndSaysHowItStands {
    [self open];
    for (NSMenuItem *item in self.host.newMenuItem.submenu.itemArray) {
        if (item.isSeparatorItem) continue;
        XCTAssertEqual(item.target, self.host, @"%@", item.title);
        XCTAssertEqual([self.host validateMenuItem:item], item.action == @selector(togglePlayerInFront:), @"%@", item.title);
    }
    [self hear];
    let place = [self itemFor:@selector(togglePlayerPlace:)];
    XCTAssertTrue([self.host validateMenuItem:place]);
    XCTAssertEqual(place.state, NSControlStateValueOff);
    [self takeOut];
    [self.host validateMenuItem:place];
    XCTAssertEqual(place.state, NSControlStateValueOn);
    XCTAssertFalse([self.host validateMenuItem:[self itemFor:@selector(togglePlayerChapters:)]]);
    XCTAssertFalse([self.host validateMenuItem:[self itemFor:@selector(skipPlayerBack:)]]);
    let sound = [self itemFor:@selector(togglePlayerSound:)];
    XCTAssertTrue([self.host validateMenuItem:sound]);
    XCTAssertEqualObjects(sound.title, NSLocalizedString(@"Pause", @""));
}

// MARK: - Load

/// Beats like a display where the only one is asleep and gives no beat. The device decides as usual whether it needs any.
- (NSTimer *)clockWithoutDisplay {
    if (!CGDisplayIsAsleep(CGMainDisplayID())) return nil;
    __block NSTimer *beats;
    // Looks only four times a second whether there is anything to beat for, so a resting player is measured as such.
    let timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        let isNeeded = [self.host.device valueForKey:@"clock"] != nil;
        if (isNeeded == beats.isValid) return;
        [beats invalidate];
        if (!isNeeded) return;
        beats = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *beat) {
            if (timer.isValid && [self.host.device valueForKey:@"clock"]) [self.host.device tickAt:CACurrentMediaTime()];
            else [beat invalidate];
        }];
        [NSRunLoop.mainRunLoop addTimer:beats forMode:NSRunLoopCommonModes];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    return timer;
}

/// Processor seconds this process has used so far, on all threads.
static double usedSeconds(void) {
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

/// Processor seconds the calling thread has used so far.
static double usedThreadSeconds(void) {
    return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) / 1e9;
}

/// Something like speech: loud below, quiet above and never still. 64 bands, as from the stream.
static NSArray<NSNumber *> *speech(double time) {
    let bands = [NSMutableArray<NSNumber *> new];
    for (NSUInteger i = 0; i < 64; i++) {
        let shape = 0.85 - 0.009 * i + 0.12 * sin(i * 0.55 + time * 3);
        [bands addObject:@(MAX(0, MIN(1, shape * (0.7 + 0.3 * sin(time * 9 + i * 0.2)) + 0.14 * (drand48() - 0.5))))];
    }
    return bands;
}

/// Instructions carried out so far, in millions. Unlike time, they hardly depend on the core or on other programs.
static double usedInstructions(void) {
    struct rusage_info_v4 usage = {0};
    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&usage);
    return usage.ri_instructions / 1e6;
}

/// 43 readings a second arrive four at a time, as from a stream of 44,100 samples analyzed 1,024 at a time.
- (void)testAPlayingPlayerNeedsNextToNothing {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_MEASURES"], @"Only on request");

    [self open];
    self.stage.shelf.prefersNoMotion = NO;
    [self hear];
    let timer = [NSTimer scheduledTimerWithTimeInterval:4.0 / 43 repeats:YES block:^(NSTimer *timer) {
        self.now += 4.0 / 43;
        for (NSUInteger i = 0; i < 4 && self.player.watchers; i++) self.player.levels(speech(self.now + i / 43.0));
    }];
    let clock = [self clockWithoutDisplay];
    let notes = NSMutableString.new;
    for (NSString *state in @[@"small", @"large", @"large, no bars", @"large, covered", @"large, paused", @"episode, large", @"episode, large, no bars", @"episode, large, paused", @"episode, small", @"free, large", @"free, large, covered"]) {
        if ([state isEqual:@"episode, large"]) [self hearEpisode];
        if ([state isEqual:@"episode, small"]) [self.host togglePlayerSize:nil];
        if ([state isEqual:@"large"]) [self.host togglePlayerSize:nil];
        if ([state isEqual:@"free, large"]) {
            [self.player toggleSound];
            [self.transport.lastEpisodeStream arrive];
            [self.host togglePlayerSize:nil];
            [self takeOut];
        }
        self.free.inSight = ![state hasSuffix:@"covered"];
        self.stage.watched = ![state hasSuffix:@"covered"];
        self.defaults.showsSpectrumAnalyzer = ![state hasSuffix:@"no bars"];
        if ([state hasSuffix:@"paused"]) [self.player toggleSound];
        [self.stage wait:2];
        // Processor time, and the best of several runs: other programs only ever make a run look worse.
        var percent = DBL_MAX, main = DBL_MAX, instructions = DBL_MAX;
        for (NSUInteger run = 0; run < 4; run++) {
            let used = usedSeconds(), usedMain = usedThreadSeconds(), done = usedInstructions();
            let start = CACurrentMediaTime();
            [self.stage wait:6];
            percent = MIN(percent, 100 * (usedSeconds() - used) / (CACurrentMediaTime() - start));
            main = MIN(main, 1000 * (usedThreadSeconds() - usedMain) / (CACurrentMediaTime() - start));
            instructions = MIN(instructions, (usedInstructions() - done) / (CACurrentMediaTime() - start));
        }
        [notes appendFormat:@"player %@: %.2f %%, main thread %.1f ms, %.0f million instructions a second\n", state, percent, main, instructions];
        // The share of the time also depends on the core and on other programs, the instructions do not.
        XCTAssertLessThan(instructions, 120, @"%@", state);
    }
    [timer invalidate];
    [clock invalidate];
    let file = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Shelf/player-load.txt"];
    [NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    [notes writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// MARK: - For the eye

/// Lets the bars stand in the middle of a sound.
- (void)speak {
    [self.stage wait:0.8];
    for (NSUInteger i = 0; i < 10 && self.player.watchers; i++) {
        for (NSUInteger reading = 0; reading < 4; reading++) self.player.levels(speech(2 + (4 * i + reading) / 43.0));
        [self.stage wait:4.0 / 43];
    }
}

- (void)color:(LWPhosphor)color {
    let name = color == LWPhosphorAmber ? @"Amber" : color == LWPhosphorWhite ? NSLocalizedString(@"White", @"") : NSLocalizedString(@"Blue", @"");
    for (LWControl *control in self.host.device.controls) if ([control.accessibilityLabel isEqual:name]) [control accessibilityPerformPress];
}

/// `TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWPlayerHostTests/testPictures`
- (void)testPictures {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");

    let names = @[@"Küche", @"Büro", @"Wohnzimmer", @"Schlafzimmer", @"Bad", @"Flur", @"Werkstatt", @"Terrasse", @"Gästezimmer", @"Keller", @"Dachboden", @"Garage"];
    [self open];
    self.stage.shelf.prefersNoMotion = NO;
    self.chat = @"https://chat.example.com/room";
    let library = [LWQuietLibrary new];
    library.chapters = LWQuietChapters(@[@0, @60, @150, @240, @330, @420, @510, @600, @700, @800]);
    library.podcast = LWLibraryPodcast.new;
    library.podcast.name = @"CRE: Technik, Kultur";
    self.transport.library = library;
    let clock = [self clockWithoutDisplay];
    for (NSString *place in @[@"shelf", @"free"]) {
        let isFree = [place isEqual:@"free"];
        void (^keep)(NSString *) = ^(NSString *name) {
            [self speak];
            [LWShelfStage keepPicture:[LWShelfStage pictureOfWindow:isFree ? self.free : self.stage.window] named:[NSString stringWithFormat:@"device-%@-%@", place, name]];
        };
        for (NSString *mode in @[@"broadcast", @"episode"]) {
            if ([mode isEqual:@"broadcast"]) [self hear:isFree ? @"Freak Show" : @"Logbuch:Netzpolitik"];
            else [self hearEpisode];
            if (isFree && !self.host.isReleased) {
                [self takeOut];
                // Nobody sees it so far away from every screen.
                XCTAssertLessThan(NSMaxX(self.free.frame), -4000);
                self.free.alphaValue = 1;
                self.free.pretendsToBeKey = YES;
            }
            if (!isFree) {
                keep([mode stringByAppendingString:@"-small"]);
                [self toggleSize];
            }
            keep([mode stringByAppendingString:@"-large"]);
            if ([mode isEqual:@"episode"]) {
                [self.host togglePlayerChapters:nil];
                keep(@"episode-chapters");
                [self.host togglePlayerChapters:nil];
                self.defaults.spectrumStyle = LWSpectrumStyleFromTheMiddle;
                [self color:LWPhosphorAmber];
                keep(@"episode-middle-amber");
                self.defaults.spectrumStyle = LWSpectrumStyleFromTheFloor;
                [self color:LWPhosphorWhite];
                keep(@"episode-white");
                [self color:LWPhosphorBlue];
            }
            [self.host togglePlayerSpeakers:nil];
            for (NSNumber *count in @[@1, @4, @12]) {
                let speakers = [NSMutableArray<LWAirPlayReceiver *> new];
                for (NSUInteger i = 0; i < count.unsignedIntegerValue; i++) [speakers addObject:LWQuietSpeaker(names[i], names[i])];
                [self.browser report:speakers];
                [self settle];
                if (!self.sound.reachesSpeakers) [self.sound toggleOutput:names[0]];
                keep([NSString stringWithFormat:@"%@-speakers-%@", mode, count]);
            }
            [self.host togglePlayerSpeakers:nil];
            if ([mode isEqual:@"broadcast"]) {
                [self.player toggleMute];
                keep(@"broadcast-muted");
                [self.player toggleMute];
                [self.transport.lastStream breakOff];
                keep(@"broadcast-reconnecting");
            }
            if (!isFree) [self toggleSize];
        }
        [self.host stopPlayer:nil];
        [self settle];
    }
    [clock invalidate];
}

/// The smallest window of the shelf, with the speakers closed and open. `TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWPlayerHostTests/testPicturesOfTheSmallestShelf`
- (void)testPicturesOfTheSmallestShelf {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");

    [self open];
    [self.stage.window setContentSize:NSMakeSize(1080, 680)];
    self.stage.shelf.prefersNoMotion = NO;
    self.chat = @"https://chat.example.com/room";
    let clock = [self clockWithoutDisplay];
    [self hear:@"Logbuch:Netzpolitik"];
    void (^keep)(NSString *) = ^(NSString *name) {
        [self speak];
        [LWShelfStage keepPicture:[LWShelfStage pictureOfWindow:self.stage.window] named:[@"smallest-shelf-" stringByAppendingString:name]];
    };
    keep(@"small");
    [self toggleSize];
    keep(@"large");
    [self.host togglePlayerSpeakers:nil];
    let speakers = [NSMutableArray<LWAirPlayReceiver *> new];
    for (NSString *name in @[@"Küche", @"Büro", @"Wohnzimmer", @"Schlafzimmer", @"Bad", @"Flur", @"Werkstatt"]) [speakers addObject:LWQuietSpeaker(name, name)];
    [self.browser report:speakers];
    [self settle];
    [self.sound toggleOutput:@"Küche"];
    keep(@"speakers");
    [clock invalidate];
}

@end
