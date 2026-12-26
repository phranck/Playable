//
//  LWShelfSound.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

@class LWAirPlaySpeakerSearch, LWPlayer;

NS_ASSUME_NONNULL_BEGIN

/// The identifier of the Mac among the outputs.
FOUNDATION_EXPORT NSString *const LWShelfThisMac;

/// One place the sound can go to, as it was at one moment.
@interface LWShelfOutput : NSObject
/// `LWShelfThisMac` or the identifier of an AirPlay speaker.
@property (nonatomic, copy, readonly) NSString *identifier;
/// The name its owner gave it.
@property (nonatomic, copy, readonly) NSString *name;
/// What kind of device it is, such as "Sonos One". `nil` where nothing says so.
@property (nonatomic, copy, readonly, nullable) NSString *product;
/// Whether the sound goes there.
@property (nonatomic, readonly, getter=isOn) BOOL on;
/// Whether it is being switched right now.
@property (nonatomic, readonly, getter=isBusy) BOOL busy;
/// Its volume from 0 to 1. Meaningless whilst it is off or `knowsLevel` is `NO`.
@property (nonatomic, readonly) float level;
/// Whether it is on and its volume is known. A speaker that has not said how loud it is cannot be turned.
@property (nonatomic, readonly) BOOL knowsLevel;
/// Why it could not be switched the last time, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *failure;
/// The same in at most 19 letters, for the display of the player.
@property (nonatomic, copy, readonly, nullable) NSString *briefFailure;
@end

/**
 The places the sound goes to and how loud it is there.

 This Mac and all AirPlay speakers can sound together, and at least one stays on. The volume of this Mac is kept, as
 the audio settings say, for all podcasts or for each. Nothing touches the network before `-open`. Main thread only.
 */
@interface LWShelfSound : NSObject

/**
 Takes up the outputs and volumes in use.

 @param player   The transport.
 @param search   Finds the speakers. This object takes over its `changeHandler`.
 @param defaults Keeps the volume of this Mac.
 @return The sound with a search that is not running.
 */
- (instancetype)initWithPlayer:(LWPlayer *)player
                        search:(LWAirPlaySpeakerSearch *)search
                      defaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// This Mac, followed by the speakers in the order they were found. One in use stays, even when the search loses it.
@property (nonatomic, readonly) NSArray<LWShelfOutput *> *outputs;

/// Whether an output may be switched off, which needs another one that is on.
@property (nonatomic, readonly) BOOL canSwitchOff;

/// Whether the sound goes to a speaker and can be taken back from all of them.
@property (nonatomic, readonly) BOOL canPlayOnlyHere;

/// Whether the sound goes to a speaker.
@property (nonatomic, readonly) BOOL reachesSpeakers;

/// The volume of the loudest output. Setting it moves all of them whose volume is known and keeps their ratio.
@property (nonatomic) float level;

/// Whether the volume of any output is known.
@property (nonatomic, readonly) BOOL knowsLevel;

/// A sentence about what does not work, or `nil`.
@property (nonatomic, readonly, nullable) NSString *note;

/// The same in at most 19 letters, for the display of the player.
@property (nonatomic, readonly, nullable) NSString *briefNote;

/// Whether `LWLocalNetworkSettingsAddress` helps against what `note` says.
@property (nonatomic, readonly) BOOL settingsHelp;

/// Called after every change.
@property (nonatomic, copy, nullable) dispatch_block_t didChange;

/// Starts looking for speakers. The first time, macOS asks whether Playable may.
- (void)open;

/// Ends the search. The sound stays where it is.
- (void)close;

/**
 Changes the volume of one output.

 @param level      From 0 to 1.
 @param identifier An output that is on. Ignored whilst its volume is unknown.
 */
- (void)setLevel:(float)level ofOutput:(NSString *)identifier;

/**
 Switches an output on or off. Ignored for the last one and whilst another is being switched.

 @param identifier The output.
 */
- (void)toggleOutput:(NSString *)identifier;

/// Takes the sound back from all speakers to this Mac. Ignored whilst an output is being switched.
- (void)playOnlyHere;

@end

NS_ASSUME_NONNULL_END
