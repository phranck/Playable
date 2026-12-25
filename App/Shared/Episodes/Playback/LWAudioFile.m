//
//  LWAudioFile.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LWAudioFile.h"
#import "LWWebLoader.h"
#import "EXTScope.h"
#import "Macros.h"

/// AVFoundation asks the delegate only for a scheme it does not know.
static NSString *const kScheme = @"playable-audio";
/// The size of the head of an ID3 tag, and how much of the sound behind it can contain a Xing header, in bytes.
static const NSUInteger kTagHead = 10, kSoundHead = 256;
/// Where a VBRI header stands in the first frame, in bytes. Its place is fixed, and it always has the number of frames.
static const NSUInteger kVBRIPlace = 36;

/// One wish of AVFoundation and the request that answers it.
@interface LWAudioPart : NSObject
@property (nonatomic, strong) AVAssetResourceLoadingRequest *wish;
@property (nonatomic, copy) dispatch_block_t callOff;
/// The bytes to drop, because the server began at the start of the file.
@property (nonatomic) int64_t surplus;
/// The bytes still wanted, or -1 for all.
@property (nonatomic) int64_t missing;
@property (nonatomic) BOOL hasData;
/// Where its next bytes stand in the file.
@property (nonatomic) int64_t place;
@property (nonatomic, copy) NSHTTPURLResponse *response;
@end

@implementation LWAudioPart
@end

@interface LWAudioFile () <AVAssetResourceLoaderDelegate>
@property (atomic, strong, nullable) NSError *error;
@end

@implementation LWAudioFile {
    NSURL *_address;
    /// Where the redirects led. Asking there spares the detour for every part.
    NSURL *_target;
    LWWebLoader *_loader;
    /// AVFoundation and all answers meet here.
    dispatch_queue_t _queue;
    NSMutableArray<LWAudioPart *> *_parts;
    BOOL _isClosed, _isPrecise;
    /// The first bytes of the sound, and where it begins, or -1 until that is known.
    NSMutableData *_soundHead;
    int64_t _soundStart;
    NSString *_kind;
}

- (instancetype)initWithAddress:(NSURL *)address precise:(BOOL)isPrecise loader:(LWWebLoader *)loader {
    if (!(self = [super init])) return nil;
    _address = _target = address;
    _loader = loader;
    _isPrecise = isPrecise;
    _soundHead = NSMutableData.new;
    _soundStart = -1;
    _queue = dispatch_queue_create("work.layered.playable.audio-file", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    _parts = NSMutableArray.new;
    // The real address stays here, so nothing of it can end up in a log of AVFoundation.
    NSURLComponents *components = NSURLComponents.new;
    components.scheme = kScheme;
    components.host = @"episode";
    // An explicit NO is not the same as nothing: with it a WAV file never plays.
    _asset = [AVURLAsset URLAssetWithURL:components.URL options:isPrecise ? @{AVURLAssetPreferPreciseDurationAndTimingKey: @YES} : nil];
    [_asset.resourceLoader setDelegate:self queue:_queue];
    return self;
}

- (void)close {
    dispatch_async(_queue, ^{
        self->_isClosed = YES;
        for (LWAudioPart *part in self->_parts) {
            part.callOff();
            // AVFoundation keeps the asset, and with it this file, for as long as a wish is open.
            [part.wish finishLoadingWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
        }
        [self->_parts removeAllObjects];
    });
}

// MARK: - Wishes

- (BOOL)resourceLoader:(AVAssetResourceLoader *)resourceLoader shouldWaitForLoadingOfRequestedResource:(AVAssetResourceLoadingRequest *)wish {
    if (_isClosed) return NO;
    [self load:wish from:_target];
    return YES;
}

- (void)resourceLoader:(AVAssetResourceLoader *)resourceLoader didCancelLoadingRequest:(AVAssetResourceLoadingRequest *)wish {
    for (LWAudioPart *part in _parts.copy) {
        if (part.wish != wish) continue;
        part.callOff();
        [_parts removeObject:part];
    }
}

- (void)load:(AVAssetResourceLoadingRequest *)wish from:(NSURL *)address {
    LWAudioPart *part = LWAudioPart.new;
    part.wish = wish;
    AVAssetResourceLoadingDataRequest *bytes = wish.dataRequest;
    int64_t first = part.place = bytes.requestedOffset;
    part.missing = bytes.requestsAllDataToEndOfResource ? -1 : (int64_t)bytes.requestedLength;
    [_parts addObject:part];
    @weakify(self);
    // Synchronous on purpose, so that a fast server is slowed down to the pace in which AVFoundation takes the data.
    dispatch_queue_t queue = _queue;
    part.callOff = [_loader streamAddress:address from:first to:part.missing < 0 ? -1 : first + part.missing - 1 answer:^(NSHTTPURLResponse *response) {
        dispatch_sync(queue, ^{ @strongify(self); [self part:part answers:response from:first]; });
    } data:^(NSData *data) {
        dispatch_sync(queue, ^{ @strongify(self); [self part:part brings:data]; });
    } completion:^(NSError *error) {
        dispatch_async(queue, ^{ @strongify(self); [self part:part endsWith:error from:address]; });
    }];
}

// MARK: - Answers

- (void)part:(LWAudioPart *)part answers:(NSHTTPURLResponse *)response from:(int64_t)first {
    if (![_parts containsObject:part]) return;
    part.response = response;
    part.surplus = response.statusCode == 206 ? 0 : first;
    if (response.URL) _target = response.URL;
}

- (void)part:(LWAudioPart *)part brings:(NSData *)data {
    if (![_parts containsObject:part]) return;
    if (part.surplus > 0) {
        int64_t dropped = MIN(part.surplus, (int64_t)data.length);
        part.surplus -= dropped;
        data = [data subdataWithRange:NSMakeRange((NSUInteger)dropped, data.length - (NSUInteger)dropped)];
    }
    if (part.missing >= 0 && (int64_t)data.length > part.missing) data = [data subdataWithRange:NSMakeRange(0, (NSUInteger)part.missing)];
    if (!data.length) return;

    if (!part.hasData) [self describe:part start:data];
    part.hasData = YES;
    self.error = nil;
    [self keepHeadOf:data at:part.place];
    part.place += (int64_t)data.length;
    [part.wish.dataRequest respondWithData:data];
    if (part.missing < 0) return;
    part.missing -= (int64_t)data.length;
    if (part.missing > 0) return;
    // A server that knows no parts would go on with the rest of the file.
    part.callOff();
    [self part:part endsWith:nil from:_target];
}

/// Fills in what AVFoundation wants to know about the whole file.
- (void)describe:(LWAudioPart *)part start:(NSData *)start {
    AVAssetResourceLoadingContentInformationRequest *file = part.wish.contentInformationRequest;
    if (!file) return;
    BOOL isPart = part.response.statusCode == 206;
    NSString *range = [part.response valueForHTTPHeaderField:@"Content-Range"];
    file.contentType = _kind = [LWAudioFile kindOfFileWithStart:start mediaType:part.response.MIMEType address:_address];
    file.byteRangeAccessSupported = isPart;
    file.contentLength = isPart ? [range componentsSeparatedByString:@"/"].lastObject.longLongValue : MAX(part.response.expectedContentLength, 0);
}

- (void)part:(LWAudioPart *)part endsWith:(NSError *)error from:(NSURL *)address {
    if (![_parts containsObject:part]) return;
    [_parts removeObject:part];
    // An address behind a redirect may be valid for a short time only. The one of the feed leads to a new one.
    if (error && !part.hasData && ![address isEqual:_address]) {
        _target = _address;
        return [self load:part.wish from:_address];
    }
    self.error = error;
    if (!error) return [part.wish finishLoading];
    [part.wish finishLoadingWithError:error];
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.failureHandler) self.failureHandler(); });
}

// MARK: - The length

/// Collects the first bytes of the sound. Some files put a tag with a whole cover before it.
- (void)keepHeadOf:(NSData *)data at:(int64_t)place {
    if (place == 0 && _soundStart < 0 && data.length >= kTagHead) {
        const uint8_t *head = data.bytes;
        BOOL hasTag = head[0] == 'I' && head[1] == 'D' && head[2] == '3';
        // The size of a tag leaves the highest bit of every byte empty.
        _soundStart = hasTag ? (int64_t)kTagHead + ((head[6] & 0x7F) << 21 | (head[7] & 0x7F) << 14 | (head[8] & 0x7F) << 7 | (head[9] & 0x7F)) : 0;
    }
    int64_t from = _soundStart + (int64_t)_soundHead.length - place;
    if (_soundStart < 0 || _soundHead.length >= kSoundHead || from < 0 || from >= (int64_t)data.length) return;
    [_soundHead appendData:[data subdataWithRange:NSMakeRange((NSUInteger)from, MIN(kSoundHead - _soundHead.length, data.length - (NSUInteger)from))]];
}

/// Whether an MP3 says how many frames it has.
- (BOOL)tellsLength {
    NSData *mark = [@"VBRI" dataUsingEncoding:NSASCIIStringEncoding];
    if (_soundHead.length >= kVBRIPlace + mark.length && [[_soundHead subdataWithRange:NSMakeRange(kVBRIPlace, mark.length)] isEqualToData:mark]) return YES;
    for (NSString *name in @[@"Xing", @"Info"]) {
        NSRange found = [_soundHead rangeOfData:[name dataUsingEncoding:NSASCIIStringEncoding] options:0 range:NSMakeRange(0, _soundHead.length)];
        // The lowest bit of the four bytes behind the name stands for the number of frames.
        if (found.location != NSNotFound && found.location + 8 <= _soundHead.length && ((const uint8_t *)_soundHead.bytes)[found.location + 7] & 1) return YES;
    }
    return NO;
}

- (void)tellGuess:(void (^)(NSTimeInterval))completion {
    AVURLAsset *asset = _asset;
    void (^tell)(NSTimeInterval) = ^(NSTimeInterval guess) { dispatch_async(dispatch_get_main_queue(), ^{ completion(isfinite(guess) ? guess : 0); }); };
    dispatch_async(_queue, ^{
        // Every other kind knows its length.
        if (self->_isPrecise || ![@[@"public.mp3", @"public.aac-audio"] containsObject:self->_kind ?: @""]) return tell(0);
        [asset loadValuesAsynchronouslyForKeys:@[@"duration"] completionHandler:^{
            dispatch_async(self->_queue, ^{
                BOOL isKnown = [asset statusOfValueForKey:@"duration" error:nil] == AVKeyValueStatusLoaded;
                tell(isKnown && !self.tellsLength ? CMTimeGetSeconds(asset.duration) : 0);
            });
        }];
    });
}

// MARK: - The kind

+ (NSString *)kindOfFileWithStart:(NSData *)start mediaType:(NSString *)type address:(NSURL *)address {
    const uint8_t *bytes = start.bytes;
    if (start.length >= 2) {
        if (bytes[0] == 'I' && bytes[1] == 'D') return @"public.mp3";
        // The layer stands in two bits behind the eleven that every frame begins with. AAC leaves them empty.
        if (bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) return bytes[1] & 0x06 ? @"public.mp3" : @"public.aac-audio";
        if (bytes[0] == 'O' && bytes[1] == 'g') return @"org.xiph.ogg-audio";
        if (bytes[0] == 'f' && bytes[1] == 'L') return @"org.xiph.flac";
        if (bytes[0] == 'R' && bytes[1] == 'I') return @"com.microsoft.waveform-audio";
    }
    NSString *extension = address.pathExtension;
    for (UTType *kind in @[type.length ? [UTType typeWithMIMEType:type] ?: UTTypeItem : UTTypeItem,
                           extension.length ? [UTType typeWithFilenameExtension:extension] ?: UTTypeItem : UTTypeItem]) {
        // Its start would have told an MP3, so a server that says so is wrong.
        if ([kind conformsToType:UTTypeAudiovisualContent] && !kind.isDynamic && ![kind isEqual:UTTypeMP3]) return kind.identifier;
    }
    return @"com.apple.m4a-audio";
}

@end
