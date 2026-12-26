//
//  LWDeviceTests.m
//  The player's device: which keys it has, what they do, and its speakers.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import XCTest;
#import "LWAirPlaySpeakerSearch.h"
#import "LWConstants.h"
#import "LWDevice.h"
#import "LWPlayerSlot.h"
#import "LWShelfLayout.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerWords.h"
#import "LWSpeakers.h"
#import "Macros.h"
#import "NSUserDefaults+Device.h"
#import "NSUserDefaults+Playback.h"
#import "XCTestCase+Playable.h"

static NSString *const kSuite = @"LWDeviceTests";

/// A player whose chapters a test brings and takes away.
@interface LWChapterPlayer : LWShelfPlayer
@property (nonatomic, copy, nullable) NSArray<LWEpisodeChapter *> *staged;
@end

@implementation LWChapterPlayer
- (NSArray<LWEpisodeChapter *> *)chapters { return self.staged ?: @[]; }
@end

/// How many layers move without an end, apart from those in a hidden part. A part without opacity still moves.
static NSUInteger LWEndless(CALayer *layer) {
    if (layer.hidden) return 0;
    NSUInteger count = 0;
    for (NSString *key in layer.animationKeys) count += [layer animationForKey:key].repeatCount == HUGE_VALF;
    for (CALayer *part in layer.sublayers) count += LWEndless(part);
    return count;
}

@interface LWDeviceTests : XCTestCase
@property (nonatomic, strong) LWQuietPlayer *transport;
@property (nonatomic, strong) LWQuietBrowser *browser;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWChapterPlayer *player;
@property (nonatomic, strong) LWShelfSound *sound;
@property (nonatomic, strong) LWDevice *device;
@end

@implementation LWDeviceTests

- (void)setUp {
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [self.defaults removePersistentDomainForName:kSuite];
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    self.transport = LWQuietPlayer.new;
    self.browser = LWQuietBrowser.new;
    self.player = [[LWChapterPlayer alloc] initWithPlayer:self.transport clock:^{ return 1000.0; }];
    let browser = self.browser;
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:0.05 browserFactory:^{ return browser; }];
    self.sound = [[LWShelfSound alloc] initWithPlayer:self.transport search:search defaults:self.defaults];
    self.device = [self newDevice];
}

- (void)tearDown {
    self.device = nil;
    [self.defaults removePersistentDomainForName:kSuite];
}

- (LWDevice *)newDevice {
    let device = [[LWDevice alloc] initWithPlayer:self.player sound:self.sound defaults:self.defaults];
    [device setFrameSize:NSMakeSize(1000, 700)];
    @weakify(device);
    self.player.didChange = ^{ @strongify(device); [device refresh:NO]; };
    self.sound.didChange = ^{ @strongify(device); [device showSound]; };
    return device;
}

/// Plays a broadcast with this address for its chat.
- (LWChannel *)broadcast:(NSString *)chat {
    // The same one again would pause.
    let podcast = LWQuietPodcast(NSUUID.UUID.UUIDString);
    LWQuietChat(podcast, chat);
    [self.transport setupPlayerWithChannel:podcast];
    [self.transport.lastStream arrive];
    return podcast;
}

- (void)playEpisode:(int64_t)number {
    [self.transport playEpisode:LWQuietEpisode(number)];
    [self.transport.lastEpisodeStream arrive];
}

/// The control VoiceOver finds under a name, or `nil`.
- (__kindof LWControl *)controlNamed:(NSString *)name {
    for (LWControl *control in self.device.controls) if ([control.accessibilityLabel isEqualToString:name]) return control;
    return nil;
}

- (LWKey *)chat { return [self controlNamed:NSLocalizedString(@"Open the chat of the broadcast", @"")]; }
- (LWKey *)chapters {
    for (LWControl *control in self.device.controls) {
        if ([control isKindOfClass:LWKey.class] && [control.accessibilityLabel isEqualToString:LWShelfPlayerWords.chaptersPage]) return (LWKey *)control;
    }
    return nil;
}
- (LWKey *)airPlay {
    for (LWControl *control in self.device.controls) {
        if ([control isKindOfClass:LWKey.class] && [control.accessibilityLabel isEqualToString:@"AirPlay"]) return (LWKey *)control;
    }
    return nil;
}

/// Where every key stands, apart from the two that come and go.
- (NSDictionary<NSString *, NSValue *> *)places {
    let places = [NSMutableDictionary<NSString *, NSValue *> new];
    for (LWControl *control in self.device.controls) {
        if ([control isKindOfClass:LWKey.class] && control != self.chat && control != self.chapters) places[control.accessibilityLabel] = @(control.area);
    }
    return places;
}

- (void)press:(NSString *)characters {
    [self.device keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil
                                        characters:characters charactersIgnoringModifiers:characters isARepeat:NO keyCode:0]];
}

/// Moves the focus with the tabulator from the first control until it is on another one.
- (void)focus:(LWControl *)control {
    [self press:@"\x1B"];
    for (NSUInteger step = 0; step < 40 && self.device.accessibilityFocusedUIElement != control; step++) [self press:@"\t"];
    XCTAssertEqual(self.device.accessibilityFocusedUIElement, control);
}

// MARK: - Keys that come and go

- (void)testChatIsThereOnlyWithAnAddressThatOpens {
    [self broadcast:nil];
    XCTAssertNil(self.chat);
    for (NSString *address in @[@"", @"none", @"javascript:alert(1)"]) {
        [self broadcast:address];
        XCTAssertNil(self.chat, @"%@", address);
    }
    [self broadcast:@"https://chat.example.com/room"];
    __block NSURL *opened;
    self.device.opens = ^(NSURL *address) { opened = address; };
    XCTAssertNotNil(self.chat);
    [self.chat accessibilityPerformPress];
    XCTAssertEqualObjects(opened.absoluteString, @"https://chat.example.com/room");
    XCTAssertNil(self.chat.lamp);
}

- (void)testChatComesAndGoesDuringTheBroadcast {
    let podcast = [self broadcast:nil];
    let places = self.places;
    LWQuietChat(podcast, @"https://chat.example.com/room");
    [self.device refresh:NO];
    XCTAssertNotNil(self.chat);
    XCTAssertEqualObjects(self.places, places, @"No other key moves");
    LWQuietChat(podcast, @"");
    [self.device refresh:NO];
    XCTAssertNil(self.chat);
    XCTAssertEqualObjects(self.places, places);
}

- (void)testChaptersAreThereOnlyWithChapters {
    [self playEpisode:1];
    XCTAssertNil(self.chapters);
    let places = self.places;
    // They load late.
    self.player.staged = LWQuietChapters(@[@0, @100, @200]);
    [self.device refresh:NO];
    XCTAssertNotNil(self.chapters.lamp);
    XCTAssertEqualObjects(self.places, places, @"No other key moves");
    self.player.staged = nil;
    [self.device refresh:NO];
    XCTAssertNil(self.chapters);
}

- (void)testAHiddenKeyTakesNoClick {
    let podcast = [self broadcast:@"https://chat.example.com/room"];
    self.device.opens = ^(NSURL *address) { XCTFail(@"There is no chat any more"); };
    let area = self.chat.area;
    LWQuietChat(podcast, nil);
    [self.device refresh:NO];
    [self clickAt:CGPointMake(CGRectGetMidX(area), CGRectGetMidY(area))];
}

- (void)testTheCoverHandsItsFocusToTheKeyThatPutsThePlayerBack {
    [self focus:[self.device valueForKey:@"cover"]];
    self.device.released = YES;
    XCTAssertEqual(self.device.accessibilityFocusedUIElement, self.device.shelfButton);
}

- (void)testAKeyThatGoesHandsItsFocusToItsNeighbor {
    self.player.staged = LWQuietChapters(@[@0, @100]);
    [self playEpisode:1];
    [self focus:self.chapters];
    self.player.staged = nil;
    [self.device refresh:NO];
    XCTAssertEqual(self.device.accessibilityFocusedUIElement, self.airPlay);

    let podcast = [self broadcast:@"https://chat.example.com/room"];
    XCTAssertNotNil(self.chat);
    [self focus:self.chat];
    LWQuietChat(podcast, nil);
    [self.device refresh:NO];
    XCTAssertEqual(self.device.accessibilityFocusedUIElement, self.airPlay);
}

- (void)testTheBarsReturnWhenAnOpenListLosesItsChapters {
    self.player.staged = LWQuietChapters(@[@0, @100, @200]);
    [self playEpisode:1];
    [self.chapters accessibilityPerformPress];
    let list = [self.device.controls filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"accessibilityRole == %@", NSAccessibilityListRole]];
    XCTAssertEqual(list.count, 1u);
    XCTAssertEqual([list.firstObject accessibilityChildren].count, 3u);
    XCTAssertTrue(self.chapters.lamp.isLit);
    self.player.staged = nil;
    [self playEpisode:2];
    XCTAssertEqualObjects(list.firstObject.accessibilityRole, NSAccessibilityButtonRole);
    XCTAssertNil([list.firstObject accessibilityChildren]);
    XCTAssertFalse(self.player.state.showsChapters);
}

- (void)testAChapterIsHeardFromItsLine {
    self.player.staged = LWQuietChapters(@[@0, @100, @200]);
    [self playEpisode:1];
    [self.chapters accessibilityPerformPress];
    LWControl *list = [self controlNamed:LWShelfPlayerWords.chaptersPage];
    [[list accessibilityChildren][2] accessibilityPerformPress];
    XCTAssertEqualObjects(self.transport.lastEpisodeStream.calls.lastObject, @"200");
    [self focus:list];
    [self press:@"\uF701"];
    [self press:@" "];
    XCTAssertEqual(self.transport.lastEpisodeStream.calls.lastObject.doubleValue, 200, @"The last one stays the last");
}

/// The two lines in sight share the whole display, so a click beside the letters never reaches a chapter out of sight.
- (void)testAClickInTheListOnlyReachesTheLinesInSight {
    self.player.staged = LWQuietChapters(@[@0, @100, @200, @300, @400]);
    [self playEpisode:1];
    [self.chapters accessibilityPerformPress];
    LWRegion *list = (LWRegion *)[self controlNamed:LWShelfPlayerWords.chaptersPage];
    CGRect board = list.area;
    for (NSNumber *edge in @[@1, @(board.size.height - 1)]) {
        // The list follows what is heard, so 200 is the second line before each click.
        [self.player jumpTo:200];
        BOOL top = edge.doubleValue == 1;
        list.released(CGPointMake(20, edge.doubleValue));
        XCTAssertEqualObjects(self.transport.lastEpisodeStream.calls.lastObject, top ? @"100" : @"200");
    }
    for (LWControl *line in list.accessibilityChildren) {
        XCTAssertGreaterThanOrEqual(line.area.size.height, 24);
        XCTAssertTrue(CGRectContainsRect(board, line.area));
    }
    LWControl *first = list.accessibilityChildren.firstObject, *last = list.accessibilityChildren.lastObject;
    XCTAssertEqual(CGRectGetMinY(first.area), CGRectGetMinY(board));
    XCTAssertEqual(CGRectGetMaxY(first.area), CGRectGetMinY(last.area));
    XCTAssertEqual(CGRectGetMaxY(last.area), CGRectGetMaxY(board));
}

// MARK: - Modes

- (void)testEachModeHasItsKeys {
    [self broadcast:nil];
    let broadcast = self.places.allKeys;
    XCTAssertFalse([broadcast containsObject:LWShelfPlayerWords.skipBack]);
    let airPlay = self.airPlay.area;
    let shelf = self.device.shelfButton.area;
    [self playEpisode:1];
    XCTAssertTrue([self.places.allKeys containsObject:LWShelfPlayerWords.skipBack]);
    XCTAssertTrue([self.places.allKeys containsObject:LWShelfPlayerWords.skipAhead]);
    XCTAssertTrue(CGRectEqualToRect(self.airPlay.area, airPlay));
    XCTAssertTrue(CGRectEqualToRect(self.device.shelfButton.area, shelf));
}

- (void)testMuteBlinksAndStaysDown {
    [self broadcast:nil];
    LWKey *mute = [self controlNamed:NSLocalizedString(@"Mute", @"")];
    [mute accessibilityPerformPress];
    XCTAssertTrue(self.player.isMuted);
    XCTAssertTrue(mute.isLatched);
    XCTAssertTrue(mute.lamp.isLit && mute.lamp.blinks);
}

- (void)testTheAnalyzerGoesOnDimlyWhileMuted {
    self.device.awake = YES;
    [self broadcast:nil];
    CALayer *picture = [self.device valueForKey:@"boardPicture"];
    XCTAssertEqual(picture.opacity, 1);
    [self.player toggleMute];
    XCTAssertEqualWithAccuracy(picture.opacity, 0.38F, 0.001);
    XCTAssertNotNil(self.transport.lastStream.spectrumHandler);
    [self.player toggleMute];
    XCTAssertEqual(picture.opacity, 1);
}

- (void)testOneColorIsAlwaysChosenAndRemembered {
    XCTAssertEqual(self.device.phosphor, LWPhosphorBlue);
    LWKey *amber = [self controlNamed:@"Amber"], *blue = [self controlNamed:NSLocalizedString(@"Blue", @"")];
    XCTAssertTrue(blue.isLatched && !amber.isLatched);
    [amber accessibilityPerformPress];
    XCTAssertTrue(amber.isLatched && !blue.isLatched);
    [amber accessibilityPerformPress];
    XCTAssertTrue(amber.isLatched);
    XCTAssertEqual([self newDevice].phosphor, LWPhosphorAmber);
}

// MARK: - Size

- (void)testBesideTheOpenSpeakersTheSmallestShelfStillShowsBooks {
    let player = LWLargeWidth + LWSpeakers.width + 2 * LWSlotGap;
    let layout = [[LWShelfLayout alloc] initWithSize:CGSizeMake(1080, 680) page:LWShelfPageNone playerWidth:player books:YES scale:2];
    XCTAssertGreaterThanOrEqual(layout.books.size.width, 60);
    XCTAssertGreaterThan(layout.leftRail.size.width, 0);
    XCTAssertGreaterThan(layout.rightRail.size.width, 0);
    XCTAssertLessThanOrEqual(LWLargeHeight, 680 - 2 * LWSlotGap, @"Everything fits below each other");
}

/// Every picture of a device that is in sight begins on a whole point, which is a whole pixel on every screen. The caps of the faders stand wherever their level is.
- (void)checkPlacesOf:(CALayer *)layer in:(CGRect)sight without:(NSSet<CALayer *> *)moving {
    if (layer.hidden || layer.opacity == 0 || [moving containsObject:layer]) return;
    let place = [layer convertRect:layer.bounds toLayer:self.device.stage];
    if (layer.masksToBounds) sight = CGRectIntersection(sight, place);
    if (layer.contents && !CGRectIsEmpty(CGRectIntersection(sight, place))) {
        XCTAssertEqualWithAccuracy(place.origin.x, round(place.origin.x), 0.001, @"%@ %@", layer, NSStringFromRect(layer.frame));
        XCTAssertEqualWithAccuracy(place.origin.y, round(place.origin.y), 0.001, @"%@ %@", layer, NSStringFromRect(layer.frame));
    }
    for (CALayer *part in layer.sublayers) [self checkPlacesOf:part in:sight without:moving];
}

- (void)checkSizes {
    let moving = [NSMutableSet<CALayer *> new];
    for (LWModule *module in self.device.modules) if (module.fader) [moving addObject:module.fader.layer];
    [self checkPlacesOf:self.device.stage in:CGRectInfinite without:moving];
    for (LWControl *control in self.device.controls) {
        XCTAssertGreaterThanOrEqual(MIN(control.area.size.width, control.area.size.height), 24, @"%@", control.accessibilityLabel);
    }
}

- (void)testEverythingIsSharpAndEasyToHitInEveryForm {
    self.device.awake = YES;
    [self broadcast:@"https://chat.example.com/room"];
    [self checkSizes];
    [self openSpeakers:12];
    [self checkSizes];
    [self openSpeakers:4];
    [self checkSizes];
    self.player.staged = LWQuietChapters(@[@0, @60, @150]);
    [self playEpisode:1];
    [self checkSizes];
    [self.device setPlate:CGRectMake(0, 0, LWSmallWidth, LWLargeHeight) large:NO duration:0];
    [self checkSizes];
}

// MARK: - Pointer

/// A left click on a point of the plate.
- (void)clickAt:(CGPoint)place {
    for (NSNumber *type in @[@(NSEventTypeLeftMouseDown), @(NSEventTypeLeftMouseUp)]) {
        let point = NSMakePoint(place.x + self.device.plate.origin.x, self.device.bounds.size.height - place.y - self.device.plate.origin.y);
        let event = [NSEvent mouseEventWithType:type.unsignedIntegerValue location:point modifierFlags:0 timestamp:0 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:1];
        if (type.unsignedIntegerValue == NSEventTypeLeftMouseDown) [self.device mouseDown:event]; else [self.device mouseUp:event];
    }
}

- (void)testTheSmallDeviceOpensEverywhereButOnItsKeys {
    [self broadcast:nil];
    __block NSUInteger sizes = 0, shelves = 0;
    self.device.sizeAction = ^{ sizes++; };
    self.device.shelfAction = ^{ shelves++; };
    [self.device setPlate:CGRectMake(0, 0, LWSmallWidth, LWLargeHeight) large:NO duration:0];
    [self clickAt:CGPointMake(41, 41)];
    [self clickAt:CGPointMake(41, 200)];
    [self clickAt:CGPointMake(4, 4)];
    XCTAssertEqual(sizes, 3u);
    let play = self.device.playKey.area, button = self.device.shelfButton.area;
    [self clickAt:CGPointMake(CGRectGetMidX(play), CGRectGetMidY(play))];
    [self clickAt:CGPointMake(CGRectGetMidX(button), CGRectGetMidY(button))];
    XCTAssertEqual(sizes, 3u);
    XCTAssertEqual(shelves, 1u);
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
}

- (void)testOnlyTheCoverMakesTheLargeDeviceSmall {
    [self broadcast:nil];
    __block NSUInteger sizes = 0;
    self.device.sizeAction = ^{ sizes++; };
    [self clickAt:CGPointMake(80, 80)];
    XCTAssertEqual(sizes, 1u);
    [self clickAt:CGPointMake(80, 200)];
    [self clickAt:CGPointMake(300, 60)];
    XCTAssertEqual(sizes, 1u);
}

- (void)testADeviceNobodySeesRests {
    [self broadcast:nil];
    self.device.awake = YES;
    self.device.awake = NO;
    let frames = self.device.frames;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    XCTAssertEqual(self.device.frames, frames);
}

/// Plays an episode whose title runs through its line.
- (void)playLongEpisode {
    let episode = LWQuietEpisode(1);
    episode.title = [@"" stringByPaddingToLength:120 withString:@"A long title " startingAtIndex:0];
    [self.transport playEpisode:episode];
    [self.transport.lastEpisodeStream arrive];
}

- (NSUInteger)endless { return LWEndless(self.device.layer); }

- (void)changeSize:(BOOL)large duration:(NSTimeInterval)duration {
    [self.device setPlate:CGRectMake(0, 0, [self.device widthForLarge:large], LWLargeHeight) large:large duration:duration];
}

- (void)testNothingBlinksOrRunsWhereNobodySeesIt {
    XCTSkipIf(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion);
    self.device.awake = YES;
    [self playLongEpisode];
    let title = self.endless;
    XCTAssertGreaterThan(title, 0U);
    [self.player toggleMute];
    XCTAssertEqual(self.endless, title + 1, @"The lamp blinks");
    self.device.awake = NO;
    XCTAssertEqual(self.endless, 0U);
    [self.device refresh:YES];
    XCTAssertEqual(self.endless, 0U, @"New parts rest as well");
    self.device.awake = YES;
    XCTAssertEqual(self.endless, title + 1);
}

/// The LIVE lamp and the MUTE lamp both blink during a broadcast.
- (void)testTheLampsOfABroadcastRestWhereNobodySeesThem {
    [self reduceMotion:NO];
    self.device.awake = YES;
    [self broadcast:nil];
    [self.player toggleMute];
    let seen = self.endless;
    XCTAssertGreaterThanOrEqual(seen, 2U);
    self.device.awake = NO;
    XCTAssertEqual(self.endless, 0U);
    [self.device refresh:YES];
    XCTAssertEqual(self.endless, 0U);
    self.device.awake = YES;
    XCTAssertEqual(self.endless, seen);
}

- (void)testReducedMotionStopsLampsThatBlinkAlready {
    [self reduceMotion:NO];
    self.device.awake = YES;
    [self broadcast:nil];
    [self.player toggleMute];
    let seen = self.endless;
    for (NSNumber *reduced in @[@YES, @NO]) {
        [self reduceMotion:reduced.boolValue];
        [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
        XCTAssertEqual(self.endless, reduced.boolValue ? 0 : seen);
        // The device is built anew, so these are other lamps each time.
        for (LWLamp *lamp in @[[self.device valueForKey:@"liveLamp"], [self.device valueForKeyPath:@"mute.lamp"]]) {
            XCTAssertTrue(lamp.isLit);
            XCTAssertEqual([[lamp valueForKey:@"glow"] animationForKey:@"blink"] == nil, reduced.boolValue);
        }
    }
}

- (void)testLongTextsRestWhilePaused {
    XCTSkipIf(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion);
    self.device.awake = YES;
    [self playLongEpisode];
    let playing = self.endless;
    [self.player toggleSound];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.endless, 0U);
    [self.player toggleSound];
    XCTAssertEqual(self.endless, playing);
}

- (void)testALongTextRunsTheWayItIsRead {
    XCTSkipIf(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion);
    let line = [LWLine lineAtColumn:0 row:0 length:40 face:LWFaceSmall down:NO];
    NSArray<NSNumber *> *(^run)(NSString *) = ^(NSString *text) {
        [line show:text tone:LWToneNormal phosphor:LWPhosphorBlue alignment:LWTextLeft still:NO];
        return ((CAKeyframeAnimation *)[line.sublayers.lastObject animationForKey:@"run"]).values;
    };
    let ahead = run(@"A podcast with a long name");
    XCTAssertEqualObjects(ahead.firstObject, @0);
    XCTAssertLessThan(ahead.lastObject.integerValue, 0);
    NSString *arabic = @"بودكاست عربي باسم طويل";
    let back = run(arabic);
    XCTAssertGreaterThan(back.lastObject.integerValue, back.firstObject.integerValue);
    let columns = [LWDotPicture columnsOfText:arabic face:LWFaceSmall], place = back.firstObject.integerValue, width = (NSInteger)line.sublayers.lastObject.bounds.size.width;
    XCTAssertEqual(place + width, 40, @"Its first letter stands at the right end");
    XCTAssertEqual(back.lastObject.integerValue + columns, 40, @"It ends where the round begins again");
}

/// How many layers fade from one picture to the next.
static NSUInteger LWFading(CALayer *layer) {
    NSUInteger count = 0;
    for (NSString *key in layer.animationKeys) count += [[layer animationForKey:key] isKindOfClass:CATransition.class];
    for (CALayer *part in layer.sublayers) count += LWFading(part);
    return count;
}

- (void)testTheNumberOfListenersFades {
    XCTSkipIf(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion);
    let podcast = [self broadcast:nil];
    podcast.listenerCount = 214;
    [self.device refresh:NO];
    XCTAssertEqual(LWFading(self.device.layer), 0U, @"Nobody sees it");
    self.device.awake = YES;
    [self.device refresh:NO];
    XCTAssertEqual(LWFading(self.device.layer), 0U, @"Nothing changed");
    podcast.listenerCount = 215;
    [self.device refresh:NO];
    XCTAssertGreaterThan(LWFading(self.device.layer), 0U);
}

- (void)testALongTitleIsCutInNoTime {
    for (NSString *part in @[@"A long title ", @"Длинное имя ", @"長い番組の名前", @"بودكاست عربي "]) for (NSNumber *face in @[@(LWFaceSmall), @(LWFaceName)]) {
        let title = [@"" stringByPaddingToLength:250 withString:part startingAtIndex:0];
        // The best of three, so that a busy Mac does not fail it. Measuring anew for each character took up to 0.12 s.
        CFTimeInterval best = HUGE_VAL;
        for (int attempt = 0; attempt < 3; attempt++) {
            let line = [LWLine lineAtColumn:0 row:0 length:220 face:face.integerValue down:NO];
            let start = CACurrentMediaTime();
            [line show:title tone:LWToneNormal phosphor:LWPhosphorBlue alignment:LWTextLeft still:YES];
            best = MIN(best, CACurrentMediaTime() - start);
            let width = line.sublayers.lastObject.bounds.size.width;
            XCTAssertLessThanOrEqual(width, 220, @"%@", part);
            XCTAssertGreaterThan(width, 190, @"%@ uses its room", part);
        }
        XCTAssertLessThan(best, 0.025, @"%@ in face %@", part, face);
    }
}

- (void)testTheOtherSizeRestsAfterTheChange {
    XCTSkipIf(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion);
    self.device.awake = YES;
    [self playLongEpisode];
    [self.player toggleMute];
    let large = self.endless;
    [self changeSize:NO duration:0];
    XCTAssertEqual(self.endless, 0U, @"The narrow display has only the short name");
    [self changeSize:YES duration:0];
    XCTAssertEqual(self.endless, large);
    [self changeSize:NO duration:0.1];
    XCTAssertEqual(self.endless, large, @"It is seen until it has faded");
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    XCTAssertEqual(self.endless, 0U);
    // Whoever changes their mind on the way finds everything there.
    [self changeSize:YES duration:0];
    [self changeSize:NO duration:0.1];
    [self changeSize:YES duration:0.1];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    XCTAssertEqual(self.endless, large);
}

- (void)testClosedSpeakersRest {
    XCTSkipIf(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion);
    self.device.awake = YES;
    [self openSpeakers:0];
    let before = self.endless;
    let name = [@"" stringByPaddingToLength:80 withString:@"Living room " startingAtIndex:0];
    [self.browser report:@[LWQuietSpeaker(@"long", name)]];
    XCTAssertGreaterThan(self.endless, before);
    [self.airPlay accessibilityPerformPress];
    [self changeSize:YES duration:0];
    XCTAssertLessThanOrEqual(self.endless, before);
}

// MARK: - Speakers

/// Opens the extension with a number of speakers.
- (void)openSpeakers:(NSUInteger)count {
    [self broadcast:nil];
    [self.sound open];
    let found = [NSMutableArray<LWAirPlayReceiver *> new];
    for (NSUInteger index = 0; index < count; index++) {
        let name = [NSString stringWithFormat:@"Speaker %02lu", index + 1];
        [found addObject:LWQuietSpeaker(name, name)];
    }
    [self.browser report:found];
    [self.airPlay accessibilityPerformPress];
    [self.device setPlate:CGRectMake(0, 0, [self.device widthForLarge:YES], LWLargeHeight) large:YES duration:0];
}

- (void)testAirPlayWidensThePlateAndLightsItsLamp {
    [self openSpeakers:1];
    XCTAssertEqual(self.device.plate.size.width, LWLargeWidth + LWSpeakers.width);
    XCTAssertTrue(self.airPlay.lamp.isLit);
    XCTAssertEqual(self.device.modules.count, 3u, @"All together, this Mac and the speaker");
    [self.device.modules[2].key accessibilityPerformPress];
    XCTAssertTrue(self.sound.reachesSpeakers);
    XCTAssertTrue(self.device.modules[2].key.isLatched);
    [self.airPlay accessibilityPerformPress];
    XCTAssertEqual([self.device widthForLarge:YES], LWLargeWidth);
    XCTAssertTrue(self.airPlay.lamp.isLit, @"A speaker plays on");
    XCTAssertEqual(self.device.modules.count, 0u);
}

- (void)testARenamedSpeakerIsSpokenWithItsNewName {
    [self openSpeakers:1];
    [self.browser report:@[LWQuietSpeaker(@"Speaker 01", @"Kitchen")]];
    let module = self.device.modules[2];
    XCTAssertEqualObjects(module.text.accessibilityLabel, @"Kitchen");
    XCTAssertEqualObjects(module.key.accessibilityLabel, @"Kitchen");
    XCTAssertTrue([module.fader.accessibilityLabel containsString:@"Kitchen"]);
}

- (void)testTheMacKeyRestsWhileASpeakerIsSwitched {
    [self openSpeakers:2];
    let mac = self.device.modules[0].key;
    [self.device.modules[2].key accessibilityPerformPress];
    XCTAssertTrue(mac.enabled);
    self.transport.output.staysBusy = YES;
    [self.device.modules[3].key accessibilityPerformPress];
    XCTAssertTrue(self.sound.outputs[2].busy);
    XCTAssertFalse(mac.enabled, @"It could not do anything now");
}

- (void)testAFaderWithoutAKnownVolumeRestsAndSaysSo {
    [self openSpeakers:1];
    self.transport.silentSpeakers = [NSSet setWithObject:@"Speaker 01"];
    let module = self.device.modules[2], all = self.device.modules[0];
    [module.key accessibilityPerformPress];
    XCTAssertTrue(self.sound.outputs.lastObject.isOn);
    let unknown = NSLocalizedString(@"Volume unknown", @"");
    XCTAssertFalse(module.fader.enabled);
    XCTAssertEqualObjects(module.fader.accessibilityValueDescription, unknown);
    XCTAssertEqualObjects(module.text.accessibilityValue, unknown);
    XCTAssertTrue(all.fader.enabled);
    [self.device.modules[1].key accessibilityPerformPress];
    XCTAssertFalse(all.fader.enabled, @"No volume is known any more");
    XCTAssertEqualObjects(all.fader.accessibilityValueDescription, unknown);

    self.transport.output.silentSpeakers = nil;
    [self.transport setAirPlayVolume:0.2F forReceiverIdentifier:@"Speaker 01" completionHandler:nil];
    XCTAssertTrue(module.fader.enabled && all.fader.enabled);
    XCTAssertEqualObjects(module.fader.accessibilityValueDescription, @"20 %");
    XCTAssertNotEqualObjects(module.text.accessibilityValue, unknown);
}

- (void)testAFaderInTheHandRestsOnceItsVolumeIsUnknown {
    [self openSpeakers:1];
    let module = self.device.modules[2], all = self.device.modules[0];
    [module.key accessibilityPerformPress];
    [self.device.modules[1].key accessibilityPerformPress];
    let output = self.transport.output;
    for (LWFader *fader in @[module.fader, all.fader]) {
        output.silentSpeakers = nil;
        [self.transport setAirPlayVolume:0.6F forReceiverIdentifier:@"Speaker 01" completionHandler:nil];
        XCTAssertTrue(self.sound.knowsLevel);
        let place = CGPointMake(CGRectGetMidX(fader.area), CGRectGetMidY(fader.area));
        output.holdsVolumes = YES;
        [fader pressAt:place];
        XCTAssertGreaterThan(fader.level, 0);
        output.silentSpeakers = [NSSet setWithObject:@"Speaker 01"];
        output.holdsVolumes = NO;
        // The next report leaves the speaker out, and then the volume from the hand is refused.
        [output setVolume:0.6F forReceiverIdentifier:@"Speaker 01" completionHandler:nil];
        [output answer:[NSError errorWithDomain:LWAirPlayOutputErrorDomain code:LWAirPlayOutputErrorSenderFailed userInfo:nil]];
        XCTAssertFalse(self.sound.knowsLevel);
        [fader releaseAt:place];
        XCTAssertEqual(fader.level, 0, @"The cap goes to its lower end");
    }
}

- (void)testAFaderFollowsAChangeFromOutside {
    [self openSpeakers:1];
    [self.device.modules[2].key accessibilityPerformPress];
    [self.transport.output setVolume:0.25F forReceiverIdentifier:@"Speaker 01" completionHandler:nil];
    XCTAssertEqualWithAccuracy(self.device.modules[2].fader.level, 0.25, 0.01);
    self.device.modules[2].fader.changed(0.5);
    XCTAssertEqualWithAccuracy(self.transport.output.speakerVolumes[@"Speaker 01"].floatValue, 0.5, 0.01);
}

/// The speakers of a plate, and the layer that ends them at its edge.
- (LWSpeakers *)speakersOfHeight:(CGFloat)height {
    LWModuleLook *look = [[LWModuleLook alloc] initWithInk:NSColor.whiteColor phosphor:LWPhosphorBlue];
    LWSpeakers *speakers = [[LWSpeakers alloc] initWithPlayer:self.player sound:self.sound look:look left:LWLargeWidth];
    [speakers show];
    [speakers layOut:CGSizeMake(LWLargeWidth + LWSpeakers.width, height) keyTop:height - 70 captionLine:height - 16 duration:0];
    return speakers;
}

- (CALayer *)clipIn:(CALayer *)layer {
    for (CALayer *part in layer.sublayers) if (part.masksToBounds) return part;
    return nil;
}

- (void)testTheSpeakersStayWithinThePlateWhileItOpens {
    [self openSpeakers:4];
    LWSpeakers *speakers = [self speakersOfHeight:LWLargeHeight];
    for (CGFloat width = LWLargeWidth; width <= LWLargeWidth + LWSpeakers.width; width += 10) {
        [speakers openTo:width duration:0];
        XCTAssertLessThan(CGRectGetMaxX([self clipIn:speakers.layer].frame), width);
    }
}

/// The shadow of a cap reaches about seven points below it.
- (void)testTheLowestCapKeepsItsShadow {
    [self openSpeakers:12];
    for (CGFloat height = LWLargeHeight; height < 1000; height += 5) {
        LWSpeakers *speakers = [self speakersOfHeight:height];
        [speakers openTo:LWLargeWidth + LWSpeakers.width duration:0];
        CGFloat lowest = 0;
        for (LWModule *module in speakers.shown) lowest = MAX(lowest, CGRectGetMidY(module.fader.area));
        XCTAssertGreaterThanOrEqual(CGRectGetMaxY([self clipIn:[self clipIn:speakers.layer]].frame), lowest + 8.5 + 7, @"at %g", height);
    }
}

/// The key that separates the player stays down and lit as long as it stands outside the shelf.
- (void)testTheShelfKeyStaysDownOutside {
    LWKey *key = self.device.shelfButton;
    XCTAssertTrue(CGSizeEqualToSize(key.area.size, LWKey.deckSize));
    XCTAssertFalse(key.latched);
    self.device.released = YES;
    XCTAssertTrue(key.latched);
    XCTAssertTrue(key.lamp.lit);
    self.device.released = NO;
    XCTAssertFalse(key.latched);
    XCTAssertFalse(key.lamp.lit);
}

/// The lamps of the three color keys shine in the color their key gives the displays.
- (void)testTheColorLampsShineInTheirColors {
    [self broadcast:nil];
    NSArray<LWKey *> *keys = [self.device valueForKey:@"colorKeys"];
    XCTAssertEqualObjects([keys valueForKeyPath:@"lamp.color"], (@[@(LWAmberLight), @(LWBlueLight), @(LWWhiteLight)]));
}

/// The lamp LIVE tells a broadcast from an episode, in the small player and in the large one.
- (void)testTheLiveLampIsLitForABroadcastOnly {
    self.device.awake = YES;
    for (NSUInteger large = 0; large < 2; large++) {
        CALayer *(^glow)(void) = ^{ return (CALayer *)[[self.device valueForKey:@"liveLamp"] valueForKey:@"glow"]; };
        let podcast = LWQuietPodcast(NSUUID.UUID.UUIDString);
        [self.transport setupPlayerWithChannel:podcast];
        XCTAssertEqual(glow().opacity, 0, @"while it connects");
        [self.transport.lastStream arrive];
        XCTAssertEqual(glow().opacity, 1, @"while it plays");
        XCTAssertEqual([glow() animationForKey:@"blink"] != nil, !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion, @"it blinks while it plays");
        [self.transport pause];
        XCTAssertEqual(glow().opacity, 1, @"while it is paused");
        XCTAssertNil([glow() animationForKey:@"blink"], @"it is steady while it is paused");
        [self.transport resume];
        [self.transport.lastStream arrive];
        XCTAssertEqual([glow() animationForKey:@"blink"] != nil, !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion, @"it blinks again");
        [self playEpisode:7 + large];
        XCTAssertEqual(glow().opacity, 0, @"for an episode");
        [self.player.state toggleLarge];
        [self.device refresh:NO];
    }
}

- (void)testManySpeakersHavePages {
    [self openSpeakers:12];
    let seen = self.device.modules.count;
    XCTAssertLessThan(seen, 14u);
    let overall = self.device.modules.firstObject, second = self.device.modules[1];
    LWKey *back = [self controlNamed:NSLocalizedString(@"Previous speakers", @"")], *more = [self controlNamed:NSLocalizedString(@"More speakers", @"")];
    XCTAssertTrue(more.enabled && !back.enabled);
    [more accessibilityPerformPress];
    XCTAssertEqual(self.device.modules.firstObject, overall, @"The overall volume stays");
    XCTAssertNotEqual(self.device.modules[1], second);
    XCTAssertEqual(self.device.modules.count, seen);
    for (NSUInteger turn = 0; turn < 12; turn++) [more accessibilityPerformPress];
    XCTAssertFalse(more.enabled);
    XCTAssertTrue(back.enabled);
    XCTAssertEqualObjects(self.device.modules.lastObject.key.accessibilityLabel, @"Speaker 12");
}

- (void)testThePageKeysKeepAsMuchMetalBeforeThemAsTheKeyOfAModule {
    [self openSpeakers:12];
    let module = self.device.modules.lastObject;
    LWKey *back = [self controlNamed:NSLocalizedString(@"Previous speakers", @"")];
    let controls = self.device.controls;
    let display = controls[[controls indexOfObjectIdenticalTo:back] - 1];
    XCTAssertEqual(CGRectGetMinX(display.area), CGRectGetMinX(module.text.area));
    XCTAssertEqual(CGRectGetMinX(back.area) - CGRectGetMaxX(display.area), CGRectGetMinX(module.key.area) - CGRectGetMaxX(module.text.area));
}

/// The modules disappear before the keys that turn the pages, their lamps and their display.
- (void)testMovingModulesNeverReachThePageKeys {
    [self openSpeakers:12];
    for (CGFloat height = LWLargeHeight; height < 1000; height += 15) {
        [self.device setPlate:CGRectMake(0, 0, [self.device widthForLarge:YES], height) large:YES duration:0];
        LWKey *more = [self controlNamed:NSLocalizedString(@"More speakers", @"")];
        let controls = self.device.controls;
        let display = controls[[controls indexOfObjectIdenticalTo:more] - 2];
        let end = MIN(CGRectGetMinY(display.area) - LWRecessWall, more.lamp.position.y - LWLampRadius);
        LWModule *last = self.device.modules.lastObject;
        XCTAssertLessThan(CGRectGetMaxY(last.layer.superlayer.frame), end, @"%g", height);
        XCTAssertGreaterThanOrEqual(CGRectGetMaxY(last.layer.superlayer.frame), CGRectGetMaxY(last.layer.frame) + 9, @"The lowest one is whole at %g", height);
    }
}

/// The middle of a control in the window. The device counts from its top, and a window from its foot.
- (NSPoint)placeInWindow:(LWControl *)control {
    let plate = self.device.plate.origin;
    let inside = NSMakePoint(plate.x + CGRectGetMidX(control.area), NSHeight(self.device.bounds) - plate.y - CGRectGetMidY(control.area));
    return [self.device convertPoint:inside toView:nil];
}

/// Turns the wheel by two lines over a place in the window.
- (void)scrollAt:(NSPoint)place {
    let made = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, -2);
    CGEventSetLocation(made, CGPointMake(place.x, NSMaxY(NSScreen.screens.firstObject.frame) - place.y));
    let event = [NSEvent eventWithCGEvent:made];
    CFRelease(made);
    XCTAssertEqualWithAccuracy(event.locationInWindow.x, place.x, 1);
    XCTAssertEqualWithAccuracy(event.locationInWindow.y, place.y, 1);
    [self.device scrollWheel:event];
}

/// Whoever scrolls the list with the pointer over a fader wants to see other speakers, not to change a volume.
- (void)testScrollingOverAFaderPagesAndKeepsEveryVolume {
    [self openSpeakers:12];
    LWModule *module = self.device.modules[2];
    [module.key accessibilityPerformPress];
    let fader = module.fader;
    XCTAssertNotNil(fader);
    let level = fader.level;
    let before = self.device.modules;
    [self scrollAt:[self placeInWindow:fader]];
    XCTAssertEqual(fader.level, level);
    XCTAssertNotEqualObjects(self.device.modules, before, @"The list goes on");
}

- (void)testCommandHoldsAFaderOnTheMarks {
    [self openSpeakers:1];
    LWFader *fader = self.device.modules[1].fader;
    let middle = [self placeInWindow:fader];
    NSEvent *(^event)(NSEventType, CGFloat, NSEventModifierFlags) = ^(NSEventType type, CGFloat x, NSEventModifierFlags flags) {
        return [NSEvent mouseEventWithType:type location:NSMakePoint(middle.x + x, middle.y) modifierFlags:flags timestamp:0
                              windowNumber:self.device.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    void (^command)(BOOL) = ^(BOOL down) {
        [self.device flagsChanged:[NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint modifierFlags:down ? NSEventModifierFlagCommand : 0
                                                  timestamp:0 windowNumber:self.device.window.windowNumber context:nil characters:@""
                                charactersIgnoringModifiers:@"" isARepeat:NO keyCode:55]];
    };
    BOOL (^marked)(void) = ^{ return (BOOL)(fabs(fader.level * 10 - round(fader.level * 10)) < 1e-9); };
    [self.device mouseDown:event(NSEventTypeLeftMouseDown, 27, NSEventModifierFlagCommand)];
    XCTAssertTrue(marked(), @"%g", fader.level);
    [self.device mouseDragged:event(NSEventTypeLeftMouseDragged, 46, NSEventModifierFlagCommand)];
    XCTAssertTrue(marked(), @"%g", fader.level);
    [self.device mouseDragged:event(NSEventTypeLeftMouseDragged, 27, 0)];
    XCTAssertFalse(marked(), @"%g", fader.level);
    command(YES);
    XCTAssertTrue(marked(), @"%g", fader.level);
    command(NO);
    XCTAssertTrue(marked(), @"%g", fader.level);
    [self.device mouseUp:event(NSEventTypeLeftMouseUp, 27, 0)];
}

- (void)testScrollingLeavesAHeldFaderInSight {
    [self openSpeakers:12];
    LWModule *module = self.device.modules[2];
    [module.key accessibilityPerformPress];
    let place = [self placeInWindow:module.fader];
    let before = self.device.modules;
    NSEvent *(^event)(NSEventType) = ^(NSEventType type) {
        return [NSEvent mouseEventWithType:type location:place modifierFlags:0 timestamp:0 windowNumber:self.device.window.windowNumber
                                   context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    [self.device mouseDown:event(NSEventTypeLeftMouseDown)];
    XCTAssertTrue(module.fader.held);
    [self scrollAt:place];
    XCTAssertEqualObjects(self.device.modules, before);
    [self.device mouseUp:event(NSEventTypeLeftMouseUp)];
    [self scrollAt:place];
    XCTAssertNotEqualObjects(self.device.modules, before);
}

- (void)testAMissingPermissionOffersTheSettings {
    self.browser.refusal = LWAirPlayBrowserProblemDenied;
    [self openSpeakers:0];
    __block NSURL *opened;
    self.device.opens = ^(NSURL *address) { opened = address; };
    XCTAssertTrue(self.sound.settingsHelp);
    LWKey *allow = self.device.modules.lastObject.key;
    XCTAssertEqualObjects(allow.accessibilityLabel, NSLocalizedString(@"Open System Settings", @""));
    [allow accessibilityPerformPress];
    XCTAssertEqualObjects(opened.absoluteString, LWLocalNetworkSettingsAddress);
}

/// What a pointer resting on a control reads.
- (NSString *)toolTipOf:(LWControl *)control {
    CGPoint middle = {CGRectGetMidX(control.area) + self.device.plate.origin.x, CGRectGetMidY(control.area) + self.device.plate.origin.y};
    middle.y = self.device.bounds.size.height - middle.y;
    return [self.device view:self.device stringForToolTip:0 point:middle userData:NULL];
}

- (void)testReasonsAreReadAtAGlanceInEveryLanguage {
    for (NSString *language in @[@"de", @"en"]) {
        let texts = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:language ofType:@"lproj"]];
        XCTAssertNotNil(texts);
        for (NSString *key in @[@"Access denied", @"No connection", @"Still connected", @"No network access", @"Search failed", @"No speakers found", @"Volume unknown"]) {
            let text = [texts localizedStringForKey:key value:@"?" table:nil];
            XCTAssertNotEqualObjects(text, @"?", @"%@", key);
            XCTAssertLessThanOrEqual([LWDotPicture columnsOfText:text face:LWFaceSmall], [key isEqual:@"No speakers found"] ? 129 : 101, @"%@ would run", text);
        }
        // The first line of the large display holds what it is and how it is doing.
        let kinds = @[@"Live broadcast", @"Episode"];
        for (NSString *key in [kinds arrayByAddingObjectsFromArray:@[@"Muted", @"Playing", @"Paused", @"Connecting…", @"Reconnecting", @"No connection", @"Ended"]]) {
            let text = [texts localizedStringForKey:key value:@"?" table:nil];
            XCTAssertNotEqualObjects(text, @"?", @"%@", key);
            XCTAssertLessThanOrEqual([LWDotPicture columnsOfText:text face:LWFaceSmall], [kinds containsObject:key] ? 84 : 101, @"%@ would run", text);
        }
    }
}

- (void)testAFailureStaysWithItsSpeaker {
    self.transport.refusal = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    [self openSpeakers:2];
    [self.device.modules[2].key accessibilityPerformPress];
    let failure = self.sound.outputs[1].failure;
    XCTAssertNotNil(failure);
    LWRegion *text = self.device.modules[2].text;
    XCTAssertEqualObjects(text.accessibilityValue, failure, @"VoiceOver reads the whole reason");
    XCTAssertEqualObjects([self toolTipOf:text], failure);
    XCTAssertEqualObjects([self toolTipOf:self.device.modules.lastObject.text], failure, @"The note tells the same");
    XCTAssertEqualObjects([self toolTipOf:self.device.modules[3].text], @"");
    XCTAssertFalse([self.device.modules[3].text.accessibilityLabel containsString:failure]);
    XCTAssertFalse(self.device.modules[2].key.isLatched);
}

@end
