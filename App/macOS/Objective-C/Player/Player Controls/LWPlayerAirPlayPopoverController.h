//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

@class LWAirPlayReceiver;

NS_ASSUME_NONNULL_BEGIN

/**
 The list of speakers behind the AirPlay button.

 The Mac itself stands first and is always there. Under it come the speakers on the network, as they
 are found, sorted by name. Every member of the current group carries a tick.

 It does not search itself. The button behind it does, because the search starts before there is
 anything to show here.

 Without access to the local network, a notice under the list says so and leads to System Settings.
 */
@interface LWPlayerAirPlayPopoverController : NSViewController

/// The speakers that are playing, or an empty array for this Mac.
@property (nonatomic, copy) NSArray<LWAirPlayReceiver *> *chosenReceivers;

/// Last known speaker levels in the same 0...1 scale as the player's volume slider.
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *speakerVolumes;
/// Mean group level, or nil while it is not yet known or fewer than two speakers are connected.
@property (nonatomic, strong, nullable) NSNumber *groupVolume;

/// A nil identifier requests a group-volume change; completion reports the confirmed level or an error.
@property (nonatomic, copy, nullable) void (^volumeChangeHandler)(NSString *_Nullable identifier, float volume,
                                                                  void (^completion)(NSError *_Nullable error));

/// Product descriptions by speaker identifier, shown under the names. Read at the next `-adoptReceivers:`.
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSString *> *productNames;

/// Whether macOS withholds the local network. Shows or hides the notice. Initially NO.
@property (nonatomic, assign) BOOL accessDenied;

/// Called when somebody wants to change the local network access in System Settings.
@property (nonatomic, copy, nullable) dispatch_block_t settingsHandler;

/**
 Shows the speakers the search has found. Chosen speakers stay in the list even when they are missing.

 @param receivers Complete set of visible speakers.
 */
- (void)adoptReceivers:(NSArray<LWAirPlayReceiver *> *)receivers;

/// Called with the requested group after a row is toggled.
@property (nonatomic, copy, nullable) void (^receiversChangeHandler)(NSArray<LWAirPlayReceiver *> *receivers);

@end

NS_ASSUME_NONNULL_END
