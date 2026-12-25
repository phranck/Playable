//
//  LWAudioFile.h
//  Brings an audio file from the web to AVFoundation, part by part.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import AVFoundation;

@class LWWebLoader;

NS_ASSUME_NONNULL_BEGIN

/**
 Answers what AVFoundation wants to read of one audio file.

 AVFoundation never opens a connection itself. Every part passes `LWWebLoader`, so the address and all its redirects
 follow the same rules as those of a feed.
 */
@interface LWAudioFile : NSObject

/**
 @param address Where the file is, as a feed names it.
 @param isPrecise Whether AVFoundation reads the whole file before it plays, to know the exact place of every moment.
 @param loader  How it is loaded.
 @return The file. Nothing is loaded before `asset` is read.
 */
- (instancetype)initWithAddress:(NSURL *)address precise:(BOOL)isPrecise loader:(LWWebLoader *)loader NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// What AVFoundation plays. The file has to live for as long as this is used.
@property (nonatomic, readonly) AVURLAsset *asset;

/**
 Tells whether the length of the file is only a guess.

 An MP3 without a Xing or VBRI header and a bare AAC stream do not tell their length. AVFoundation derives it from the size and
 the first bit rate, which is wrong as soon as the bit rate changes.

 @param completion Receives the guess in seconds on the main thread, or 0 where the length is certain or unknown.
                   Called once the start of the file has been read.
 */
- (void)tellGuess:(void (^)(NSTimeInterval guess))completion;

/// Why the last part did not arrive, or `nil` where it did.
@property (atomic, strong, readonly, nullable) NSError *error;

/// Called on the main thread whenever a part did not arrive.
@property (atomic, copy, nullable) dispatch_block_t failureHandler;

/// Ends all requests.
- (void)close;

/**
 Tells what kind of file it is. Servers often name a wrong kind, so its first bytes have the first word.

 @param start    The first bytes, at least two of them where possible.
 @param type     The media type the server names, or `nil`.
 @param address  Where the file is.
 @return The identifier of a uniform type.
 */
+ (NSString *)kindOfFileWithStart:(NSData *)start mediaType:(nullable NSString *)type address:(NSURL *)address;

@end

NS_ASSUME_NONNULL_END
