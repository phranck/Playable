//
//  LWAirPlayOutputConversionTests.m
//  What Playable hands a speaker, checked sample by sample.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <sys/sysctl.h>

#import "LWAirPlayReceiver.h"
#import "LWPlayerAirPlayPopoverController.h"
#import "LWPlayerVolumeSlider.h"
#import "LWPlayer.h"
#import "LWPrivateInterfaces.h"
#import "AirplayKit.h"
#import "XCTestCase+Playable.h"

/**
 The seam between the player and the speaker.

 The tap produces whatever the stream happens to be, in floating point and split
 by channel, and only interleaved 16-bit stereo at 44100 goes over the wire. A
 mistake in between is heard as distortion and reported as a bad speaker or a
 bad connection, and nothing on that path refuses a wrong sample.
 */
@interface LWAirPlayOutputConversionTests : XCTestCase
@property (nonatomic, strong) LWAirPlayOutput *output;
@end

@interface LWPlayer (VolumeRoutingTests)
- (void)adoptAirPlayVolumesFromOutput:(nullable LWAirPlayOutput *)output;
@end

@interface LWPlayerVolumeRoutingTests : XCTestCase
@end

@implementation LWPlayerVolumeRoutingTests

- (LWPlayer *)playerWithLocalVolume:(float)volume {
    // Do not initialize the singleton: this test must not open the user's volume-memory file.
    LWPlayer *player = [LWPlayer alloc];
    let stream = [[LWAudioStream alloc] initWithURL:[NSURL URLWithString:@"https://test.invalid/audio"]];
    [player setValue:stream forKey:@"stream"];
    player.volume = volume;
    return player;
}

- (LWAirPlayOutput *)testOutput {
    let receiver = [[LWAirPlayReceiver alloc] initWithIdentifier:@"test" name:@"Test"
                                                       host:@"test.invalid" port:7000 model:@"One"
                                               manufacturer:@"Sonos"];
    return [[LWAirPlayOutput alloc] initWithReceiver:receiver senderName:@"Tests"];
}

- (void)testSpeakerFeedbackDoesNotChangeTheMacVolumeWhenReturningFromAirPlay {
    let player = [self playerWithLocalVolume:0.65f];
    LWAudioStream *stream = [player valueForKey:@"stream"];
    let output = [self testOutput];
    [output setValue:@0.2f forKey:@"groupVolume"];
    [output setValue:@{ @"test": @0.2f } forKey:@"speakerVolumes"];
    [player setValue:output forKey:@"airPlayOutput"];
    [player adoptAirPlayVolumesFromOutput:output];

    XCTAssertEqualWithAccuracy(player.volume, 0.2f, 0.001f);
    XCTAssertEqualWithAccuracy(stream.volume, 0.65f, 0.001f,
                               @"speaker feedback must not overwrite the Mac mixer level");

    [player setValue:nil forKey:@"airPlayOutput"];
    [player adoptAirPlayVolumesFromOutput:nil];
    XCTAssertEqualWithAccuracy(player.volume, 0.65f, 0.001f);
    XCTAssertEqualWithAccuracy(stream.volume, 0.65f, 0.001f);
}

- (void)testMainSliderChangesOnlyTheActiveAirPlayDestination {
    let player = [self playerWithLocalVolume:0.65f];
    LWAudioStream *stream = [player valueForKey:@"stream"];
    let output = [self testOutput];
    [player setValue:output forKey:@"airPlayOutput"];
    player.volume = 0.4f;

    XCTAssertEqualWithAccuracy(output.volume, 0.4f, 0.001f);
    XCTAssertEqualWithAccuracy(stream.volume, 0.65f, 0.001f);
    [player setValue:nil forKey:@"airPlayOutput"];
    XCTAssertEqualWithAccuracy(player.volume, 0.65f, 0.001f);
}

@end

@interface LWPlayerAirPlayPopoverController (GroupingTests)
- (NSArray<LWAirPlayReceiver *> *)selectionAfterTogglingReceiver:(nullable LWAirPlayReceiver *)receiver;
- (NSArray<LWAirPlayReceiver *> *)beginSelectionChangeForReceiver:(nullable LWAirPlayReceiver *)receiver;
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView;
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row;
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(nullable NSTableColumn *)column row:(NSInteger)row;
- (void)updateListHeight;
- (void)adoptReceivers:(NSArray<LWAirPlayReceiver *> *)receivers;
- (nullable NSString *)productNameForRow:(NSInteger)row;
@property (nonatomic, copy) NSArray<LWAirPlayReceiver *> *receivers;
@property (nonatomic, readonly, nullable) NSString *pendingReceiverIdentifier;
@end

@interface LWAirPlayOutput (GroupingTests)
- (NSArray<NSString *> *)removeMissingReceiversFromIdentifiers:(NSSet<NSString *> *)identifiers;
- (void)publishObservedSessionVolumes:(NSDictionary<NSString *, NSNumber *> *)volumes
                         groupVolume:(nullable NSNumber *)groupVolume;
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *speakerVolumes;
@property (nonatomic, readonly, nullable) NSNumber *groupVolume;
@property (nonatomic, copy, nullable) void (^volumeChangedHandler)(NSDictionary<NSString *, NSNumber *> *volumes,
                                                                   NSNumber *_Nullable groupVolume);
@end

/// How long a test waits for the selection animation to finish what it does. Far above the 0.22
/// seconds the animation runs, because the main thread decides when its completion handler runs,
/// and the test shares that thread with the host application.
static const NSTimeInterval kSelectionAnimationTimeout = 5.0;

/// How often the condition is checked, so a test ends within a few milliseconds of the animation.
static const NSTimeInterval kConditionCheckInterval = 0.01;

@interface LWAirPlayGroupSelectionTests : XCTestCase
@end

@implementation LWAirPlayGroupSelectionTests

/**
 Waits until a condition holds, and fails only where it never does.

 What a selection change hides or removes, it does in the completion handler of its animation. That
 handler runs on the main thread, which the test shares with the host application while it
 launches, fetches the channel list and loads covers. A fixed wait after the animation therefore
 fails whenever the host is busy, and says nothing about the popover.

 @param condition Evaluated on the main thread until it returns YES.
 @param description What the test is waiting for, named in the failure when it times out.
 */
- (void)waitUntil:(BOOL (^)(void))condition description:(NSString *)description {
    let met = [self expectationWithDescription:description];
    let check = [NSTimer scheduledTimerWithTimeInterval:kConditionCheckInterval repeats:YES block:^(NSTimer *timer) {
        if (!condition()) return;
        [timer invalidate];
        [met fulfill];
    }];
    [self waitForExpectations:@[met] timeout:kSelectionAnimationTimeout];
    [check invalidate];
}

- (NSView *)viewOfClass:(Class)viewClass outsideScrollView:(NSView *)root {
    if ([root isKindOfClass:NSScrollView.class]) return nil;
    if ([root isKindOfClass:viewClass]) return root;
    for (NSView *child in root.subviews) {
        let found = [self viewOfClass:viewClass outsideScrollView:child];
        if (found) return found;
    }
    return nil;
}

- (LWAirPlayReceiver *)receiverWithID:(NSString *)identifier {
    return [[LWAirPlayReceiver alloc] initWithIdentifier:identifier name:identifier
                                                  host:@"test.invalid" port:7000 model:@"One"
                                          manufacturer:@"Sonos"];
}

- (NSView *)speakerRowAtIndex:(NSInteger)index inPopover:(LWPlayerAirPlayPopoverController *)popover {
    let scrolling = (NSTableView *)[popover valueForKey:@"tableView"];
    return [popover tableView:scrolling viewForTableColumn:nil row:index];
}

- (NSRect)frameOfView:(NSView *)view inRoot:(NSView *)root {
    return [root convertRect:view.bounds fromView:view];
}

- (void)testAConnectingSpeakerStaysUnselectedUntilTheRequestCompletes {
    let receiver = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.chosenReceivers = @[];

    XCTAssertEqualObjects([popover beginSelectionChangeForReceiver:receiver], (@[receiver]));
    XCTAssertEqual(popover.chosenReceivers.count, 0);
    XCTAssertEqualObjects(popover.pendingReceiverIdentifier, receiver.identifier);

    popover.chosenReceivers = @[receiver];
    XCTAssertNil(popover.pendingReceiverIdentifier);
}

- (void)testModelSubtitleRemainsReadableUntilTheCompleteAirPlayDescriptionArrives {
    let partial = [[LWAirPlayReceiver alloc] initWithIdentifier:@"sonos-one" name:@"Esszimmer"
                                                     host:@"test.invalid" port:7000 model:@"One"
                                             manufacturer:@"" fullyDescribed:NO];
    let complete = [[LWAirPlayReceiver alloc] initWithIdentifier:@"sonos-one" name:@"Esszimmer"
                                                      host:@"test.invalid" port:7000 model:@"One"
                                              manufacturer:@"Sonos" fullyDescribed:YES];
    let popover = LWPlayerAirPlayPopoverController.new;
    (void)popover.view;

    [popover adoptReceivers:@[partial]];
    XCTAssertEqualObjects([popover productNameForRow:1], @"One",
                          @"a missing second service must not leave the model subtitle blank");

    [popover adoptReceivers:@[complete]];
    XCTAssertEqualObjects([popover productNameForRow:1], @"Sonos One");
}

- (void)testModelSubtitleUsesTheResolvedDescriptionFromAirplayKit {
    let receiver = [[LWAirPlayReceiver alloc] initWithIdentifier:@"bookshelf" name:@"Büro"
                                                      host:@"test.invalid" port:7000 model:@"Bookshelf"
                                              manufacturer:@"Sonos"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.productNames = @{ @"bookshelf": @"SYMFONISK Bookshelf" };
    popover.receivers = @[receiver];

    XCTAssertEqualObjects([popover productNameForRow:1], @"SYMFONISK Bookshelf");
}

- (void)testNativeCheckboxRequestsAReceiverOnceAndWaitsForConfirmation {
    let receiver = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[receiver];
    (void)popover.view;

    __block NSUInteger requests = 0;
    __block NSArray<LWAirPlayReceiver *> *requested = nil;
    popover.receiversChangeHandler = ^(NSArray<LWAirPlayReceiver *> *receivers) {
        requests++;
        requested = receivers;
    };

    let row = [self speakerRowAtIndex:0 inPopover:popover];
    let checkbox = (NSButton *)[row.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;
    XCTAssertNotNil(checkbox);
    XCTAssertEqual(checkbox.state, NSControlStateValueOff);

    [checkbox performClick:nil];
    XCTAssertEqual(requests, 1);
    XCTAssertEqualObjects(requested, (@[receiver]));
    XCTAssertEqual(popover.chosenReceivers.count, 0);

    let pending = [self speakerRowAtIndex:0 inPopover:popover];
    XCTAssertEqual([[pending.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSProgressIndicator.class];
        }]] count], 1);
    XCTAssertEqual([[pending.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]] count], 0);

    popover.chosenReceivers = @[receiver];
    let connected = [self speakerRowAtIndex:0 inPopover:popover];
    let connectedCheckbox = (NSButton *)[connected.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;
    XCTAssertEqual(connectedCheckbox.state, NSControlStateValueOn);
}

- (void)testThisMacCheckboxRequestsLocalOutputFromASelectedSpeaker {
    let receiver = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[receiver];
    popover.chosenReceivers = @[receiver];
    (void)popover.view;

    __block NSUInteger requests = 0;
    __block NSArray<LWAirPlayReceiver *> *requested = nil;
    popover.receiversChangeHandler = ^(NSArray<LWAirPlayReceiver *> *receivers) {
        requests++;
        requested = receivers;
    };

    let table = (NSTableView *)[popover valueForKey:@"macTableView"];
    let row = [popover tableView:table viewForTableColumn:nil row:0];
    let checkbox = (NSButton *)[row.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;
    XCTAssertNotNil(checkbox);
    XCTAssertEqual(checkbox.state, NSControlStateValueOff);

    [checkbox performClick:nil];
    XCTAssertEqual(requests, 1);
    XCTAssertEqualObjects(requested, (@[]));
    XCTAssertEqualObjects(popover.chosenReceivers, (@[receiver]));

    popover.chosenReceivers = @[];
    let localRow = [popover tableView:table viewForTableColumn:nil row:0];
    let localCheckbox = (NSButton *)[localRow.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;
    XCTAssertEqual(localCheckbox.state, NSControlStateValueOn);
}

- (void)testSelectedSpeakersGetVolumeRowsAndTwoSpeakersGetAGroupControl {
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second];
    popover.chosenReceivers = @[first];
    (void)popover.view;
    NSTableView *table = (NSTableView *)[popover valueForKey:@"tableView"];
    XCTAssertEqual([popover numberOfRowsInTableView:table], 2);
    XCTAssertGreaterThan([popover tableView:table heightOfRow:0], 48.0);

    popover.chosenReceivers = @[first, second];
    XCTAssertEqual([popover numberOfRowsInTableView:table], 2);
    let groupSlider = [self viewOfClass:LWPlayerVolumeSlider.class outsideScrollView:popover.view];
    XCTAssertNotNil(groupSlider, @"the group control must stay outside the scrolling list");
}

- (void)testMacAndGroupVolumeStayAboveTheSpeakerScrollView {
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[ [self receiverWithID:@"first"], [self receiverWithID:@"second"] ];
    let root = popover.view;
    let scrolling = (NSTableView *)[popover valueForKey:@"tableView"];
    let pinned = (NSTableView *)[self viewOfClass:NSTableView.class outsideScrollView:root];
    let scroll = (NSScrollView *)[popover valueForKey:@"scrollView"];
    let footer = (NSView *)[popover valueForKey:@"groupFooter"];

    XCTAssertNotNil(pinned);
    XCTAssertEqual([popover numberOfRowsInTableView:pinned], 1);
    XCTAssertEqual([popover numberOfRowsInTableView:scrolling], 2);
    [popover updateListHeight];
    root.frame = NSMakeRect(0, 0, root.fittingSize.width, root.fittingSize.height);
    [root layoutSubtreeIfNeeded];
    let mac = (NSTableCellView *)[pinned viewAtColumn:0 row:0 makeIfNecessary:YES];
    let firstSpeaker = (NSTableCellView *)[scrolling viewAtColumn:0 row:0 makeIfNecessary:YES];
    XCTAssertEqualObjects(mac.textField.stringValue, @"This Mac");
    XCTAssertEqualObjects(firstSpeaker.textField.stringValue, @"first");
    XCTAssertFalse(NSIsEmptyRect(NSIntersectionRect([scrolling rectOfRow:0],
                                                    scroll.documentVisibleRect)),
                   @"the first speaker must be visible inside the scrolling viewport");
    XCTAssertFalse([pinned isDescendantOf:scroll]);
    XCTAssertFalse([footer isDescendantOf:scroll]);
    XCTAssertEqualWithAccuracy(NSMaxY(scroll.frame), NSMinY(pinned.superview.frame), 0.1);

    popover.chosenReceivers = popover.receivers;
    root.frame = NSMakeRect(0, 0, root.fittingSize.width, root.fittingSize.height);
    [root layoutSubtreeIfNeeded];
    XCTAssertTrue([footer isDescendantOf:pinned.superview]);
    XCTAssertEqualWithAccuracy(NSHeight(pinned.superview.frame), 48.0 + 66.0, 0.1);
    XCTAssertEqualWithAccuracy(NSMaxY(scroll.frame), NSMinY(pinned.superview.frame), 0.1);
}

- (void)testMacSpeakerAndGroupControlsShareTheirColumnsWithoutASeparator {
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second];
    popover.chosenReceivers = @[first, second];
    let root = popover.view;
    [popover updateListHeight];
    root.frame = NSMakeRect(0, 0, root.fittingSize.width, root.fittingSize.height);
    [root layoutSubtreeIfNeeded];

    let macTable = (NSTableView *)[popover valueForKey:@"macTableView"];
    let speakerTable = (NSTableView *)[popover valueForKey:@"tableView"];
    let mac = (NSTableCellView *)[macTable viewAtColumn:0 row:0 makeIfNecessary:YES];
    let speaker = (NSTableCellView *)[speakerTable viewAtColumn:0 row:0 makeIfNecessary:YES];
    let macCheckbox = (NSButton *)[mac.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;
    let speakerCheckbox = (NSButton *)[speaker.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;
    let speakerSlider = (LWPlayerVolumeSlider *)[popover valueForKeyPath:@"visibleSpeakerSliders.first"];
    let groupSlider = (LWPlayerVolumeSlider *)[popover valueForKey:@"visibleGroupSlider"];
    let groupTitle = (NSTextField *)groupSlider.superview.subviews.firstObject;
    let speakerPercentage = (NSTextField *)[popover valueForKeyPath:@"visibleSpeakerVolumeLabels.first"];
    let groupPercentage = (NSTextField *)[popover valueForKey:@"visibleGroupVolumeLabel"];
    let footer = (NSView *)[popover valueForKey:@"groupFooter"];

    XCTAssertNotNil(mac);
    XCTAssertNotNil(speaker);
    XCTAssertNotNil(macCheckbox);
    XCTAssertNotNil(speakerCheckbox);
    XCTAssertNotNil(speakerSlider);
    XCTAssertNotNil(groupSlider);
    XCTAssertEqualWithAccuracy(NSMinX([self frameOfView:mac.textField inRoot:root]),
                               NSMinX([self frameOfView:speaker.textField inRoot:root]), 0.5);
    XCTAssertEqualWithAccuracy(NSMidX([self frameOfView:macCheckbox inRoot:root]),
                               NSMidX([self frameOfView:speakerCheckbox inRoot:root]), 0.5);
    XCTAssertEqualWithAccuracy(NSMinX([self frameOfView:groupTitle inRoot:root]),
                               NSMinX([self frameOfView:speaker.textField inRoot:root]), 0.5);
    XCTAssertEqualWithAccuracy(NSMinX([self frameOfView:groupSlider inRoot:root]),
                               NSMinX([self frameOfView:speakerSlider inRoot:root]), 0.5);
    XCTAssertEqualWithAccuracy(NSMaxX([self frameOfView:groupSlider inRoot:root]),
                               NSMaxX([self frameOfView:speakerSlider inRoot:root]), 0.5);
    XCTAssertEqualWithAccuracy(NSMaxX([self frameOfView:groupPercentage inRoot:root]),
                               NSMaxX([self frameOfView:speakerPercentage inRoot:root]), 0.5);
    XCTAssertEqual(footer.subviews.count, 1, @"the group control must have no separator above it");
}

- (void)testSpeakerVolumeControlsRemainVisibleWhileDisconnectAnimationStarts {
    [self reduceMotion:NO];
    let receiver = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[receiver];
    popover.chosenReceivers = @[receiver];
    (void)popover.view;
    [popover updateListHeight];
    let window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 352, 200)
                                            styleMask:NSWindowStyleMaskBorderless
                                              backing:NSBackingStoreBuffered defer:NO];
    window.contentView = popover.view;
    let table = (NSTableView *)[popover valueForKey:@"tableView"];
    (void)[table viewAtColumn:0 row:0 makeIfNecessary:YES];
    let slider = (LWPlayerVolumeSlider *)[popover valueForKeyPath:@"visibleSpeakerSliders.first"];
    XCTAssertNotNil(slider);

    popover.chosenReceivers = @[];

    XCTAssertTrue([slider isDescendantOf:popover.view], @"the old control must fade before its cell is replaced");
    XCTAssertNotNil([slider.layer animationForKey:@"speakerVolumeExit"]);
    XCTAssertEqual([popover tableView:table heightOfRow:0], 48.0);

    [self waitUntil:^BOOL { return ![slider isDescendantOf:popover.view]; }
        description:@"speaker volume disappears after its fade"];
    XCTAssertNil([popover valueForKeyPath:@"visibleSpeakerSliders.first"]);
}

- (void)testSpeakerAndGroupVolumeControlsAnimateWhenSelectionAppearsAndDisappears {
    [self reduceMotion:NO];
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second];
    (void)popover.view;
    [popover updateListHeight];
    let window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 352, 250)
                                            styleMask:NSWindowStyleMaskBorderless
                                              backing:NSBackingStoreBuffered defer:NO];
    window.contentView = popover.view;
    let table = (NSTableView *)[popover valueForKey:@"tableView"];

    popover.chosenReceivers = @[first];
    (void)[table viewAtColumn:0 row:0 makeIfNecessary:YES];
    let slider = (LWPlayerVolumeSlider *)[popover valueForKeyPath:@"visibleSpeakerSliders.first"];
    XCTAssertNotNil([slider.layer animationForKey:@"speakerVolumeEntrance"]);

    popover.chosenReceivers = @[first, second];
    let footer = (NSView *)[popover valueForKey:@"groupFooter"];
    XCTAssertFalse(footer.hidden);
    XCTAssertNotNil([footer.layer animationForKey:@"groupEntrance"]);

    popover.chosenReceivers = @[first];
    XCTAssertFalse(footer.hidden, @"the group control must stay visible while it fades out");
    XCTAssertNotNil([footer.layer animationForKey:@"groupExit"]);

    [self waitUntil:^BOOL { return footer.hidden; } description:@"group volume disappears after its fade"];
}

- (void)testThisMacUsesTheSystemImageForItsActualModel {
    size_t length = 0;
    XCTAssertEqual(sysctlbyname("hw.model", NULL, &length, NULL, 0), 0);
    char model[length];
    XCTAssertEqual(sysctlbyname("hw.model", model, &length, NULL, 0), 0);
    let type = [UTType typeWithTag:@(model) tagClass:@"com.apple.device-model-code" conformingToType:nil];
    let popover = LWPlayerAirPlayPopoverController.new;
    (void)popover.view;
    let pinned = (NSTableView *)[self viewOfClass:NSTableView.class outsideScrollView:popover.view];
    // macOS has no image of a virtual machine such as GitHub's runners. The row then shows a tinted symbol.
    if (!type.isDeclared) {
        let mac = (NSTableCellView *)[popover tableView:pinned viewForTableColumn:nil row:0];
        XCTAssertNotNil(mac.imageView.image);
        XCTAssertEqualObjects(mac.imageView.contentTintColor, NSColor.secondaryLabelColor);
        return;
    }
    XCTAssertNotNil([NSWorkspace.sharedWorkspace iconForContentType:type]);
    /// macOS loads the sizes of a system icon over time, so two early requests can differ.
    [self waitUntil:^BOOL {
        let mac = (NSTableCellView *)[popover tableView:pinned viewForTableColumn:nil row:0];
        let expected = [NSWorkspace.sharedWorkspace iconForContentType:type];
        return !mac.imageView.contentTintColor && [mac.imageView.image.TIFFRepresentation isEqual:expected.TIFFRepresentation];
    } description:@"this Mac shows the untinted system image for its model"];
}

- (void)testOnlyEightSpeakerRowsFitAndHiddenGroupVolumeTakesNoSpace {
    let popover = LWPlayerAirPlayPopoverController.new;
    NSMutableArray<LWAirPlayReceiver *> *receivers = NSMutableArray.new;
    for (NSUInteger index = 0; index < 9; index++) {
        [receivers addObject:[self receiverWithID:[NSString stringWithFormat:@"speaker-%lu", (unsigned long)index]]];
    }
    popover.receivers = receivers;
    (void)popover.view;
    [popover updateListHeight];

    let scroll = (NSScrollView *)[popover valueForKey:@"scrollView"];
    let groupFooter = (NSView *)[popover valueForKey:@"groupFooter"];
    let height = (NSLayoutConstraint *)[popover valueForKey:@"listHeight"];
    let footerHeight = (NSLayoutConstraint *)[popover valueForKey:@"footerHeight"];
    XCTAssertEqualWithAccuracy(height.constant, 8.0 * 48.0, 0.1);
    popover.view.frame = NSMakeRect(0, 0, 340, popover.view.fittingSize.height);
    [popover.view layoutSubtreeIfNeeded];
    let scrolling = (NSTableView *)[popover valueForKey:@"tableView"];
    XCTAssertFalse(NSIsEmptyRect(NSIntersectionRect([scrolling rectOfRow:7],
                                                     scroll.documentVisibleRect)),
                   @"the eighth speaker must be visible inside the viewport");
    XCTAssertTrue(NSIsEmptyRect(NSIntersectionRect([scrolling rectOfRow:8],
                                                    scroll.documentVisibleRect)),
                  @"a ninth speaker must be entirely outside the eight-row viewport");
    XCTAssertTrue(groupFooter.hidden);
    XCTAssertEqual(footerHeight.constant, 0.0);
    XCTAssertEqualWithAccuracy(popover.view.fittingSize.height, height.constant + 48.0 + 6.0, 0.1,
                               @"a hidden group footer must reserve no height");
    XCTAssertTrue([scroll isDescendantOf:popover.view]);

    popover.chosenReceivers = @[receivers[0], receivers[1]];
    XCTAssertFalse(groupFooter.hidden);
    XCTAssertEqual(footerHeight.constant, 66.0);
    XCTAssertEqualWithAccuracy(popover.view.fittingSize.height,
                               height.constant + footerHeight.constant + 48.0 + 6.0, 0.1);
}

- (void)testSpinnerAndCheckboxShareTheSameHorizontalCenter {
    let receiver = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[receiver];
    (void)popover.view;

    let checkboxRow = [self speakerRowAtIndex:0 inPopover:popover];
    checkboxRow.frame = NSMakeRect(0, 0, 340, 48);
    [checkboxRow layoutSubtreeIfNeeded];
    let checkbox = (NSButton *)[checkboxRow.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;

    [popover beginSelectionChangeForReceiver:receiver];
    let pendingRow = [self speakerRowAtIndex:0 inPopover:popover];
    pendingRow.frame = NSMakeRect(0, 0, 340, 48);
    [pendingRow layoutSubtreeIfNeeded];
    let spinner = (NSProgressIndicator *)[pendingRow.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSProgressIndicator.class];
        }]].firstObject;

    XCTAssertNotNil(checkbox);
    XCTAssertNotNil(spinner);
    XCTAssertLessThanOrEqual(NSWidth(checkbox.frame), 20.0);
    XCTAssertLessThanOrEqual(NSWidth(spinner.frame), 20.0);
    XCTAssertEqualWithAccuracy(NSMidX(checkbox.frame), NSMidX(spinner.frame), 1.0);
}

- (void)testConnectedSpeakerCheckboxIsCenteredOnNameAndModelTogether {
    let receiver = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[receiver];
    popover.chosenReceivers = @[receiver];
    let root = popover.view;
    [popover updateListHeight];
    root.frame = NSMakeRect(0, 0, 340, root.fittingSize.height);
    [root layoutSubtreeIfNeeded];

    let row = (NSTableCellView *)[self speakerRowAtIndex:0 inPopover:popover];
    [row layoutSubtreeIfNeeded];
    let checkbox = (NSButton *)[row.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;
    let model = (NSTextField *)[row.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSTextField.class] &&
                   [((NSTextField *)view).stringValue isEqualToString:@"Sonos One"];
        }]].firstObject;

    XCTAssertNotNil(checkbox);
    XCTAssertNotNil(model);
    XCTAssertEqualWithAccuracy(NSMidY(checkbox.frame),
                               NSMidY(NSUnionRect(row.textField.frame, model.frame)), 0.5);
}

- (void)testAirPlayPopoverControlsDoNotDrawFocusRings {
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second];
    popover.chosenReceivers = @[first, second];
    (void)popover.view;

    let scrolling = (NSTableView *)[popover valueForKey:@"tableView"];
    let pinned = (NSTableView *)[popover valueForKey:@"macTableView"];
    let scrollView = (NSScrollView *)[popover valueForKey:@"scrollView"];
    let speaker = [self speakerRowAtIndex:0 inPopover:popover];
    let speakerSlider = (LWPlayerVolumeSlider *)[speaker.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:LWPlayerVolumeSlider.class];
        }]].firstObject;
    let groupSlider = (LWPlayerVolumeSlider *)[popover valueForKey:@"visibleGroupSlider"];
    let checkbox = (NSButton *)[speaker.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSButton.class];
        }]].firstObject;

    XCTAssertEqual(pinned.focusRingType, NSFocusRingTypeNone);
    XCTAssertEqual(scrolling.focusRingType, NSFocusRingTypeNone);
    XCTAssertEqual(scrollView.focusRingType, NSFocusRingTypeNone);
    XCTAssertNotNil(checkbox);
    XCTAssertEqual(checkbox.focusRingType, NSFocusRingTypeNone);
    XCTAssertNotNil(speakerSlider);
    XCTAssertEqual(speakerSlider.focusRingType, NSFocusRingTypeNone);
    XCTAssertNotNil(groupSlider);
    XCTAssertEqual(groupSlider.focusRingType, NSFocusRingTypeNone);
}

- (void)testAConnectingRowShowsAProgressIndicatorAndConnectedRowsShowSliders {
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second];
    (void)popover.view;
    [popover beginSelectionChangeForReceiver:first];

    let pending = [self speakerRowAtIndex:0 inPopover:popover];
    XCTAssertEqual([[pending.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:NSProgressIndicator.class];
        }]] count], 1);

    popover.chosenReceivers = @[first];
    let connected = [self speakerRowAtIndex:0 inPopover:popover];
    XCTAssertEqual([[connected.subviews filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) {
            return [view isKindOfClass:LWPlayerVolumeSlider.class];
        }]] count], 1);

    popover.chosenReceivers = @[first, second];
    XCTAssertNotNil([self viewOfClass:LWPlayerVolumeSlider.class outsideScrollView:popover.view]);
}

- (void)testSpeakerAndGroupSlidersShowPercentagesAndSendTheirOwnChanges {
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second];
    popover.chosenReceivers = @[first, second];
    popover.speakerVolumes = @{ @"first": @0.3f, @"second": @0.7f };
    popover.groupVolume = @0.5f;
    (void)popover.view;

    __block NSString *changedIdentifier = @"unchanged";
    __block float changedVolume = -1.0f;
    @weakify(popover);
    popover.volumeChangeHandler = ^(NSString *identifier, float volume, void (^completion)(NSError *)) {
        @strongify(popover);
        changedIdentifier = identifier;
        changedVolume = volume;
        if (identifier) {
            NSMutableDictionary<NSString *, NSNumber *> *volumes = [popover.speakerVolumes mutableCopy];
            volumes[identifier] = @(volume);
            popover.speakerVolumes = volumes;
        } else {
            popover.groupVolume = @(volume);
        }
        completion(nil);
    };

    let speaker = [self speakerRowAtIndex:0 inPopover:popover];
    let speakerLabel = (NSTextField *)[popover valueForKeyPath:@"visibleSpeakerVolumeLabels.first"];
    let speakerSlider = (LWPlayerVolumeSlider *)[popover valueForKeyPath:@"visibleSpeakerSliders.first"];
    XCTAssertNotNil(speaker);
    XCTAssertTrue(speakerSlider.isContinuous);
    XCTAssertEqualObjects(speakerLabel.stringValue, @"30%");
    speakerSlider.floatValue = 0.4f;
    speakerSlider.actionHandler(speakerSlider);
    XCTAssertEqualObjects(changedIdentifier, @"first");
    XCTAssertEqualWithAccuracy(changedVolume, 0.4f, 0.001f);
    XCTAssertEqualObjects(speakerLabel.stringValue, @"40%");

    let group = [self viewOfClass:LWPlayerVolumeSlider.class outsideScrollView:popover.view];
    let groupLabel = (NSTextField *)[popover valueForKey:@"visibleGroupVolumeLabel"];
    let groupSlider = (LWPlayerVolumeSlider *)[popover valueForKey:@"visibleGroupSlider"];
    XCTAssertNotNil(group);
    XCTAssertTrue(groupSlider.isContinuous);
    XCTAssertEqualObjects(groupLabel.stringValue, @"50%");
    groupSlider.floatValue = 0.6f;
    groupSlider.actionHandler(groupSlider);
    XCTAssertNil(changedIdentifier);
    XCTAssertEqualWithAccuracy(changedVolume, 0.6f, 0.001f);
    XCTAssertEqualObjects(groupLabel.stringValue, @"60%");
}

- (void)testAirPlaySliderSendsIntermediateValuesBeforeTrackingEnds {
    let first = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first];
    popover.chosenReceivers = @[first];
    popover.speakerVolumes = @{ @"first": @0.5f };
    (void)popover.view;
    (void)[self speakerRowAtIndex:0 inPopover:popover];
    let slider = (LWPlayerVolumeSlider *)[popover valueForKeyPath:@"visibleSpeakerSliders.first"];
    NSMutableArray<NSNumber *> *sent = NSMutableArray.new;
    popover.volumeChangeHandler = ^(NSString *identifier, float volume, void (^completion)(NSError *)) {
        [sent addObject:@(volume)];
        completion(nil);
    };

    slider.floatValue = 0.3f;
    [slider sendAction:slider.action to:slider.target];
    XCTAssertEqual(sent.count, 1, @"the first drag value must be sent before the next event");

    slider.floatValue = 0.7f;
    [slider sendAction:slider.action to:slider.target];
    XCTAssertEqual(sent.count, 2);
    if (sent.count == 2) {
        XCTAssertEqualWithAccuracy(sent[0].floatValue, 0.3f, 0.001f);
        XCTAssertEqualWithAccuracy(sent[1].floatValue, 0.7f, 0.001f);
    }
}

- (void)testLiveVolumeCoalescesToTheLatestValueAndIgnoresStaleFeedback {
    let first = [self receiverWithID:@"first"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first];
    popover.chosenReceivers = @[first];
    popover.speakerVolumes = @{ @"first": @0.5f };
    (void)popover.view;
    (void)[self speakerRowAtIndex:0 inPopover:popover];
    let slider = (LWPlayerVolumeSlider *)[popover valueForKeyPath:@"visibleSpeakerSliders.first"];
    NSMutableArray<NSNumber *> *sent = NSMutableArray.new;
    NSMutableArray *completions = NSMutableArray.new;
    popover.volumeChangeHandler = ^(NSString *identifier, float volume, void (^completion)(NSError *)) {
        XCTAssertEqualObjects(identifier, @"first");
        [sent addObject:@(volume)];
        [completions addObject:[completion copy]];
    };

    for (NSNumber *level in @[ @0.2f, @0.4f, @0.8f ]) {
        slider.floatValue = level.floatValue;
        slider.actionHandler(slider);
    }
    XCTAssertEqual(sent.count, 1, @"network requests must not pile up while a speaker is busy");
    popover.speakerVolumes = @{ @"first": @0.2f };
    XCTAssertEqualWithAccuracy(slider.floatValue, 0.8f, 0.001f, @"old feedback must not rewind the knob");

    if (completions.count > 0) ((void (^)(NSError *))completions[0])(nil);
    XCTAssertEqual(sent.count, 2, @"the latest drag value must be sent after the first request finishes");
    if (sent.count > 1) XCTAssertEqualWithAccuracy(sent[1].floatValue, 0.8f, 0.001f);
    popover.speakerVolumes = @{ @"first": @0.8f };
    if (completions.count > 1) ((void (^)(NSError *))completions[1])(nil);
    XCTAssertEqualWithAccuracy(slider.floatValue, 0.8f, 0.001f);
}

- (void)testGroupVolumeSendsItsLatestValueAndRestoresConfirmedLevelAfterFailure {
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second];
    popover.chosenReceivers = @[first, second];
    popover.groupVolume = @0.5f;
    (void)popover.view;
    let slider = (LWPlayerVolumeSlider *)[popover valueForKey:@"visibleGroupSlider"];
    NSMutableArray<NSNumber *> *sent = NSMutableArray.new;
    NSMutableArray *completions = NSMutableArray.new;
    popover.volumeChangeHandler = ^(NSString *identifier, float volume, void (^completion)(NSError *)) {
        XCTAssertNil(identifier);
        [sent addObject:@(volume)];
        [completions addObject:[completion copy]];
    };

    slider.floatValue = 0.2f;
    slider.actionHandler(slider);
    slider.floatValue = 0.7f;
    slider.actionHandler(slider);
    XCTAssertEqual(sent.count, 1);
    if (completions.count > 0) ((void (^)(NSError *))completions[0])(nil);
    XCTAssertEqual(sent.count, 2);
    if (sent.count > 1) XCTAssertEqualWithAccuracy(sent[1].floatValue, 0.7f, 0.001f);

    let error = [NSError errorWithDomain:@"Test" code:1 userInfo:nil];
    if (completions.count > 1) ((void (^)(NSError *))completions[1])(error);
    XCTAssertEqualWithAccuracy(slider.floatValue, 0.5f, 0.001f);
    XCTAssertEqualObjects(((NSTextField *)[popover valueForKey:@"visibleGroupVolumeLabel"]).stringValue, @"50%");
}

- (void)testGroupVolumeIsResentAfterMembershipChangesEvenAtTheSameLevel {
    let first = [self receiverWithID:@"first"];
    let second = [self receiverWithID:@"second"];
    let third = [self receiverWithID:@"third"];
    let popover = LWPlayerAirPlayPopoverController.new;
    popover.receivers = @[first, second, third];
    popover.chosenReceivers = @[first, second];
    popover.groupVolume = @0.5f;
    (void)popover.view;
    let slider = (LWPlayerVolumeSlider *)[popover valueForKey:@"visibleGroupSlider"];
    NSMutableArray<NSNumber *> *sent = NSMutableArray.new;
    NSMutableArray *completions = NSMutableArray.new;
    popover.volumeChangeHandler = ^(NSString *identifier, float volume, void (^completion)(NSError *)) {
        XCTAssertNil(identifier);
        [sent addObject:@(volume)];
        [completions addObject:[completion copy]];
    };

    slider.floatValue = 0.3f;
    slider.actionHandler(slider);
    popover.chosenReceivers = @[first, second, third];
    slider.floatValue = 0.3f;
    slider.actionHandler(slider);
    XCTAssertEqual(sent.count, 1);
    if (completions.count > 0) ((void (^)(NSError *))completions[0])(nil);
    XCTAssertEqual(sent.count, 2, @"the new group must receive its own volume request");
    if (completions.count > 1) ((void (^)(NSError *))completions[1])(nil);
}

- (void)testSelectingAndLeavingSpeakersKeepsTheOthersInTheGroup {
    let first = [[LWAirPlayReceiver alloc] initWithIdentifier:@"first" name:@"First"
                                                      host:@"first.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let second = [[LWAirPlayReceiver alloc] initWithIdentifier:@"second" name:@"Second"
                                                       host:@"second.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let popover = LWPlayerAirPlayPopoverController.new;

    popover.chosenReceivers = @[first];
    XCTAssertEqualObjects([popover selectionAfterTogglingReceiver:second], (@[first, second]));

    popover.chosenReceivers = @[first, second];
    XCTAssertEqualObjects([popover selectionAfterTogglingReceiver:first], (@[second]));
    XCTAssertEqualObjects([popover selectionAfterTogglingReceiver:nil], (@[]));
}

- (void)testAReceiverLostByTheGroupLeavesTheOtherReceiverSelected {
    let first = [[LWAirPlayReceiver alloc] initWithIdentifier:@"first" name:@"First"
                                                      host:@"first.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let second = [[LWAirPlayReceiver alloc] initWithIdentifier:@"second" name:@"Second"
                                                       host:@"second.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let output = [[LWAirPlayOutput alloc] initWithReceivers:@[first, second] senderName:@"Tests"];

    XCTAssertEqualObjects([output removeMissingReceiversFromIdentifiers:[NSSet setWithObject:@"second"]],
                          (@[@"first"]));
    XCTAssertEqualObjects(output.receivers, (@[second]));
}

@end

@implementation LWAirPlayOutputConversionTests

- (void)testCVolumeMemoryDefaultsToOffAndCanBeEnabledWithoutCreatingAFile {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"Playable-volume-memory-%@", NSUUID.UUID.UUIDString]];
    let file = [folder stringByAppendingPathComponent:@"volumes.json"];
    PAResult result = PAResultInternal;
    PAVolumeMemory *memory = pa_volume_memory_open(file.UTF8String, false, &result);
    XCTAssertNotEqual(memory, NULL);
    XCTAssertEqual(result, PAResultOK);
    XCTAssertFalse(pa_volume_memory_is_enabled(memory));
    pa_volume_memory_set_enabled(memory, true);
    XCTAssertTrue(pa_volume_memory_is_enabled(memory));
    XCTAssertEqual(pa_volume_memory_last_error(memory, NULL, 0), 0);
    XCTAssertFalse([NSFileManager.defaultManager fileExistsAtPath:file]);
    pa_volume_memory_close(memory);
}

- (void)testCVolumeMemoryRejectsCorruptFileWithoutReplacingIt {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"Playable-volume-memory-%@", NSUUID.UUID.UUIDString]];
    XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder
                                            withIntermediateDirectories:YES attributes:nil error:nil]);
    @try {
        let file = [folder stringByAppendingPathComponent:@"volumes.json"];
        let corrupt = [@"not-json" dataUsingEncoding:NSUTF8StringEncoding];
        XCTAssertTrue([corrupt writeToFile:file atomically:YES]);
        PAResult result = PAResultOK;
        PAVolumeMemory *memory = pa_volume_memory_open(file.UTF8String, true, &result);
        XCTAssertEqual(memory, NULL);
        XCTAssertEqual(result, PAResultInternal);
        XCTAssertEqualObjects([NSData dataWithContentsOfFile:file], corrupt);
    } @finally {
        [NSFileManager.defaultManager removeItemAtPath:folder error:nil];
    }
}

- (void)setUp {
    [super setUp];

    // No group is opened, because converting does not need one. Nothing here
    // reaches the network.
    let receiver = [[LWAirPlayReceiver alloc] initWithIdentifier:@"test"
                                                            name:@"Test"
                                                            host:@"test.invalid"
                                                            port:7000
                                                           model:@"Test"
                                                    manufacturer:@"Test"];
    self.output = [[LWAirPlayOutput alloc] initWithReceiver:receiver senderName:@"Tests"];
}

// MARK: - Building the input the tap would produce

/// A buffer in the shape a player node's tap hands over: float, split by channel.
- (AVAudioPCMBuffer *)floatBufferAtRate:(double)rate
                               channels:(AVAudioChannelCount)channels
                                 frames:(AVAudioFrameCount)frames
                                 filler:(float (^)(AVAudioChannelCount channel, AVAudioFrameCount frame))filler {
    let format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:channels];
    let buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:frames];
    buffer.frameLength = frames;

    for (AVAudioChannelCount channel = 0; channel < channels; channel++) {
        for (AVAudioFrameCount frame = 0; frame < frames; frame++) {
            buffer.floatChannelData[channel][frame] = filler(channel, frame);
        }
    }

    return buffer;
}

// MARK: - What comes out

- (void)testTheResultIsAlwaysInterleavedSixteenBitStereoAtTheRateAirPlayCarries {
    let buffer = [self floatBufferAtRate:48000 channels:2 frames:480 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return 0.0f;
    }];

    let converted = [self.output convertBuffer:buffer];

    XCTAssertEqual(converted.format.sampleRate, (double)PA_SAMPLE_RATE);
    XCTAssertEqual(converted.format.channelCount, (AVAudioChannelCount)PA_CHANNELS);
    XCTAssertEqual(converted.format.commonFormat, AVAudioPCMFormatInt16);
    XCTAssertTrue(converted.format.isInterleaved);
    XCTAssertNotEqual(converted.int16ChannelData, NULL);
}

- (void)testTheTwoChannelsStayApartAndLandAlternating {
    // Left at a quarter of full scale and right at the negative half, constant,
    // so a swap or a fold to mono is visible in the first two samples.
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:64 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return (channel == 0) ? 0.25f : -0.5f;
    }];

    let converted = [self.output convertBuffer:buffer];
    XCTAssertEqual(converted.frameLength, (AVAudioFrameCount)64);

    let samples = converted.int16ChannelData[0];

    // Interleaved, so the left channel is at even indices and the right at odd.
    for (AVAudioFrameCount frame = 0; frame < converted.frameLength; frame++) {
        XCTAssertEqualWithAccuracy(samples[frame * 2] / (float)INT16_MAX, 0.25f, 0.001f);
        XCTAssertEqualWithAccuracy(samples[frame * 2 + 1] / (float)INT16_MAX, -0.5f, 0.001f);
    }
}

- (void)testFullScaleFloatArrivesAsFullScaleAndDoesNotWrap {
    // The failure worth catching: a sample at the top of the range coming out
    // at the bottom of it, which is a change of sign at full volume and is
    // heard as a loud crack rather than as anything quiet.
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:32 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return (frame % 2 == 0) ? 1.0f : -1.0f;
    }];

    let converted = [self.output convertBuffer:buffer];
    let samples = converted.int16ChannelData[0];

    for (AVAudioFrameCount frame = 0; frame < converted.frameLength; frame++) {
        let expected = (frame % 2 == 0) ? 1 : -1;
        XCTAssertEqual(samples[frame * 2] > 0 ? 1 : -1, expected, @"the sign turned over at frame %u", frame);
        XCTAssertGreaterThan(abs(samples[frame * 2]), INT16_MAX / 2, @"full scale came out quiet");
    }
}

- (void)testAMonoStreamReachesBothChannels {
    // Plenty of podcasts are mono, and a receiver takes stereo only.
    let buffer = [self floatBufferAtRate:44100 channels:1 frames:32 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return 0.5f;
    }];

    let converted = [self.output convertBuffer:buffer];
    XCTAssertEqual(converted.format.channelCount, (AVAudioChannelCount)2);

    let samples = converted.int16ChannelData[0];
    XCTAssertNotEqual(samples[0], 0, @"the left channel is silent");
    XCTAssertNotEqual(samples[1], 0, @"the right channel is silent");
}

- (void)testARateThatIsNotTheOneAirPlayCarriesLosesNothingOverAStream {
    // 48000 in, 44100 out, so the frame count has to fall by about eight per
    // cent and no further. A single call comes back short, because the
    // converter keeps what it has not emitted yet and hands it over on the next
    // one. Over a run of buffers that has to come out even: anything missing is
    // audio that was thrown away, and eight per cent of a stream quietly
    // disappearing is heard as roughness rather than as a gap.
    let buffers = 20;
    let framesPerBuffer = 1024;
    AVAudioFrameCount produced = 0;

    for (NSInteger index = 0; index < buffers; index++) {
        let buffer = [self floatBufferAtRate:48000 channels:2 frames:framesPerBuffer filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
            return sinf(2.0f * (float)M_PI * 440.0f * (index * framesPerBuffer + frame) / 48000.0f) * 0.5f;
        }];

        produced += [self.output convertBuffer:buffer].frameLength;
    }

    let expected = (double)(buffers * framesPerBuffer) * (double)PA_SAMPLE_RATE / 48000.0;

    // One buffer's worth of slack, which is what the converter may still be
    // holding when the last call returns.
    XCTAssertEqualWithAccuracy((double)produced, expected, framesPerBuffer);
}

- (void)testASingleCallAtTheRateAirPlayCarriesComesOutWhole {
    // No rate change, so there is nothing for the converter to hold back and a
    // buffer that comes out short is a buffer that lost samples.
    let buffer = [self floatBufferAtRate:PA_SAMPLE_RATE channels:2 frames:4096 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return sinf(2.0f * (float)M_PI * 440.0f * frame / (float)PA_SAMPLE_RATE) * 0.5f;
    }];

    XCTAssertEqual([self.output convertBuffer:buffer].frameLength, (AVAudioFrameCount)4096);
}

- (void)testAnEmptyBufferConvertsToNothingRatherThanToRubbish {
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:0 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return 0.0f;
    }];

    XCTAssertEqual([self.output convertBuffer:buffer].frameLength, (AVAudioFrameCount)0);
}

// MARK: - The level that gets reported

- (void)testThePeakOfAFloatBufferIsTheLoudestSampleWhicheverChannelItIsIn {
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:16 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        if (channel == 1 && frame == 9) return -0.75f;

        return 0.1f;
    }];

    XCTAssertEqualWithAccuracy([LWAirPlayOutput peakOfBuffer:buffer], 0.75f, 0.0001f);
}

- (void)testThePeakOfAnInterleavedSixteenBitBufferIsAFractionOfFullScale {
    let buffer = [self floatBufferAtRate:44100 channels:2 frames:16 filler:^float(AVAudioChannelCount channel, AVAudioFrameCount frame) {
        return (frame == 3) ? 0.5f : 0.0f;
    }];

    // Measured after conversion, which is what the running application reports,
    // and the two ways of reading a buffer have to agree.
    XCTAssertEqualWithAccuracy([LWAirPlayOutput peakOfBuffer:[self.output convertBuffer:buffer]], 0.5f, 0.001f);
}

- (void)testThePeakOfNothingIsNought {
    XCTAssertEqual([LWAirPlayOutput peakOfBuffer:nil], 0.0f);
}

// MARK: - The volume a caller sets

/**
 What the speaker is attenuated by for a fraction handed to the session.

 The session's own mapping, read from `Session.setVolume` in AirplayKit: the
 fraction runs linearly over the decibels RAOP carries, and nought is muted rather
 than the quietest step. Repeated here because the test asks what the speaker
 hears, and the sender is the only thing that knows it.
 */
- (double)decibelsAtTheSpeakerForSessionVolume:(float)sessionVolume {
    return sessionVolume <= 0 ? -144.0 : sessionVolume * 30.0 - 30.0;
}

- (void)testOneVolumeMeansOneAttenuationWhicheverWayTheAudioGoes {
    // The local mixer takes the volume as an amplitude, so what the speaker is
    // attenuated by has to be what that amplitude is worth in decibels. Passed on
    // unchanged, 0.3 was 21 dB over AirPlay against 10.5 dB locally, and the level
    // moved whenever somebody switched destination.
    for (NSNumber *position in @[ @1.0f, @0.7f, @0.5f, @0.3f, @0.1f, @0.05f ]) {
        let volume = position.floatValue;
        let sessionVolume = [LWAirPlayOutput sessionVolumeForVolume:volume];

        XCTAssertEqualWithAccuracy([self decibelsAtTheSpeakerForSessionVolume:sessionVolume],
                                   20.0 * log10(volume),
                                   0.01,
                                   @"the volume %.2f does not carry its own attenuation", volume);
    }
}

- (void)testFullVolumeIsNotAttenuatedAtAll {
    XCTAssertEqualWithAccuracy([LWAirPlayOutput sessionVolumeForVolume:1.0f], 1.0f, 0.0001f);
}

- (void)testAVolumeOfNoughtAsksForSilence {
    XCTAssertEqual([LWAirPlayOutput sessionVolumeForVolume:0.0f], 0.0f);
}

- (void)testAnythingQuieterThanTheProtocolCarriesArrivesAsSilence {
    // -30 dB is the bottom of the session's range, which is a volume of about
    // 0.0316. Below that there is nothing to send but silence.
    XCTAssertEqual([LWAirPlayOutput sessionVolumeForVolume:0.02f], 0.0f);
    XCTAssertGreaterThan([LWAirPlayOutput sessionVolumeForVolume:0.04f], 0.0f);
}

- (void)testObservedSpeakerVolumeUsesTheSamePercentScaleAsThePlayerSlider {
    XCTAssertEqual([LWAirPlayOutput volumeForSessionVolume:0.0f], 0.0f);
    XCTAssertEqualWithAccuracy([LWAirPlayOutput volumeForSessionVolume:1.0f], 1.0f, 0.0001f);
    for (NSNumber *position in @[ @0.05f, @0.1f, @0.3f, @0.5f, @0.7f ]) {
        let amplitude = position.floatValue;
        let sessionLevel = [LWAirPlayOutput sessionVolumeForVolume:amplitude];
        XCTAssertEqualWithAccuracy([LWAirPlayOutput volumeForSessionVolume:sessionLevel],
                                   amplitude, 0.001f);
    }
}

- (void)testTheVolumeIsBroughtIntoRangeRatherThanPassedOn {
    self.output.volume = 2.5f;
    XCTAssertEqual(self.output.volume, 1.0f);

    self.output.volume = -1.0f;
    XCTAssertEqual(self.output.volume, 0.0f);

    self.output.volume = 0.3f;
    XCTAssertEqualWithAccuracy(self.output.volume, 0.3f, 0.0001f);
}

- (void)testGroupOutputKeepsBothSelectedReceivers {
    let first = [[LWAirPlayReceiver alloc] initWithIdentifier:@"first" name:@"First"
                                                      host:@"first.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let second = [[LWAirPlayReceiver alloc] initWithIdentifier:@"second" name:@"Second"
                                                       host:@"second.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    let output = [[LWAirPlayOutput alloc] initWithReceivers:@[first, second] senderName:@"Tests"];

    XCTAssertEqual(output.receivers.count, 2);
    XCTAssertEqualObjects(output.receivers[0].identifier, @"first");
    XCTAssertEqualObjects(output.receivers[1].identifier, @"second");
}

- (void)testObservedDeviceLevelUpdatesTheSpeakerAndGroupPercentages {
    let sessionLevel = [LWAirPlayOutput sessionVolumeForVolume:0.3f];
    __block NSDictionary<NSString *, NSNumber *> *reported = nil;
    self.output.volumeChangedHandler = ^(NSDictionary<NSString *, NSNumber *> *volumes, NSNumber *groupVolume) {
        reported = volumes;
    };

    [self.output publishObservedSessionVolumes:@{ @"test": @(sessionLevel) }
                                  groupVolume:@(sessionLevel)];

    XCTAssertEqualWithAccuracy(self.output.speakerVolumes[@"test"].floatValue, 0.3f, 0.001f);
    XCTAssertEqualWithAccuracy(self.output.groupVolume.floatValue, 0.3f, 0.001f);
    XCTAssertEqualObjects(reported, self.output.speakerVolumes);
}

/// The Mac app carries German for every reason it can show.
- (void)testSpeakerFailuresAreTranslated {
    let path = [[NSBundle bundleForClass:LWAirPlayReceiver.class] pathForResource:@"de" ofType:@"lproj"];
    let german = [NSBundle bundleWithPath:path];
    XCTAssertNotNil(german);
    for (NSString *key in @[@"Could not connect to %@.", @"%@ could not be disconnected.",
                            @"%@ refused the connection. It may need a password or accept only certain devices."]) {
        XCTAssertNotEqualObjects([german localizedStringForKey:key value:key table:@"AirPlay"], key);
    }

    let speaker = [[LWAirPlayReceiver alloc] initWithIdentifier:@"a" name:@"Studio" host:@"example.invalid" port:7000 model:@"" manufacturer:@""];
    for (NSString *message in @[speaker.refusalMessage, speaker.connectionFailureMessage, speaker.removalFailureMessage]) {
        XCTAssertTrue([message containsString:@"Studio"], @"%@", message);
    }
}

@end
