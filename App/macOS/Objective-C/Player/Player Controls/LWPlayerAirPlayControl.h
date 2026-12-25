//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWBaseButton.h"

@class LWAirPlayReceiver;

NS_ASSUME_NONNULL_BEGIN

/**
 Where the audio plays, as the player row offers it.

 A button like the ones beside it, carrying the AirPlay mark. Clicking it opens a popover above with
 every speaker on the network in it, and selecting several forms an AirPlay 2 group. The Mac itself
 is the first entry and becomes active again when no speaker is selected.

 The button holds the choice rather than the popover, because the popover is built when it is first
 needed and exists only whilst it is open.

 The first click makes macOS ask for local network access, and nothing searches the network before
 it. The popover opens once there is an answer: a speaker, a refusal, or a short silence. While
 another app or a system dialog is in front, it waits. macOS does not say that its question is still
 open, so a dialog that leaves Playable in front looks like a quiet network.
 */
@interface LWPlayerAirPlayControl : LWBaseButton

/// The speakers Playable is playing to, or an empty array for this Mac.
@property (nonatomic, copy) NSArray<LWAirPlayReceiver *> *chosenReceivers;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *speakerVolumes;
@property (nonatomic, strong, nullable) NSNumber *groupVolume;
@property (nonatomic, copy, nullable) void (^volumeChangeHandler)(NSString *_Nullable identifier, float volume,
                                                                  void (^completion)(NSError *_Nullable error));

/**
 Called when somebody changes the selected speakers, with an empty array for the Mac itself.

 It is called when the choice is made rather than when the speaker has accepted, so whoever answers
 is the one that reports a speaker refusing.
 */
@property (nonatomic, copy, nullable) void (^receiversChangeHandler)(NSArray<LWAirPlayReceiver *> *receivers);

@end

NS_ASSUME_NONNULL_END
