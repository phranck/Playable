#import <XCTest/XCTest.h>
#import "LWAudioSettingsViewController.h"
#import "LWSoundSelectionViewController.h"

/// Records preview requests without opening files, an audio session or a device.
@interface LWSilentAudioPreview : NSObject <LWAudioSettingsPreview>
/// Simulates an output change while a preview is active.
@property (nonatomic, copy, nullable) dispatch_block_t outputDidChange;
/// One unavailable entry, or `nil` when all resources resolve.
@property (nonatomic, strong, nullable) LWAudioSettingsSound *missing;
/// Active entry, initially `nil` and cleared by a stop.
@property (nonatomic, strong, nullable) LWAudioSettingsSound *active;
/// Detects attempts to start two sounds together, initially `NO`.
@property (nonatomic) BOOL overlapped;
/// Simulate a decoder failure after a successful lookup. Defaults to `NO`.
@property (nonatomic) BOOL rejectStart;
/// Number of start requests including rejected ones. Initially zero.
@property (nonatomic) NSUInteger starts;
/// Number of explicit stops, initially zero.
@property (nonatomic) NSUInteger stops;
@end

@implementation LWSilentAudioPreview
- (BOOL)hasResourceForSound:(LWAudioSettingsSound *)sound {
    return sound != self.missing;
}

- (BOOL)startPreviewForSound:(LWAudioSettingsSound *)sound {
    self.starts++;
    if (self.active) self.overlapped = YES;
    if (self.rejectStart) return NO;
    self.active = sound;
    return YES;
}

- (void)stopPreview {
    self.stops++;
    self.active = nil;
}
@end

/**
 Locates a control without relying on the language or UIKit's private view hierarchy.
 @param root Detached view of the current page or one of its subviews.
 @param identifier Stable audio control identifier.
 @returns The matching button or `nil` if the page omits it.
 */
static UIButton *LWAudioTestButton(UIView *root, NSString *identifier) {
    if ([root isKindOfClass:UIButton.class] && [root.accessibilityIdentifier isEqualToString:identifier]) return (UIButton *)root;
    for (UIView *child in root.subviews) {
        /// The selector and its preview are siblings, each with a separate action.
        UIButton *match = LWAudioTestButton(child, identifier);
        if (match) return match;
    }
    return nil;
}

/// Each test owns a unique suite. Relaunch uses new defaults and a new settings object.
@interface LWAudioSettingsTests : XCTestCase
/// Never shared with another test or the application domain.
@property (nonatomic, copy) NSString *suite;
/// The test's first view of shared playback preferences.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// Independent preview recorder with no audio implementation.
@property (nonatomic, strong) LWSilentAudioPreview *preview;
/// Settings shared by the audience and volume assertions in this test.
@property (nonatomic, strong) LWAudioSettingsPreferences *settings;
@end

@implementation LWAudioSettingsTests

/// Every test starts with an empty domain and an idle output.
- (void)setUp {
    [super setUp];
    self.suite = [@"LWAudioSettingsTests." stringByAppendingString:NSUUID.UUID.UUIDString];
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
    self.preview = [LWSilentAudioPreview new];
    self.settings = [[LWAudioSettingsPreferences alloc] initWithDefaults:self.defaults preview:self.preview];
}

/// Remove only the test's own domain, including after assertion failures.
- (void)tearDown {
    [self.settings stopPreview];
    [self.defaults removePersistentDomainForName:self.suite];
    [super tearDown];
}

/// @returns A fresh reader of this test's persisted choices without any previous output state.
- (LWAudioSettingsPreferences *)reopenedSettings {
    return [[LWAudioSettingsPreferences alloc] initWithDefaults:[[NSUserDefaults alloc] initWithSuiteName:self.suite] preview:nil];
}

/// A new installation remembers per-podcast volume and uses the two Mac announcement defaults.
- (void)testFreshInstallationDefaults {
    XCTAssertEqual(self.settings.volumeMode, LWPlayerVolumeLevelPersistenceBehaviourPerChannel);
    XCTAssertEqual([self.defaults playerVolumeForChannelId:@"first"], kDefaultPlayerVolume);
    XCTAssertEqual([self.settings modeForScope:LWAudioScopeFollowed], LWAudioAnnouncementWithSound);
    XCTAssertEqual([self.settings modeForScope:LWAudioScopeOther], LWAudioAnnouncementSilent);
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeFollowed].name, @"Lyra");
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeOther].fileName, @"notification-sound-02");
    XCTAssertEqual(self.preview.starts, 0u);
}

/// Switching policies never copies a level between the global and per-podcast keys.
- (void)testVolumeModesPreserveIndependentLevelsAcrossRelaunch {
    [self.defaults setPlayerVolume:0.25f forChannelId:@"first"];
    [self.defaults setPlayerVolume:0.5f forChannelId:@"second"];
    self.settings.volumeMode = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    self.defaults.playerVolume = 0.875f;
    /// A later installation session must see both the mode and each exact stored float.
    NSUserDefaults *next = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
    XCTAssertEqual(next.volumeLevelPersistenceBehaviour, LWPlayerVolumeLevelPersistenceBehaviourGlobal);
    XCTAssertEqual(next.playerVolume, 0.875f);
    self.reopenedSettings.volumeMode = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    /// Read the second switch through a separate instance as well.
    NSUserDefaults *last = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
    XCTAssertEqual(last.volumeLevelPersistenceBehaviour, LWPlayerVolumeLevelPersistenceBehaviourPerChannel);
    XCTAssertEqual([last playerVolumeForChannelId:@"second"], 0.5f);
    XCTAssertEqual([last playerVolumeForChannelId:@"first"], 0.25f);
    XCTAssertEqual(last.playerVolume, 0.875f);
}

/// Only other podcasts permit suppressing all notifications. The values match Mac storage.
- (void)testAllowedModesAndLegacyFollowedSuppression {
    XCTAssertEqualObjects([self.settings modesForScope:LWAudioScopeFollowed], (@[@1, @2]));
    XCTAssertEqualObjects([self.settings modesForScope:LWAudioScopeOther], (@[@0, @1, @2]));
    [self.settings setMode:LWAudioAnnouncementNone forScope:LWAudioScopeFollowed];
    XCTAssertNil([self.defaults objectForKey:@"FollowedLiveAnnouncement"]);
    [self.defaults setInteger:0 forKey:@"FollowedLiveAnnouncement"];
    XCTAssertEqual([self.settings modeForScope:LWAudioScopeFollowed], LWAudioAnnouncementSilent);
    [self.settings setMode:LWAudioAnnouncementNone forScope:LWAudioScopeOther];
    XCTAssertEqualObjects([self.defaults objectForKey:@"OtherLiveAnnouncement"], @0);
    XCTAssertEqual([self.reopenedSettings modeForScope:LWAudioScopeOther], LWAudioAnnouncementNone);
}

/// Both audiences restore independent file names even after a silent or suppressed interval.
- (void)testModesAndTonesSurviveRelaunchAndDisabledSelection {
    [self.settings setSound:LWAudioSettingsSound.sounds.firstObject forScope:LWAudioScopeFollowed];
    [self.settings setMode:LWAudioAnnouncementWithSound forScope:LWAudioScopeOther];
    [self.settings setSound:LWAudioSettingsSound.sounds.lastObject forScope:LWAudioScopeOther];
    [self.settings setMode:LWAudioAnnouncementSilent forScope:LWAudioScopeFollowed];
    [self.settings setSound:LWAudioSettingsSound.sounds.lastObject forScope:LWAudioScopeFollowed];
    [self.settings setMode:LWAudioAnnouncementNone forScope:LWAudioScopeOther];
    [self.settings setSound:LWAudioSettingsSound.sounds.firstObject forScope:LWAudioScopeOther];
    XCTAssertEqualObjects([self.defaults stringForKey:@"NotificationSound"], @"notification-sound-12");
    XCTAssertEqualObjects([self.defaults stringForKey:@"OtherNotificationSound"], @"notification-sound-13");
    /// A new store must resolve both tones while neither can be changed.
    LWAudioSettingsPreferences *next = self.reopenedSettings;
    XCTAssertEqual([next modeForScope:LWAudioScopeFollowed], LWAudioAnnouncementSilent);
    XCTAssertEqual([next modeForScope:LWAudioScopeOther], LWAudioAnnouncementNone);
    XCTAssertEqualObjects([next soundForScope:LWAudioScopeFollowed].name, @"Titan");
    XCTAssertEqualObjects([next soundForScope:LWAudioScopeOther].name, @"Sirius");
    [next setMode:LWAudioAnnouncementWithSound forScope:LWAudioScopeOther];
    XCTAssertEqual([self.reopenedSettings modeForScope:LWAudioScopeOther], LWAudioAnnouncementWithSound);
    XCTAssertEqualObjects([self.reopenedSettings soundForScope:LWAudioScopeOther].name, @"Sirius");
    XCTAssertEqual([self.reopenedSettings modeForScope:LWAudioScopeFollowed], LWAudioAnnouncementSilent);
}

/// Unknown resource identities resolve to Lyra without overwriting the other scope.
- (void)testUnknownFileFallsBackToLyra {
    [self.defaults setObject:@"retired" forKey:@"NotificationSound"];
    [self.defaults setObject:@"quite-impressed" forKey:@"OtherNotificationSound"];
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeFollowed].name, @"Lyra");
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeOther].resourcePath, @"quite-impressed.caf");
    XCTAssertEqualObjects([self.defaults stringForKey:@"NotificationSound"], @"retired");
}

/// Every selectable tone must survive a fresh read by its unique file name without starting a preview.
- (void)testEveryToneRoundTripsByFileNameWithoutPreview {
    /// A duplicate identifier would make one of the choices unreachable after a restart.
    NSMutableSet<NSString *> *identifiers = [NSMutableSet set];
    XCTAssertEqual(LWAudioSettingsSound.sounds.count, 17u);
    for (LWAudioSettingsSound *sound in LWAudioSettingsSound.sounds) {
        [self.settings setSound:sound forScope:LWAudioScopeFollowed];
        /// Check the persisted representation independently of the preference getter.
        NSString *stored = [self.defaults stringForKey:@"NotificationSound"];
        XCTAssertGreaterThan(stored.length, 0u);
        if (!stored.length) continue;
        XCTAssertFalse([identifiers containsObject:stored], @"Duplicate sound identifier: %@", stored);
        [identifiers addObject:stored];
        /// Existing installations store a bare name even for tones in a bundle subdirectory.
        XCTAssertEqualObjects(stored, sound.resourcePath.lastPathComponent.stringByDeletingPathExtension);
        /// Reopen the suite after every choice, including the default and the root resource.
        LWAudioSettingsSound *restored = [self.reopenedSettings soundForScope:LWAudioScopeFollowed];
        XCTAssertEqualObjects(restored.name, sound.name);
        XCTAssertEqualObjects(restored.resourcePath, sound.resourcePath);
        XCTAssertNil([self.defaults objectForKey:@"OtherNotificationSound"]);
    }
    XCTAssertEqual(self.preview.starts, 0u);
}

/// Every new request stops its predecessor first, including repeated taps on the same tone.
- (void)testAllPreviewsReplaceWithoutSelecting {
    for (LWAudioSettingsSound *sound in LWAudioSettingsSound.sounds) {
        XCTAssertTrue([self.settings previewSound:sound]);
        XCTAssertEqual(self.preview.active, sound);
    }
    XCTAssertTrue([self.settings previewSound:LWAudioSettingsSound.sounds.lastObject]);
    XCTAssertFalse(self.preview.overlapped);
    XCTAssertEqual(self.preview.starts, 18u);
    XCTAssertEqual(self.preview.stops, 17u);
    XCTAssertNil([self.defaults objectForKey:@"NotificationSound"]);
    XCTAssertNil([self.defaults objectForKey:@"OtherNotificationSound"]);
}

/// An unresolved request leaves the previous preview and both saved choices alone.
- (void)testMissingResourceKeepsCurrentPreview {
    XCTAssertTrue([self.settings previewSound:LWAudioSettingsSound.sounds.firstObject]);
    self.preview.missing = LWAudioSettingsSound.sounds.lastObject;
    XCTAssertFalse([self.settings previewSound:self.preview.missing]);
    XCTAssertEqual(self.preview.active, LWAudioSettingsSound.sounds.firstObject);
    XCTAssertEqual(self.preview.starts, 1u);
    XCTAssertEqual(self.preview.stops, 0u);
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeOther].name, @"Lyra");
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeFollowed].name, @"Lyra");
}

/// A failed start must release the callback so a later valid request can succeed.
- (void)testFailedPreviewStartClearsOutputHandler {
    self.preview.rejectStart = YES;
    XCTAssertFalse([self.settings previewSound:LWAudioSettingsSound.sounds.firstObject]);
    XCTAssertNil(self.preview.active);
    XCTAssertNil(self.preview.outputDidChange);
    self.preview.rejectStart = NO;
    XCTAssertTrue([self.settings previewSound:LWAudioSettingsSound.sounds.lastObject]);
}

/// Simulate the output callback independently of any system route or real level.
- (void)testOutputChangeStopsOnlyPreviewAndPreservesVolume {
    self.defaults.playerVolume = 0.25f;
    [self.defaults setPlayerVolume:0.5f forChannelId:@"first"];
    self.settings.volumeMode = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    /// Compare the entire isolated domain to catch writes to unrelated keys.
    NSDictionary *before = [self.defaults persistentDomainForName:self.suite];
    XCTAssertTrue([self.settings previewSound:LWAudioSettingsSound.sounds.firstObject]);
    /// Hold the callback through its own removal.
    dispatch_block_t change = self.preview.outputDidChange;
    XCTAssertNotNil(change);
    if (change) change();
    XCTAssertNil(self.preview.active);
    XCTAssertNil(self.preview.outputDidChange);
    [self.settings stopPreview];
    XCTAssertEqual(self.preview.stops, 1u);
    XCTAssertEqualObjects([self.defaults persistentDomainForName:self.suite], before);
}

/// The detached navigation stack can edit a mode and push the tone list without starting audio.
- (void)testNavigationSeparatesPreviewFromToneSelection {
    /// Only the supplied test domain and silent recorder are reachable through this page.
    LWAudioSettingsViewController *page = [[LWAudioSettingsViewController alloc] initWithDefaults:self.defaults preview:self.preview];
    /// No window or application scene is needed for a synchronous push.
    UINavigationController *stack = [[UINavigationController alloc] initWithRootViewController:page];
    XCTAssertFalse(LWAudioTestButton(page.view, @"other.sound").enabled);
    XCTAssertTrue(LWAudioTestButton(page.view, @"followed.sound").enabled);
    [LWAudioTestButton(page.view, @"other.mode") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    XCTAssertTrue([stack.topViewController isKindOfClass:LWSoundSelectionViewController.class]);
    [LWAudioTestButton(stack.topViewController.view, @"2") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    XCTAssertEqual([self.settings modeForScope:LWAudioScopeOther], LWAudioAnnouncementWithSound);
    [stack popViewControllerAnimated:NO];
    [page beginAppearanceTransition:YES animated:NO];
    [page endAppearanceTransition];
    XCTAssertTrue(LWAudioTestButton(page.view, @"other.sound").enabled);
    [LWAudioTestButton(page.view, @"other.sound") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    /// Previewing the first row leaves Lyra checked until the selection control is activated.
    UIView *list = stack.topViewController.view;
    XCTAssertTrue(LWAudioTestButton(list, @"notification-sound-02").selected);
    XCTAssertEqual(self.preview.starts, 0u);
    [LWAudioTestButton(list, @"preview.notification-sound-12") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    XCTAssertEqualObjects(self.preview.active.name, @"Titan");
    XCTAssertTrue(LWAudioTestButton(list, @"notification-sound-02").selected);
    [LWAudioTestButton(list, @"notification-sound-12") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    XCTAssertTrue(LWAudioTestButton(list, @"notification-sound-12").selected);
    XCTAssertFalse(LWAudioTestButton(list, @"notification-sound-02").selected);
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeOther].name, @"Titan");
    XCTAssertEqualObjects([self.settings soundForScope:LWAudioScopeFollowed].name, @"Lyra");
    XCTAssertEqual(self.preview.starts, 1u);
    [stack.topViewController beginAppearanceTransition:NO animated:NO];
    [stack.topViewController endAppearanceTransition];
    XCTAssertNil(self.preview.active);
}

/// No inert preview is shown when the parent supplies only a defaults domain.
- (void)testAbsentPreviewOmitsPlaybackControls {
    /// Opening the root still permits edits to the followed tone.
    LWAudioSettingsViewController *page = [[LWAudioSettingsViewController alloc] initWithDefaults:self.defaults preview:nil];
    XCTAssertNotNil(LWAudioTestButton(page.view, @"followed.sound"));
    XCTAssertNil(LWAudioTestButton(page.view, @"preview.notification-sound-02"));
    /// The same restriction applies to each tone in the selection page.
    LWSoundSelectionViewController *list = [[LWSoundSelectionViewController alloc] initWithPreferences:self.reopenedSettings
                                                                                              scope:LWAudioScopeFollowed
                                                                                          selection:LWAudioSelectionSound];
    for (LWAudioSettingsSound *sound in LWAudioSettingsSound.sounds) {
        XCTAssertNotNil(LWAudioTestButton(list.view, sound.fileName));
        XCTAssertNil(LWAudioTestButton(list.view, [@"preview." stringByAppendingString:sound.fileName]));
    }
}
@end
