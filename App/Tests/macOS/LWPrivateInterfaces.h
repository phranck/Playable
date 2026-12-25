//
//  LWPrivateInterfaces.h
//  What the tests reach that the headers do not offer.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AVFoundation/AVFoundation.h>

// The application reads these through its prefix header. The tests have none of
// their own, so what they use is named here: `let` and `var` come from Macros.h,
// `@weakify` from EXTScope.h, and the notification names and their keys from
// LWConstants.h.
#import "Macros.h"
#import "EXTScope.h"
#import "LWConstants.h"

#import "LWAudioStream.h"
#import "LWAirPlayOutput.h"
#import "LWImageCache.h"
#import "LWLiveQueryClient.h"
#import "LWChannelManager.h"
#import "LWChannelGridItem.h"
#import "LWChannelGridItemView.h"

/**
 Methods declared in the implementation files rather than in the headers.

 Declaring them here rather than widening the real headers keeps the
 application's interface the one its own code uses. Objective-C dispatches by
 name, so the tests reach the methods that are there; nothing is exported and
 nothing in the application changes to make a test possible.

 Anything named here is also something a test can therefore break silently when
 it is renamed, so each one says where it lives.
 */

NS_ASSUME_NONNULL_BEGIN

/// `LWAudioStream.m`
@interface LWAudioStream (Testing)

/// Builds the engine, the player node and the converter from the stream's format.
- (void)adoptStreamDescription:(AudioStreamBasicDescription)description;

/// Installs or removes the one tap, according to whether a handler wants it.
- (void)updatePlaybackTap;

/// Whether the tap is standing.
@property (nonatomic, assign) BOOL tapInstalled;

/// The node the tap sits on, which is nil until the format is known.
@property (nonatomic, strong) AVAudioPlayerNode *playerNode;

@end

/// `LWAirPlayOutput.m`
@interface LWAirPlayOutput (Testing)

/// Turns whatever the tap produced into what goes over the wire.
- (nullable AVAudioPCMBuffer *)convertBuffer:(AVAudioPCMBuffer *)buffer;

/// The loudest sample in a buffer, as a fraction of full scale.
+ (float)peakOfBuffer:(nullable AVAudioPCMBuffer *)buffer;

/// Makes 16 bit samples quieter in place, by a factor from 0 to 1.
+ (void)scaleBuffer:(AVAudioPCMBuffer *)buffer by:(float)factor;

/// The fraction the group is handed for a volume, which reads the volume as an amplitude.
+ (float)sessionVolumeForVolume:(float)volume;

/// Converts an observed AirPlay speaker level back to the player slider's amplitude scale.
+ (float)volumeForSessionVolume:(float)sessionVolume;

@end

/// `LWImageCache.m`
@interface LWImageCache (Testing)

/// Keeps a decoded image in memory, costed by the pixels it holds.
- (void)keepImage:(NSImage *)image forKey:(NSString *)imageKey;

/// Decodes image bytes no larger than the given longest edge, in pixels.
- (nullable NSImage *)imageFromData:(NSData *)data decodedAt:(CGFloat)pixelEdge;

@end

/// `LWApplicationViewController.m`, where the whole class is declared. Created through
/// `NSClassFromString`, because the class has no header the tests could link against.
@interface LWToolbarSearchControl : NSButton

/// The field the search is typed into.
@property (nonatomic, readonly) NSTextField *textField;

/// The button at the right end that empties the field.
@property (nonatomic, readonly) NSButton *clearButton;

/// Widens the control into the search capsule, or narrows it back.
- (void)setOpen:(BOOL)open animated:(BOOL)animated;

/// Empties the field as though the text had been deleted by hand.
- (void)clearText:(nullable id)sender;

@end

@class PFObject;

/// `LWChannelManager.m`
@interface LWChannelManager (Testing)

/// What the manager does with one event from the LiveQuery subscription.
- (void)handleLiveQueryEvent:(LWLiveQueryEvent)event forChannelObject:(NSDictionary<NSString *, id> *)object;

/// Puts a fetched list in place, which is the last step of every fetch.
- (void)takeFetchedObjects:(nullable NSArray *)objects error:(nullable NSError *)error;

/// Reports what a fetched list holds that differs from the loaded one, as LiveQuery events would have.
- (void)catchUpWithFetchedObjects:(NSArray<PFObject *> *)objects;

@end

/// `LWLiveQueryClient.m`
@interface LWLiveQueryClient (Testing)

/// The initialiser the singleton accessor calls, which gives a test a client of its own.
- (instancetype)initSingleton;

/// Takes one message as the socket delivers it.
- (void)handleMessage:(NSURLSessionWebSocketMessage *)message;

/// Sends the next ping on a connection, or drops it where the last one is still unanswered.
- (void)pingTask:(NSURLSessionWebSocketTask *)task;

/// Takes the answer to a ping, or the error it ended with.
- (void)pongArrivedForTask:(NSURLSessionWebSocketTask *)task error:(nullable NSError *)error;

@property (nonatomic, strong) NSURLSession *session;
@property (nullable, nonatomic, strong) NSURLSessionWebSocketTask *task;
@property (nonatomic, assign) BOOL awaitingPong;

@end

/// `LWChannelGridItem.m`
@interface LWChannelGridItem (Testing)

/// The item's view, which carries the line under the cover.
@property (nonatomic, readonly) LWChannelGridItemView *contentView;

@end

NS_ASSUME_NONNULL_END
