//
//  LWShelfPlayerViewTests.m
//  The player in the shelf: its three widths, what it says, its keys and what rests whilst nobody looks.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWAirPlaySpeakerSearch.h"
#import "LWCatalogNotifications.h"
#import "LWCoverPalette.h"
#import "LWLevelControl.h"
#import "LWPillButton.h"
#import "LWPlayerBand.h"
#import "LWPlayerTint.h"
#import "LWScrollingLabel.h"
#import "LWSettingsText.h"
#import "LWShelfChaptersPage.h"
#import "LWShelfPlayerFace.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerView.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfSoundPage.h"
#import "LWShelfStage.h"
#import "LWSwitchControl.h"
#import "NSUserDefaults+Playable.h"
#import "NSUserDefaults+Playback.h"
#import "NSView+WindowDrag.h"
#import "LWPlayerAnalyzer.h"
#import "LWPlayerKey.h"
#import "LWSpectrumView.h"
#import <libproc.h>
#import <sys/resource.h>

static NSString *const kSuite = @"LWShelfPlayerViewTests";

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

/// Where a travelling text stands after some seconds.
@interface LWScrollingLabel (Way)
- (CGFloat)offsetAtElapsed:(NSTimeInterval)elapsed;
@end

/// Takes the colors of a cover that a test invents.
@interface LWShelfPlayerView (Colors)
- (void)useColors:(LWCoverColors)colors;
@end

@interface LWUserManager (PlayerFixture)
- (instancetype)initSingleton;
@end

/// Nobody is signed in, and no server is asked.
@interface LWNobody : LWUserManager
@end

@implementation LWNobody
- (BOOL)userIsAuthenticated { return NO; }
- (NSString *)userEmail { return nil; }
- (PFUser *)currentUser { return nil; }
@end

@interface LWShelfPlayerViewTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@property (nonatomic, strong) LWQuietPlayer *transport;
@property (nonatomic, strong) LWQuietBrowser *browser;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWStagePlayer *player;
@property (nonatomic, strong) LWShelfSound *sound;
@property (nonatomic, weak) LWShelfPlayerView *view;
@property (nonatomic, strong) LWChannel *podcast;
@property (nonatomic) NSTimeInterval now;
@end

@implementation LWShelfPlayerViewTests

- (void)tearDown {
    [self.stage close];
    [self.defaults removePersistentDomainForName:kSuite];
}

/// Opens a shelf with a player in it. Motions are off unless a test turns them on.
- (void)openWithSize:(CGSize)size dark:(BOOL)isDark {
    [self.stage close];
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [self.defaults removePersistentDomainForName:kSuite];
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    self.defaults.playerVolume = 0.7F;
    self.now = 1000;
    self.transport = LWQuietPlayer.new;
    self.browser = LWQuietBrowser.new;
    let browser = self.browser;
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:0.05 browserFactory:^{ return browser; }];
    self.sound = [[LWShelfSound alloc] initWithPlayer:self.transport search:search defaults:self.defaults];
    @weakify(self);
    self.player = [[LWStagePlayer alloc] initWithPlayer:self.transport clock:^{ @strongify(self); return self.now; }];
    self.stage = [[LWShelfStage alloc] initWithSize:size subscriptions:16 dark:isDark];
    self.stage.shelf.prefersNoMotion = YES;
    self.view = [[LWShelfPlayerView alloc] initWithShelf:self.stage.shelf player:self.player sound:self.sound defaults:self.defaults];
}

- (void)open { [self openWithSize:CGSizeMake(1480, 900) dark:NO]; }

- (void)listenTo:(NSString *)name {
    self.podcast = LWQuietPodcast(name);
    self.podcast.listenerCount = 214;
    [self.transport setupPlayerWithChannel:self.podcast];
    [self settle];
}

- (void)hear {
    [self listenTo:@"Freak Show"];
    [self.transport.lastStream arrive];
    [self pass:2490];
}

- (void)pass:(NSTimeInterval)seconds {
    self.now += seconds;
    [self.player carryOut];
    [self settle];
}

- (void)endBroadcast {
    LWQuietEnd(self.podcast);
    [self.transport.lastStream arrive];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidRegroupNotification object:nil];
    [self.transport.lastStream breakOff];
}

/// The books are painted in the background before anything takes its place.
- (void)settle { [self.stage wait:0.25]; }

- (void)press:(LWShelfHotspot *)button {
    [button accessibilityPerformPress];
    [self settle];
}

- (CGFloat)width { return self.view.superview ? NSWidth(self.view.frame) : 0; }

// MARK: - Coming and going

- (void)testItComesWithTheFirstPodcastAndGoesWithStop {
    [self open];
    XCTAssertEqual(self.width, 0);
    [self hear];
    XCTAssertEqual(self.width, 104);
    XCTAssertEqual(NSMaxX(self.view.frame), 1480);
    [self.view stopPlayer:nil];
    [self settle];
    XCTAssertEqual(self.width, 0);
    [self hear];
    XCTAssertEqual(self.width, 104, @"The shelf kept it");
}

- (void)testItTakesUpWhatPlaysAlready {
    [self open];
    [self hear];
    [self.player toggleLarge];
    [self settle];
    let shelf = self.stage.shelf;
    let view = [[LWShelfPlayerView alloc] initWithShelf:shelf player:self.player sound:self.sound defaults:self.defaults];
    [self settle];
    XCTAssertEqual(NSWidth(view.frame), 520);
    XCTAssertFalse(view.large.isHidden);
}

- (void)testClosingTheWindowKeepsTheSound {
    [self open];
    [self hear];
    [self.stage close];
    [self settle];
    XCTAssertEqual(self.transport.status, LWPlayerStatusPlaying);
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
}

// MARK: - Its color

/// A color as `0xRRGGBB`.
static uint32_t LWValueOf(NSColor *color) {
    return (uint32_t)lround(color.redComponent * 255) << 16 | (uint32_t)lround(color.greenComponent * 255) << 8 | (uint32_t)lround(color.blueComponent * 255);
}

- (uint32_t)ground {
    CALayer *layer = [self.view valueForKey:@"_ground"];
    return LWValueOf([NSColor colorWithCGColor:layer.backgroundColor]);
}

- (void)testItWearsWhatTheSettingsSayAtOnce {
    [self open];
    [self hear];
    let cover = self.ground;
    self.defaults.playerTintMode = LWPlayerTintModeNone;
    XCTAssertEqual(self.ground, 0xdfe4e7U);
    self.stage.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [self settle];
    XCTAssertEqual(self.ground, 0x2b3136U, @"It follows the appearance");
    self.defaults.playerTintMode = LWPlayerTintModeSystem;
    XCTAssertNotEqual(self.ground, 0x2b3136U);
    XCTAssertNotEqual(self.ground, cover);
    self.defaults.playerTintMode = LWPlayerTintModeDynamic;
    XCTAssertEqual(self.ground, cover);
}

/// Off means black or white. On means the color of the cover, as bright as it has to be to read.
- (void)testTheChoiceColorsTextAndButtonsAtOnceAndTheyStayReadable {
    [self open];
    [self hear];
    let large = self.view.large;
    for (NSNumber *ground in @[@0x1f6b73, @0x101820, @0xf5bf45, @0xf4f4f4, @0x7a7a7a, @0xd02020]) {
        let ink = LWCoverColorsContrast(ground.unsignedIntValue, 0xffffff) >= LWCoverColorsMinimumContrast ? 0xffffffU : 0x040404U;
        [self.view useColors:(LWCoverColors){ .ground = ground.unsignedIntValue, .ink = ink }];
        self.defaults.tintsPlayerDecorations = NO;
        XCTAssertEqual(LWValueOf(large.ink), ink == 0xffffff ? 0xffffffU : 0U);
        XCTAssertGreaterThanOrEqual(LWCoverColorsContrast(ground.unsignedIntValue, LWValueOf(large.ink)), LWCoverColorsMinimumContrast);
        self.defaults.tintsPlayerDecorations = YES;
        XCTAssertGreaterThanOrEqual(LWCoverColorsContrast(ground.unsignedIntValue, LWValueOf(large.ink)), LWCoverColorsMinimumContrast, @"%@", ground);
        XCTAssertEqualObjects(large.leftNote.textColor, large.ink);
        XCTAssertEqualObjects(large.stopButton.letteringColor, large.ink);
    }
    [self.view useColors:(LWCoverColors){ .ground = 0x103840, .ink = 0xffffff }];
    let colored = large.ink;
    XCTAssertGreaterThan(colored.saturationComponent, 0.3);
    self.defaults.tintsPlayerDecorations = NO;
    XCTAssertEqual(LWValueOf(large.ink), 0xffffffU);
    self.defaults.tintsPlayerDecorations = YES;
    self.defaults.playerTintMode = LWPlayerTintModeNone;
    XCTAssertLessThan(large.ink.saturationComponent, 0.3, @"Without a color there is nothing to take");
}

- (void)testTheMenuBarGetsTheColorOfTheCoverAlsoWithoutAWindow {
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

// MARK: - Three widths

- (void)testTheCoverOpensAndClosesTheLargePlayer {
    [self open];
    [self hear];
    [self press:self.view.small.cover];
    XCTAssertEqual(self.width, 520);
    XCTAssertTrue(self.view.small.isHidden);
    XCTAssertEqual(NSWidth(self.view.large.coverPlace), 452);
    [self press:self.view.large.cover];
    XCTAssertEqual(self.width, 104);
    XCTAssertTrue(self.view.large.isHidden);
}

/// The middle of a view in the window.
- (NSPoint)middleOf:(NSView *)view { return [view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMidY(view.bounds)) toView:nil]; }

/// Clicks and says whether the large player opened. It is small again afterwards.
- (BOOL)opensByClickAt:(NSPoint)point {
    [self.stage clickAt:point];
    let isLarge = self.player.state.form == LWShelfPlayerFormLarge;
    if (isLarge) [self.view togglePlayerSize:nil];
    [self settle];
    return isLarge;
}

- (void)testAClickAnywhereOnTheSmallPlayerOpensTheLargeOne {
    [self open];
    [self hear];
    let small = self.view.small;
    NSTextField *live = nil;
    for (NSTextField *text in [self.stage viewsOfClass:NSTextField.class in:small]) if (text != small.status) live = text;
    XCTAssertNotNil(live);
    for (NSView *part in @[small.cover, live, small.status, small.band]) XCTAssertTrue([self opensByClickAt:[self middleOf:part]], @"%@", part);
    // Beside the band and beside the round button.
    for (NSView *part in @[small.band, small.button]) {
        XCTAssertTrue([self opensByClickAt:[small convertPoint:NSMakePoint(8, NSMidY(part.frame)) toView:nil]], @"beside %@", part);
    }

    XCTAssertTrue(self.player.offersPause);
    XCTAssertFalse([self opensByClickAt:[self middleOf:small.button]]);
    XCTAssertFalse(self.player.offersPause, @"The button keeps its own action");
}

- (void)testTheBandOfAnEpisodeJumpsAndOpensNothing {
    [self open];
    [self hearEpisode];
    let small = self.view.small;
    XCTAssertFalse([self opensByClickAt:[self middleOf:small.band]]);
    XCTAssertEqualWithAccuracy(self.player.heardTime, 500, 3);
    XCTAssertTrue([self opensByClickAt:[self middleOf:small.status]]);
}

- (void)testTryAgainOpensNothing {
    [self open];
    [self hear];
    [self.transport.lastStream breakOff];
    [self giveUp];
    let small = self.view.small;
    XCTAssertFalse(small.retry.isHidden);
    XCTAssertFalse([self opensByClickAt:[self middleOf:small.retry]]);
}

- (void)testADragOnTheSmallPlayerMovesTheWindowAndOpensNothing {
    [self open];
    [self hear];
    let small = self.view.small;
    NSUInteger drags = 0;
    for (NSView *part in @[small.cover, small.status, small.band, small.button]) {
        [self.stage dragFrom:[self middleOf:part]];
        XCTAssertEqual(self.stage.drags.count, ++drags, @"%@", part);
        XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall, @"%@", part);
    }
    XCTAssertTrue(self.player.offersPause);

    // A hand that trembles still clicks.
    let point = [self middleOf:small.status];
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x + 2, point.y)];
    [self.stage send:NSEventTypeLeftMouseUp at:NSMakePoint(point.x + 2, point.y)];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge);
}

- (void)testTheWholeSmallPlayerLightsUpAndIsOneElement {
    [self open];
    [self hear];
    let small = self.view.small;
    let light = small.surface.layer.sublayers.firstObject;
    XCTAssertEqual(light.opacity, 0);
    XCTAssertTrue(CGRectEqualToRect(light.frame, small.bounds));
    [small.surface pointerIsOver:YES down:NO];
    let over = light.opacity;
    XCTAssertGreaterThan(over, 0);
    [small.surface pointerIsOver:YES down:YES];
    XCTAssertGreaterThan(light.opacity, over);
    [small.surface pointerIsOver:NO down:NO];
    XCTAssertEqual(light.opacity, 0);

    // It must not stay lit whilst the pointer goes away over the large player.
    [small.surface pointerIsOver:YES down:NO];
    [self.view togglePlayerSize:nil];
    [self settle];
    [self.view togglePlayerSize:nil];
    [self settle];
    XCTAssertEqual(light.opacity, 0);

    XCTAssertFalse(small.surface.isAccessibilityElement);
    XCTAssertFalse(small.surface.canBecomeKeyView);
    let label = small.cover.accessibilityLabel;
    NSUInteger named = 0;
    for (id<NSAccessibility> element in self.stage.elements) if ([element.accessibilityLabel isEqual:label]) named++;
    XCTAssertEqual(named, 1U);

    [self.stage clickAt:[self middleOf:small.status]];
    XCTAssertEqual(self.stage.window.firstResponder, self.view.large.cover);
}

- (void)testThePageForTheSoundOpensBesideThePlayer {
    [self open];
    [self hear];
    [self press:self.view.small.cover];
    [self press:self.view.large.soundButton];
    XCTAssertEqual(self.width, 1060);
    XCTAssertEqual(NSMinX(self.view.soundPage.frame), 520);
    XCTAssertEqual(NSWidth(self.view.soundPage.frame), 540);
    XCTAssertFalse(self.view.soundPage.isHidden);
    [self press:self.view.large.soundButton];
    XCTAssertEqual(self.width, 520);
    XCTAssertTrue(self.view.soundPage.isHidden);
}

- (void)testInANarrowWindowThePageTakesThePlaceOfTheCover {
    [self openWithSize:CGSizeMake(1080, 680) dark:NO];
    [self hear];
    [self press:self.view.small.cover];
    [self press:self.view.large.soundButton];
    XCTAssertEqual(self.width, 540);
    XCTAssertTrue(self.view.large.cover.isHidden);
    XCTAssertLessThan(NSMaxY(self.view.soundPage.frame), self.view.large.controlsTop + 24);
    [self.stage.window setContentSize:NSMakeSize(1480, 900)];
    [self settle];
    XCTAssertEqual(self.width, 1060, @"A wider window gives the cover its place back");
    XCTAssertFalse(self.view.large.cover.isHidden);
}

- (void)testThePageAlwaysHasItsWholeWidth {
    for (NSNumber *width in @[@1200, @1280, @1347, @1348]) {
        [self openWithSize:CGSizeMake(width.doubleValue, 800) dark:NO];
        [self hear];
        [self.view togglePlayerSoundPage:nil];
        [self settle];
        XCTAssertEqual(NSWidth(self.view.soundPage.frame), 540, @"%@", width);
        XCTAssertEqual(self.view.large.cover.isHidden, width.integerValue < 1348, @"%@", width);
    }
}

- (void)testTheCoverLeavesRoomForTheControlsInALowWindow {
    [self openWithSize:CGSizeMake(1300, 680) dark:NO];
    [self listenTo:@"Ein Podcast mit einem Namen, der bestimmt nicht in eine einzige Zeile passt"];
    [self.transport.lastStream arrive];
    [self pass:1];
    [self press:self.view.small.cover];
    [self.view.large layoutSubtreeIfNeeded];
    XCTAssertLessThanOrEqual(NSWidth(self.view.large.coverPlace), 320);
    XCTAssertLessThanOrEqual(NSMaxY(self.view.large.soundButton.frame), 680 - 14);
}

// MARK: - One thing at a time

- (void)testTheLargePlayerClosesTheSettings {
    [self open];
    [self hear];
    [self.stage.shelf togglePage:LWShelfPageSettings];
    [self settle];
    [self press:self.view.small.cover];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
    XCTAssertEqual(self.width, 520);
}

- (void)testWhateverOpensInTheShelfMakesThePlayerSmall {
    [self open];
    [self hear];
    [self press:self.view.small.cover];
    [self press:self.view.large.soundButton];
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self settle];
    XCTAssertEqual(self.width, 104);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageToday);
}

- (void)testThePageClosesAnOpenBook {
    [self open];
    [self hear];
    [self.stage.shelf toggleBook:@"p1"];
    [self.stage wait:1];
    [self press:self.view.small.cover];
    XCTAssertNotNil(self.stage.shelf.state.openBook);
    [self press:self.view.large.soundButton];
    XCTAssertNil(self.stage.shelf.state.openBook);
}

- (void)testTheWayBackToAPageMakesThePlayerSmall {
    [self open];
    [self hear];
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage.shelf openBookFromPage:@"p1"];
    [self.stage wait:1];
    [self press:self.view.small.cover];
    XCTAssertEqual(self.width, 520);
    [self.stage clickAt:self.stage.freePoint];
    [self settle];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageBrowse);
    XCTAssertEqual(self.width, 104, @"Browse needs the whole width");
}

- (void)testAPodcastThatIsGoneMakesThePlayerSmallOverItsPage {
    [self open];
    [self hear];
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage.shelf openBookFromPage:@"p1"];
    [self.stage wait:1];
    [self press:self.view.small.cover];
    XCTAssertEqual(self.width, 520);
    let example = self.stage.example;
    example.podcasts = [example.podcasts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"identifier != 'p1'"]];
    [example announceChange];
    [self settle];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageBrowse);
    XCTAssertEqual(self.width, 104, @"Browse needs the whole width");
}

- (void)testTheSoundPageAlsoClosesThePageBehindABook {
    [self open];
    [self hear];
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage.shelf openBookFromPage:@"p1"];
    [self.stage wait:1];
    [self press:self.view.small.cover];
    [self press:self.view.large.soundButton];
    XCTAssertNil(self.stage.shelf.state.openBook);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
}

// MARK: - What it says

- (void)testItTellsTheTimeAndHowManyListen {
    [self open];
    [self hear];
    XCTAssertEqualObjects(self.view.small.status.stringValue, @"41:30");
    XCTAssertEqualObjects(self.view.large.status.stringValue, @"41:30");
    XCTAssertTrue([self.view.small.button.accessibilityLabel containsString:@"Freak Show"]);
}

/// Lets the player try until it asks the listener.
- (void)giveUp {
    for (NSUInteger i = 0; i < 130; i++) {
        self.now += 1;
        [self.player carryOut];
    }
    [self settle];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundMissing);
}

- (void)testItSaysWhyNothingIsHeard {
    [self open];
    [self hear];
    [self.transport.lastStream breakOff];
    [self settle];
    let again = self.view.small.status.stringValue;
    XCTAssertFalse([again isEqualToString:@"41:30"]);
    XCTAssertTrue(self.view.small.retry.isHidden);

    [self giveUp];
    XCTAssertFalse([self.view.small.status.stringValue isEqualToString:again]);
    XCTAssertFalse(self.view.small.retry.isHidden);
    XCTAssertFalse(self.view.large.retry.isHidden);
    let before = self.transport.streams.count;
    [self press:self.view.small.retry];
    XCTAssertGreaterThan(self.transport.streams.count, before);
}

/// The lines of a label the way it breaks them.
- (NSArray<NSString *> *)linesOf:(NSTextField *)label {
    let text = [[NSTextStorage alloc] initWithString:label.stringValue attributes:@{NSFontAttributeName: label.font}];
    let manager = NSLayoutManager.new;
    let container = [[NSTextContainer alloc] initWithSize:NSMakeSize(NSWidth(label.frame), CGFLOAT_MAX)];
    container.lineFragmentPadding = 2;
    [manager addTextContainer:container];
    [text addLayoutManager:manager];
    let lines = [NSMutableArray<NSString *> new];
    [manager enumerateLineFragmentsForGlyphRange:[manager glyphRangeForTextContainer:container]
                                      usingBlock:^(NSRect rect, NSRect used, NSTextContainer *in, NSRange glyphs, BOOL *stop) {
        [lines addObject:[[text.string substringWithRange:[manager characterRangeForGlyphRange:glyphs actualGlyphRange:NULL]]
                          stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
    }];
    return lines;
}

- (void)testNoWordIsLeftAloneInTheSmallPlayer {
    [self open];
    [self hear];
    let small = self.view.small;
    for (NSString *text in @[@"Gerade kommt nichts an.", @"Die Sendung ist vorbei.", @"Nothing is coming in right now.", @"The broadcast is over."]) {
        small.status.stringValue = text;
        small.needsLayout = YES;
        [small layoutSubtreeIfNeeded];
        let lines = [self linesOf:small.status];
        XCTAssertTrue([lines.lastObject containsString:@" "], @"%@", lines);
        XCTAssertLessThanOrEqual(lines.count, 3U);
        XCTAssertEqualWithAccuracy(NSMidX(small.status.frame), 52, 0.5);
    }
}

- (void)testAfterTheEndItStaysWithADeadButton {
    [self open];
    [self hear];
    [self endBroadcast];
    [self settle];
    if (self.player.state.sound != LWShelfPlayerSoundEnded) return XCTFail(@"%ld", self.player.state.sound);
    XCTAssertEqual(self.width, 104);
    XCTAssertFalse(self.view.small.button.isEnabled);
}

// MARK: - The page

- (void)testThePageHoldsEveryOutputAndLooksForSpeakersOnlyWhilstItIsOpen {
    [self open];
    [self hear];
    XCTAssertEqual(self.browser.starts, 0);
    [self.view togglePlayerSoundPage:nil];
    [self settle];
    XCTAssertEqual(self.browser.starts, 1);
    let before = self.view.soundPage.contents.count;
    [self.browser report:@[LWQuietSpeaker(@"kitchen", @"Küche"), LWQuietSpeaker(@"study", @"Büro")]];
    [self settle];
    XCTAssertEqual(self.view.soundPage.contents.count, before + 2);

    self.stage.watched = NO;
    XCTAssertEqual(self.browser.stops, 1, @"Nobody sees the page");
    self.stage.watched = YES;
    XCTAssertEqual(self.browser.starts, 2);
    [self.view togglePlayerSoundPage:nil];
    [self settle];
    XCTAssertEqual(self.browser.stops, 2);
}

- (void)testVoiceOverReadsTheDeviceAndASpeakerBeingConnectedSpins {
    [self open];
    [self hear];
    [self.view togglePlayerSoundPage:nil];
    [self.browser report:@[LWQuietSpeaker(@"kitchen", @"Küche")]];
    [self settle];
    NSView *(^kitchen)(void) = ^NSView * {
        for (NSView *view in self.view.soundPage.contents) if ([view.accessibilityLabel containsString:@"Küche, Sonos One"]) return view;
        return nil;
    };
    XCTAssertNotNil(kitchen());
    let isSpinner = [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) { return [view isKindOfClass:NSProgressIndicator.class]; }];
    XCTAssertEqual([kitchen().subviews filteredArrayUsingPredicate:isSpinner].count, 0U);
    self.transport.connectsForever = YES;
    [self.sound toggleOutput:@"kitchen"];
    [self settle];
    [self.stage keep:@"sound-connecting"];
    XCTAssertEqual([kitchen().subviews filteredArrayUsingPredicate:isSpinner].count, 1U);
}

- (void)testAVolumeMovesUnderTheHand {
    [self open];
    [self hear];
    [self.view togglePlayerSoundPage:nil];
    [self settle];
    LWLevelControl *bar = nil;
    for (NSView *view in self.view.soundPage.contents) if ([view isKindOfClass:LWLevelControl.class]) { bar = (LWLevelControl *)view; break; }
    XCTAssertEqualWithAccuracy(bar.level, 0.7, 0.001);
    bar.change(0.3);
    [self settle];
    XCTAssertEqualWithAccuracy(self.sound.level, 0.3, 0.001);
    XCTAssertTrue([self.view.soundPage.contents containsObject:bar]);
}

- (void)testAButtonTakesTheSoundBackWhilstASpeakerPlays {
    [self open];
    [self hear];
    [self.view togglePlayerSoundPage:nil];
    [self.browser report:@[LWQuietSpeaker(@"kitchen", @"Küche")]];
    [self settle];
    LWPillButton *(^button)(void) = ^LWPillButton * {
        for (NSView *view in self.view.soundPage.contents) {
            if (!view.isHidden && [view isKindOfClass:LWPillButton.class] && [((LWPillButton *)view).title isEqualToString:NSLocalizedString(@"Only This Mac", @"")]) return (LWPillButton *)view;
        }
        return nil;
    };
    XCTAssertNil(button());
    [self.sound toggleOutput:@"kitchen"];
    [self settle];
    XCTAssertNotNil(button());
    for (NSView *view in self.view.soundPage.contents) {
        if (view == button() || view.isHidden) continue;
        XCTAssertFalse(NSIntersectsRect(NSInsetRect(button().frame, 0, -7), view.frame), @"%@ is too near", view);
    }
    [self press:button()];
    XCTAssertNil(button());
    XCTAssertEqual(self.transport.airPlayReceivers.count, 0U);
}

/// A soft edge shows that the page goes on there.
- (void)testAPageThatGoesOnShowsIt {
    [self open];
    [self hear];
    [self.view togglePlayerSoundPage:nil];
    [self settle];
    XCTAssertFalse(self.view.soundPage.goesOnBelow);

    [self openWithSize:CGSizeMake(1080, 680) dark:NO];
    [self hear];
    [self.view togglePlayerSoundPage:nil];
    [self settle];
    [self.browser report:@[LWQuietSpeaker(@"kitchen", @"Küche"), LWQuietSpeaker(@"study", @"Büro"), LWQuietSpeaker(@"bath", @"Bad")]];
    [self settle];
    let page = self.view.soundPage;
    XCTAssertTrue(page.goesOnBelow);
    XCTAssertFalse(page.goesOnAbove);
    NSView *last = nil;
    for (NSView *part in page.contents) {
        if (!part.isHidden && NSHeight(part.frame) > 0 && (!last || NSMaxY([part convertRect:part.bounds toView:nil]) < NSMaxY([last convertRect:last.bounds toView:nil]))) last = part;
    }
    [last scrollRectToVisible:NSInsetRect(last.bounds, 0, -34)];
    [self settle];
    XCTAssertFalse(page.goesOnBelow);
    XCTAssertTrue(page.goesOnAbove);
}

// MARK: - What moves by itself

/// Presses the switch on the real page of the settings.
- (void)turnTheBars {
    let settings = [[LWShelfSettings alloc] initWithDefaults:self.defaults system:LWSettingsSystem.new users:[[LWNobody alloc] initSingleton]];
    let open = [NSMutableArray<NSView *> arrayWithObject:[settings makeView]];
    while (open.count) {
        let view = open.lastObject;
        [open removeLastObject];
        [open addObjectsFromArray:view.subviews];
        if (![view isKindOfClass:LWSwitchControl.class] || ![view.accessibilityLabel isEqualToString:LWSettingsText(@"Show sound bars")]) continue;
        [view accessibilityPerformPress];
        return;
    }
    XCTFail(@"The switch is missing");
}

- (void)testTheSettingsTurnTheBarsOffAndOnWhilstItPlays {
    [self open];
    self.stage.shelf.prefersNoMotion = NO;
    [self listenTo:@"Ein Podcast mit einem Namen, der nicht in eine Zeile passt"];
    [self.transport.lastStream arrive];
    [self.view togglePlayerSize:nil];
    [self.stage wait:0.9];
    let large = self.view.large;
    XCTAssertTrue(self.view.barsMove);
    XCTAssertTrue(large.showsBars);
    XCTAssertFalse(large.analyzer.isHidden);
    let controls = large.controlsTop;
    let gap = NSMinY(large.band.frame) - NSMaxY(large.status.frame);

    [self turnTheBars];
    XCTAssertFalse(self.view.barsMove);
    XCTAssertEqual(self.player.watchers, 0, @"Nothing is measured");
    XCTAssertFalse(large.showsBars);
    XCTAssertTrue(large.analyzer.isHidden);
    XCTAssertEqual(large.controlsTop, controls);
    XCTAssertLessThanOrEqual(NSMinY(large.band.frame) - NSMaxY(large.status.frame), gap - NSHeight(large.analyzer.frame), @"They leave no gap");

    [self turnTheBars];
    XCTAssertTrue(self.view.barsMove);
    XCTAssertTrue(large.showsBars);
    XCTAssertFalse(large.analyzer.isHidden);
    XCTAssertEqual(large.controlsTop, controls);
    XCTAssertEqual(NSMinY(large.band.frame) - NSMaxY(large.status.frame), gap);
}

- (void)testTheBarsStayOffFromTheStart {
    [self open];
    self.defaults.showsSpectrumAnalyzer = NO;
    self.stage.shelf.prefersNoMotion = NO;
    [self hear];
    [self.view togglePlayerSize:nil];
    [self.stage wait:0.9];
    XCTAssertFalse(self.view.barsMove);
    XCTAssertFalse(self.view.large.showsBars);
}

- (void)testBarsAndTimeRestWhilstNobodyLooksOrNothingIsHeard {
    [self open];
    self.stage.shelf.prefersNoMotion = NO;
    [self hear];
    XCTAssertFalse(self.view.barsMove, @"The small player has none");
    XCTAssertTrue(self.view.clockRuns);
    [self.view togglePlayerSize:nil];
    [self.stage wait:0.9];
    XCTAssertTrue(self.view.barsMove);
    XCTAssertEqual(self.player.watchers, 1);

    self.stage.watched = NO;
    XCTAssertFalse(self.view.barsMove);
    XCTAssertFalse(self.view.clockRuns);
    XCTAssertEqual(self.player.watchers, 0);
    self.stage.watched = YES;
    XCTAssertTrue(self.view.barsMove);

    [self.player toggleSound];
    [self settle];
    XCTAssertFalse(self.view.barsMove);
    XCTAssertFalse(self.view.clockRuns);
}

- (void)testReducedMotionStopsTheBars {
    [self open];
    [self hear];
    [self.view togglePlayerSize:nil];
    [self settle];
    XCTAssertFalse(self.view.barsMove);
    XCTAssertTrue(self.view.clockRuns);
}

// MARK: - A long title and the listeners

/// Where the text of the title begins in its line.
- (CGFloat)placeOfTitle { return NSMinX(self.view.large.title.subviews.firstObject.frame); }

- (void)testALongTitleTravelsOnlyWhereSomebodySeesIt {
    [self open];
    self.stage.shelf.prefersNoMotion = NO;
    let name = @"Ein Podcast mit einem Namen, der bestimmt nicht in eine einzige Zeile passt";
    [self listenTo:name];
    let title = self.view.large.title;
    XCTAssertEqualObjects(title.stringValue, name);
    XCTAssertFalse(title.isTravelling, @"The small player shows none");
    [self.view togglePlayerSize:nil];
    [self.stage wait:0.9];
    XCTAssertTrue(title.isTravelling);
    XCTAssertLessThan(NSHeight(title.frame), 40, @"It is one line");
    // No display refreshes a window outside of every screen, so the way is asked for instead of watched.
    let way = NSWidth(title.subviews.firstObject.frame) - NSWidth(title.bounds);
    let time = way / 18;
    XCTAssertGreaterThan(way, 0);
    XCTAssertEqual([title offsetAtElapsed:1.9], 0);
    XCTAssertEqualWithAccuracy([title offsetAtElapsed:2 + time / 2], -way / 2, 0.01);
    XCTAssertEqualWithAccuracy([title offsetAtElapsed:3 + time], -way, 0.01);
    XCTAssertEqualWithAccuracy([title offsetAtElapsed:4 + 1.5 * time], -way / 2, 0.01);

    [self.view togglePlayerSize:nil];
    [self.stage wait:0.9];
    XCTAssertFalse(title.isTravelling);
    [self listenTo:@"Freak Show"];
    [self.view togglePlayerSize:nil];
    [self.stage wait:0.9];
    XCTAssertFalse(title.isTravelling, @"It fits");
    XCTAssertEqual(self.placeOfTitle, 0);
}

- (void)testReducedMotionCutsALongTitle {
    [self open];
    let name = @"Ein Podcast mit einem Namen, der bestimmt nicht in eine einzige Zeile passt";
    [self listenTo:name];
    [self.view togglePlayerSize:nil];
    [self settle];
    let title = self.view.large.title;
    XCTAssertFalse(title.isTravelling);
    XCTAssertEqual(self.placeOfTitle, 0);
    XCTAssertLessThanOrEqual(NSWidth(title.subviews.firstObject.frame), NSWidth(title.bounds));
    XCTAssertEqualObjects(title.toolTip, name);
}

/// A copy of the old number lies above the new one until it is gone.
- (void)testTheNumberOfListenersDissolvesUnlessNothingMayMove {
    for (NSNumber *isStill in @[@NO, @YES]) {
        [self open];
        self.stage.shelf.prefersNoMotion = isStill.boolValue;
        [self hear];
        [self.view togglePlayerSize:nil];
        [self.stage wait:0.9];
        let large = self.view.large;
        let before = large.subviews.count;
        [large refreshTime];
        XCTAssertEqual(large.subviews.count, before, @"The same number does not move");
        self.podcast.listenerCount = 215;
        [large refreshTime];
        XCTAssertTrue([large.rightNote.stringValue containsString:@"215"]);
        XCTAssertEqual(large.subviews.count, before + (isStill.boolValue ? 0 : 1));
        [self.stage wait:0.9];
        XCTAssertEqual(large.subviews.count, before);
        XCTAssertEqual(large.rightNote.alphaValue, 1);
    }
}

// MARK: - The analyzer

/// Opens the large player of a broadcast or an episode with moving bars.
- (void)openLargeWithSize:(CGSize)size episode:(BOOL)isEpisode {
    [self openWithSize:size dark:NO];
    self.stage.shelf.prefersNoMotion = NO;
    if (isEpisode) [self hearEpisode];
    else [self hear];
    [self.view togglePlayerSize:nil];
    [self.stage wait:0.9];
}

- (void)testTheAnalyzerStandsOnTheBandAndEverythingFits {
    for (NSNumber *isEpisode in @[@NO, @YES]) for (NSValue *size in @[@(NSMakeSize(1080, 680)), @(NSMakeSize(1480, 900))]) {
        [self openLargeWithSize:size.sizeValue episode:isEpisode.boolValue];
        let large = self.view.large;
        let frame = large.analyzer.frame;
        XCTAssertEqual(NSMinX(frame), 34);
        XCTAssertEqual(NSWidth(frame), 452);
        XCTAssertEqual(NSMaxY(frame), NSMidY(large.band.frame) - LWPlayerBandThickness / 2 - 4);
        XCTAssertGreaterThan(NSMinY(frame), NSMaxY(large.status.frame));
        XCTAssertGreaterThanOrEqual(large.controlsTop, CGRectGetMaxY(large.coverPlace));
        XCTAssertLessThanOrEqual(NSMaxY(large.stopButton.frame), size.sizeValue.height - 34);
        XCTAssertGreaterThanOrEqual(NSWidth(large.coverPlace), 260);
        XCTAssertEqualObjects(large.analyzer.ink, large.ink);
        XCTAssertEqual(NSWidth([[self.view valueForKey:@"_cover"] frame]), NSWidth(large.coverPlace));
    }
}

/// All buttons look the same and stand side by side below the band.
- (void)testAllButtonsStandInOneRow {
    for (NSNumber *isEpisode in @[@NO, @YES]) {
        [self openLargeWithSize:CGSizeMake(1080, 680) episode:isEpisode.boolValue];
        let large = self.view.large;
        let keys = isEpisode.boolValue ? @[large.backButton, large.button, large.aheadButton, large.stopButton, large.chaptersButton, large.soundButton]
                                       : @[large.button, large.stopButton, large.soundButton];
        var left = 34.0;
        for (LWPillButton *key in keys) {
            XCTAssertFalse(key.isHidden);
            XCTAssertTrue([key isKindOfClass:LWPlayerKey.class]);
            XCTAssertEqual(key.title.length, 0U);
            XCTAssertNotNil(key.icon);
            XCTAssertGreaterThan(key.accessibilityLabel.length, 0U);
            XCTAssertEqualObjects(key.toolTip, key.accessibilityLabel);
            XCTAssertEqualObjects(key.fillColor, large.stopButton.fillColor);
            XCTAssertEqualObjects(key.letteringColor, large.ink);
            XCTAssertEqualWithAccuracy(NSMinX(key.frame), left, 0.01);
            XCTAssertEqual(NSMinY(key.frame), NSMinY(large.stopButton.frame));
            XCTAssertEqualWithAccuracy(NSWidth(key.frame), NSWidth(large.stopButton.frame), 0.01);
            left = NSMaxX(key.frame) + 6;
        }
        XCTAssertEqualWithAccuracy(left - 6, 34 + 452, 0.01);
        XCTAssertGreaterThan(NSMinY(large.button.frame), NSMaxY(large.leftNote.frame));
    }
}

/// Another app in front changes nothing as long as the window is seen.
- (void)testTheBarsMoveBehindAnotherApp {
    [self openLargeWithSize:CGSizeMake(1480, 900) episode:NO];
    self.stage.isInBackground = YES;
    XCTAssertFalse(self.stage.isWatched);
    XCTAssertTrue(self.view.barsMove);
    self.stage.watched = NO;
    XCTAssertFalse(self.view.barsMove);
}

- (void)testTheCoverGrowsAtOnceWhereTheBarsGo {
    [self openLargeWithSize:CGSizeMake(1080, 680) episode:NO];
    CALayer *cover = [self.view valueForKey:@"_cover"];
    let before = NSWidth(cover.frame);
    self.defaults.showsSpectrumAnalyzer = NO;
    XCTAssertGreaterThan(NSWidth(cover.frame), before);
    XCTAssertEqual(NSWidth(cover.frame), NSWidth(self.view.large.coverPlace));
    self.defaults.showsSpectrumAnalyzer = YES;
    XCTAssertEqual(NSWidth(cover.frame), before);
}

- (void)testBroadcastsAndEpisodesMoveTheAnalyzerUntilTheyPause {
    for (NSNumber *isEpisode in @[@NO, @YES]) {
        [self openLargeWithSize:CGSizeMake(1480, 900) episode:isEpisode.boolValue];
        let analyzer = self.view.large.analyzer;
        XCTAssertEqual(self.player.watchers, 1);
        self.player.levels(@[@0.5, @0.5, @0.5]);
        XCTAssertEqualObjects(analyzer.row.bands, (@[@0.5, @0.5, @0.5]));
        [self.player toggleSound];
        [self settle];
        XCTAssertEqual(self.player.watchers, 0);
        XCTAssertFalse(analyzer.isHidden, @"It rests where it is");
        XCTAssertEqualObjects([NSSet setWithArray:analyzer.row.bands], [NSSet setWithObject:@0]);
    }
}

- (NSPoint)middleOfAnalyzer {
    let analyzer = self.view.large.analyzer;
    return [analyzer convertPoint:NSMakePoint(NSMidX(analyzer.bounds), NSMidY(analyzer.bounds)) toView:nil];
}

- (void)testAClickOnTheAnalyzerChangesItsStyleAndADragMovesTheWindow {
    [self openLargeWithSize:CGSizeMake(1480, 900) episode:NO];
    let analyzer = self.view.large.analyzer;
    [self.stage clickAt:self.middleOfAnalyzer];
    XCTAssertEqual(self.defaults.spectrumStyle, LWSpectrumStyleFromTheMiddle);
    XCTAssertEqual(analyzer.style, LWSpectrumStyleFromTheMiddle);

    [self.stage dragFrom:self.middleOfAnalyzer];
    XCTAssertEqual(self.stage.drags.count, 1U);
    XCTAssertEqual(analyzer.style, LWSpectrumStyleFromTheMiddle);

    [self.stage clickAt:self.middleOfAnalyzer];
    XCTAssertEqual(analyzer.style, LWSpectrumStyleFromTheFloor);
}

- (void)testTheKeyboardAndVoiceOverChangeTheStyleOfTheAnalyzer {
    [self openLargeWithSize:CGSizeMake(1480, 900) episode:YES];
    let analyzer = self.view.large.analyzer;
    XCTAssertTrue([self.stage.window makeFirstResponder:analyzer]);
    [self.stage press:@" " modifiers:0];
    XCTAssertEqual(analyzer.style, LWSpectrumStyleFromTheMiddle);
    XCTAssertTrue([analyzer accessibilityPerformPress]);
    XCTAssertEqual(analyzer.style, LWSpectrumStyleFromTheFloor);
}

- (void)testTheAnalyzerBeginsInTheStyleOfLastTime {
    [self open];
    self.defaults.spectrumStyle = LWSpectrumStyleFromTheMiddle;
    let view = [[LWShelfPlayerView alloc] initWithShelf:self.stage.shelf player:self.player sound:self.sound defaults:self.defaults];
    XCTAssertEqual(view.large.analyzer.style, LWSpectrumStyleFromTheMiddle);
}

// MARK: - Episodes

/// Plays an episode of 1,000 seconds with chapters at 0, 100, 400 and 800, heard until 250.
- (void)hearEpisode {
    let library = LWQuietLibrary.new;
    library.podcast = LWLibraryPodcast.new;
    library.podcast.name = @"CleanElectric";
    library.chapters = LWQuietChapters(@[@0, @100, @400, @800]);
    self.transport.library = library;
    let episode = LWQuietEpisode(7);
    episode.position = 250;
    [self.transport playEpisode:episode];
    [self settle];
    [self.transport.lastEpisodeStream arrive];
    [self settle];
}

- (void)testAnEpisodeSaysWhatIsHeardAndWhatIsLeft {
    [self open];
    [self hearEpisode];
    XCTAssertEqualObjects(self.view.small.status.stringValue, @"4:10");

    [self.view togglePlayerSize:nil];
    [self settle];
    let large = self.view.large;
    XCTAssertEqualObjects(large.status.stringValue, @"CleanElectric");
    XCTAssertEqualObjects(large.leftNote.stringValue, @"4:10");
    XCTAssertEqualObjects(large.middleNote.stringValue, @"Chapter 2");
    XCTAssertTrue([large.rightNote.stringValue containsString:@"13"]);
    XCTAssertFalse(large.backButton.isHidden || large.aheadButton.isHidden || large.chaptersButton.isHidden);
}

- (void)testABroadcastHasNothingToSkipOrToJumpTo {
    [self openWithSize:CGSizeMake(1480, 900) dark:NO];
    [self hear];
    [self.view togglePlayerSize:nil];
    [self settle];
    let large = self.view.large;
    XCTAssertTrue(large.backButton.isHidden && large.aheadButton.isHidden && large.chaptersButton.isHidden);
    XCTAssertFalse(large.band.canJump);
    XCTAssertEqual(large.band.heard, 1);
    XCTAssertNil([large.band hitTest:NSMakePoint(NSMidX(large.band.frame), NSMidY(large.band.frame))]);
    XCTAssertFalse(self.view.canSkip);
}

- (void)testTheBandIsDividedByChaptersAndAClickGoesThere {
    [self open];
    [self hearEpisode];
    let band = self.view.small.band;
    XCTAssertEqualObjects(band.parts, (@[@0, @0.1, @0.4, @0.8]));
    XCTAssertEqualWithAccuracy(band.heard, 0.25, 0.001);

    let place = [band convertPoint:NSMakePoint(NSMidX(band.bounds), NSHeight(band.bounds) * 0.6) toView:nil];
    for (NSNumber *type in @[@(NSEventTypeLeftMouseDown), @(NSEventTypeLeftMouseUp)]) {
        let event = [NSEvent mouseEventWithType:type.unsignedIntegerValue location:place modifierFlags:0 timestamp:0
                                   windowNumber:band.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
        if (type.unsignedIntegerValue == NSEventTypeLeftMouseDown) [band mouseDown:event];
        else [band mouseUp:event];
    }
    XCTAssertEqualWithAccuracy(self.player.heardTime, 600, 2);
    XCTAssertEqualWithAccuracy(band.heard, 0.6, 0.002);
}

- (void)testTheBandKeepsItsDragOnlyWhilstThereIsAPlaceToGoTo {
    [self open];
    let press = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSZeroPoint modifierFlags:0 timestamp:0
                               windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:1];
    XCTAssertFalse([self.view.small.band keepsDragOfPress:press], @"Without an episode it moves the window");
    [self hearEpisode];
    XCTAssertTrue([self.view.small.band keepsDragOfPress:press]);
}

- (void)testVoiceOverMovesTheBandInSteps {
    [self open];
    [self hearEpisode];
    let band = self.view.small.band;
    XCTAssertEqualObjects(band.accessibilityRole, NSAccessibilitySliderRole);
    XCTAssertTrue([band.accessibilityValueDescription containsString:@"Chapter 2"]);
    XCTAssertTrue([band accessibilityPerformIncrement]);
    XCTAssertEqual(self.player.heardTime, 280);
    XCTAssertTrue([band accessibilityPerformDecrement]);
    XCTAssertEqual(self.player.heardTime, 265);
}

- (void)testTheChaptersOpenBesideThePlayerAndGiveWayToTheSound {
    [self open];
    [self hearEpisode];
    [self.view togglePlayerChaptersPage:nil];
    [self settle];
    let page = self.view.chaptersPage;
    XCTAssertEqual(self.width, 1060);
    XCTAssertFalse(page.isHidden);
    XCTAssertEqual(page.rows.count, 4U);
    XCTAssertTrue(page.rows[0].isPast && page.rows[1].isCurrent && !page.rows[2].isPast);
    XCTAssertEqualWithAccuracy(page.rows[1].heard, 0.5, 0.001);
    XCTAssertEqual(self.browser.starts, 0U, @"nobody looks for speakers here");

    [self press:page.rows[2]];
    XCTAssertEqual(self.player.heardTime, 400);
    XCTAssertTrue(page.rows[2].isCurrent);

    [self.view togglePlayerSoundPage:nil];
    [self.stage wait:0.5];
    XCTAssertEqual(self.width, 1060);
    XCTAssertTrue(page.isHidden);
    XCTAssertFalse(self.view.soundPage.isHidden);
    XCTAssertEqual(self.browser.starts, 1U);

    [self.view togglePlayerSoundPage:nil];
    [self settle];
    XCTAssertEqual(self.width, 520);
}

- (void)testAnEpisodeHasItsStepsBesideItsTitle {
    [self open];
    [self hearEpisode];
    [self.view togglePlayerSize:nil];
    [self settle];
    [self press:self.view.large.aheadButton];
    XCTAssertEqual(self.player.heardTime, 280);
    [self press:self.view.large.backButton];
    XCTAssertEqual(self.player.heardTime, 265);
}

- (void)testTheMenuReachesThePlayerFromEverywhere {
    [self open];
    [self hear];
    for (NSMenuItem *item in LWShelfPlayerView.newMenuItem.submenu.itemArray) {
        if (item.isSeparatorItem) continue;
        XCTAssertEqual([self.stage.window supplementalTargetForAction:item.action sender:nil], self.view, @"%@", item.title);
    }
}

- (void)testVoiceOverFindsANameForEverythingThatCanBePressed {
    [self open];
    [self hear];
    [self.view togglePlayerSoundPage:nil];
    [self settle];
    [self.browser report:@[LWQuietSpeaker(@"kitchen", @"Küche")]];
    [self settle];
    let open = [NSMutableArray<NSView *> arrayWithObject:self.view];
    while (open.count) {
        let view = open.lastObject;
        [open removeLastObject];
        if (view.isHidden) continue;
        [open addObjectsFromArray:view.subviews];
        if (![view isKindOfClass:LWShelfHotspot.class]) continue;
        XCTAssertGreaterThan(view.accessibilityLabel.length, 0, @"%@", view);
        XCTAssertGreaterThanOrEqual(NSWidth(view.frame), 28);
        XCTAssertGreaterThanOrEqual(NSHeight(view.frame), 28);
    }
}

// MARK: - Load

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

/// 43 readings a second arrive four at a time, as from a stream of 44,100 samples analyzed 1,024 at a time.
/// Instructions carried out so far, in millions. Unlike time, they hardly depend on the core or on other programs.
static double usedInstructions(void) {
    struct rusage_info_v4 usage = {0};
    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&usage);
    return usage.ri_instructions / 1e6;
}

- (void)testAPlayingPlayerNeedsNextToNothing {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_MEASURES"], @"Only on request");

    [self open];
    self.stage.shelf.prefersNoMotion = NO;
    [self hear];
    let timer = [NSTimer scheduledTimerWithTimeInterval:4.0 / 43 repeats:YES block:^(NSTimer *timer) {
        self.now += 4.0 / 43;
        for (NSUInteger i = 0; i < 4 && self.player.watchers; i++) self.player.levels(speech(self.now + i / 43.0));
    }];
    let notes = NSMutableString.new;
    for (NSString *state in @[@"small", @"large", @"large, no bars", @"large, covered", @"large, paused", @"episode, large", @"episode, large, no bars", @"episode, large, paused", @"episode, small"]) {
        if ([state isEqual:@"episode, large"]) [self hearEpisode];
        if ([state isEqual:@"episode, small"]) [self.view togglePlayerSize:nil];
        if ([state isEqual:@"large"]) [self.view togglePlayerSize:nil];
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
        XCTAssertLessThan(percent, 3);
    }
    [timer invalidate];
    let file = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Shelf/player-load.txt"];
    [NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    [notes writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// MARK: - For the eye

/// Keeps the large player from the floor and from the middle, each in the middle of a sound.
- (void)keepBothStylesAs:(NSString *)name end:(NSString *)end {
    for (NSString *style in @[@"", @"-middle"]) {
        [self.stage wait:0.8];
        for (NSUInteger i = 0; i < 10; i++) {
            for (NSUInteger reading = 0; reading < 4; reading++) self.player.levels(speech(2 + (4 * i + reading) / 43.0));
            [self.stage wait:4.0 / 43];
        }
        [self.stage keep:[NSString stringWithFormat:@"player-%@%@-%@", name, style, end]];
        [self.view.large.analyzer accessibilityPerformPress];
    }
}

- (void)testPictures {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");

    for (NSArray<NSNumber *> *size in @[@[@1080, @680], @[@1480, @900]]) for (NSNumber *isDark in @[@NO, @YES]) {
        let end = [NSString stringWithFormat:@"%@-%@", size[0], isDark.boolValue ? @"dark" : @"light"];
        void (^keep)(NSString *) = ^(NSString *name) {
            [self.stage wait:0.8];
            [self.stage keep:[NSString stringWithFormat:@"player-%@-%@", name, end]];
        };
        [self openWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue) dark:isDark.boolValue];
        [self hear];
        keep(@"small");
        self.stage.shelf.prefersNoMotion = NO;
        [self.view togglePlayerSize:nil];
        if (!isDark.boolValue) for (NSUInteger i = 1; i < 5; i++) {
            [self.stage wait:0.12];
            [self.stage keep:[NSString stringWithFormat:@"player-motion%lu-%@", i, end]];
        }
        [self.stage wait:0.8];
        [self keepBothStylesAs:@"large" end:end];
        self.defaults.showsSpectrumAnalyzer = NO;
        keep(@"nobars-large");
        self.defaults.showsSpectrumAnalyzer = YES;
        [self.view togglePlayerSoundPage:nil];
        [self.stage wait:0.8];
        [self.browser report:@[LWQuietSpeaker(@"kitchen", @"Küche"), LWQuietSpeaker(@"study", @"Büro")]];
        [self.sound toggleOutput:@"kitchen"];
        keep(@"sound");
        self.browser.refusal = LWAirPlayBrowserProblemDenied;
        [self.view togglePlayerSoundPage:nil];
        [self.stage wait:0.8];

        [self.transport.lastStream breakOff];
        keep(@"reconnecting-large");
        for (NSUInteger i = 0; i < 130; i++) { self.now += 1; [self.player carryOut]; }
        keep(@"missing-large");
        [self.view togglePlayerSize:nil];
        [self.stage wait:0.8];
        keep(@"missing-small");
        [self.player toggleSound];
        [self.stage wait:0.5];
        self.now += 1;
        keep(@"connecting-small");
        [self.transport.lastStream arrive];
        [self.transport.lastStream breakOff];
        keep(@"reconnecting-small");
        [self endBroadcast];
        keep(@"ended-small");
        [self.view togglePlayerSize:nil];
        [self.stage wait:0.8];
        keep(@"ended-large");

        [self.view stopPlayer:nil];
        self.player.hasNoCover = YES;
        [self listenTo:@"Ein Podcast mit einem Namen, der nicht in eine Zeile passt"];
        [self.transport.lastStream arrive];
        [self pass:61];
        [self.view togglePlayerSize:nil];
        [self.stage wait:0.8];
        keep(@"nocover-large");
        [self.view togglePlayerSoundPage:nil];
        keep(@"denied-sound");

        [self.view stopPlayer:nil];
        self.player.hasNoCover = NO;
        [self hearEpisode];
        keep(@"episode-small");
        [self.view togglePlayerSize:nil];
        [self.stage wait:0.8];
        [self keepBothStylesAs:@"episode-large" end:end];
        [self.view togglePlayerChaptersPage:nil];
        [self.stage wait:0.8];
        keep(@"chapters");
    }
}

@end
