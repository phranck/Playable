#import "LWCoverClouds.h"
#import "LWCatalogViewController.h"
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <simd/simd.h>

/// The shader mixes this many colors. A cover with fewer repeats them.
#define LWCloudCount 4
/// Cells per second. A cloud needs about half a minute to cross its own width.
static const double LWCloudSpeed = 0.03;
/// Seconds after which about two thirds of a color change are visible.
static const double LWCloudFade = 0.45;
/// Longest time step in seconds, so a pause never makes the clouds jump.
static const double LWCloudStep = 0.1;
/// Differences below this are invisible and end a color change.
static const float LWCloudTolerance = 0.004;
/// Soft clouds need only this many pixels per point.
static const CGFloat LWCloudScale = 0.5;
/// The same brightness range as the player panel.
static const CGFloat LWCloudMinimumBrightness = 0.32, LWCloudMaximumBrightness = 0.58;

@implementation LWCoverClouds {
    /// Pipeline and queue stay `nil` without Metal, which leaves the plain background.
    id<MTLRenderPipelineState> _pipeline;
    id<MTLCommandQueue> _queue;
    /// Present only in a window. Enabled while something moves.
    UIUpdateLink *_link;
    /// Displayed and requested colors. The displayed ones approach the others over time.
    simd_float4 _shown[LWCloudCount], _wanted[LWCloudCount];
    float _shownStrength, _wantedStrength;
    /// Distance traveled in cells and the time of the previous frame.
    double _drift, _lastTime;
    /// GPU work is forbidden in the background although playback continues there.
    BOOL _background;
}

+ (Class)layerClass { return CAMetalLayer.class; }

+ (NSArray<UIColor *> *)colorsForCover:(UIImage *)image {
    if (image.isSymbolImage || !image.CGImage) return nil;
    /// A small copy is enough to weigh the colors. Each component falls into one of four ranges.
    enum { side = 24, ranges = 4, groups = ranges * ranges * ranges, limit = 4 };
    struct { uint8_t red, green, blue, alpha; } pixels[side * side] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels, side, side, CHAR_BIT, side * sizeof(pixels[0]), space,
                                               kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return nil;
    CGContextDrawImage(context, CGRectMake(0, 0, side, side), image.CGImage);
    CGContextRelease(context);
    /// Sums of the components and the number of pixels in each group.
    double sums[groups][3] = {{0}}, counts[groups] = {0};
    for (NSUInteger index = 0; index < side * side; index++) {
        /// Transparent margins are not part of the cover.
        if (pixels[index].alpha < UINT8_MAX / 2) continue;
        const NSUInteger width = (UINT8_MAX + 1) / ranges;
        NSUInteger group = (pixels[index].red / width * ranges + pixels[index].green / width) * ranges + pixels[index].blue / width;
        sums[group][0] += pixels[index].red;
        sums[group][1] += pixels[index].green;
        sums[group][2] += pixels[index].blue;
        counts[group]++;
    }
    /// Fewer pixels than this share are lettering or noise. Vivid colors count more than gray ones.
    const double minimumShare = 0.02, grayWeight = 0.25, minimumDistance = 0.18;
    double weights[groups] = {0};
    for (NSUInteger group = 0; group < groups; group++) {
        if (counts[group] < minimumShare * (double)(side * side)) continue;
        for (NSUInteger part = 0; part < 3; part++) sums[group][part] /= counts[group] * UINT8_MAX;
        double *color = sums[group];
        double chroma = MAX(color[0], MAX(color[1], color[2])) - MIN(color[0], MIN(color[1], color[2]));
        weights[group] = counts[group] * (grayWeight + chroma);
    }
    NSMutableArray<UIColor *> *palette = NSMutableArray.array;
    while (palette.count < limit) {
        NSUInteger best = 0;
        for (NSUInteger group = 1; group < groups; group++) if (weights[group] > weights[best]) best = group;
        if (weights[best] <= 0) break;
        /// Neighbors of a chosen color would only repeat it.
        for (NSUInteger group = 0; group < groups; group++) {
            double red = sums[group][0] - sums[best][0], green = sums[group][1] - sums[best][1], blue = sums[group][2] - sums[best][2];
            if (group != best && sqrt(red * red + green * green + blue * blue) < minimumDistance) weights[group] = 0;
        }
        weights[best] = 0;
        CGFloat hue = 0, saturation = 0, brightness = 0;
        UIColor *color = [UIColor colorWithRed:sums[best][0] green:sums[best][1] blue:sums[best][2] alpha:1];
        [color getHue:&hue saturation:&saturation brightness:&brightness alpha:NULL];
        /// Limited brightness keeps the text above the clouds legible.
        [palette addObject:[UIColor colorWithHue:hue saturation:saturation
                                      brightness:MIN(MAX(brightness, LWCloudMinimumBrightness), LWCloudMaximumBrightness) alpha:1]];
    }
    return palette.count ? palette : nil;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.opaque = NO;
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    id<MTLLibrary> library = [device newDefaultLibrary];
    CAMetalLayer *layer = (CAMetalLayer *)self.layer;
    layer.device = device;
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    layer.colorspace = space;
    CGColorSpaceRelease(space);
    if (library) {
        MTLRenderPipelineDescriptor *descriptor = MTLRenderPipelineDescriptor.new;
        descriptor.vertexFunction = [library newFunctionWithName:@"cloudVertex"];
        descriptor.fragmentFunction = [library newFunctionWithName:@"cloudFragment"];
        descriptor.colorAttachments[0].pixelFormat = layer.pixelFormat;
        _pipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:NULL];
        _queue = [device newCommandQueue];
    }
    /// Start somewhere else each time instead of always showing the same clouds.
    _drift = arc4random_uniform(100);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(sceneChanged:) name:UISceneDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(sceneChanged:) name:UISceneWillEnterForegroundNotification object:nil];
    [center addObserver:self selector:@selector(refresh) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [self registerForTraitChanges:@[UITraitUserInterfaceStyle.class, UITraitAccessibilityContrast.class] withAction:@selector(updateStrength)];
    return self;
}

- (void)dealloc { _link.enabled = NO; }

- (void)sceneChanged:(NSNotification *)note {
    if (note.object != self.window.windowScene) return;
    _background = [note.name isEqual:UISceneDidEnterBackgroundNotification];
    [self refresh];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    _background = self.window.windowScene.activationState == UISceneActivationStateBackground;
    _link.enabled = NO;
    _link = nil;
    if (self.window && _pipeline) {
        __weak typeof(self) weakSelf = self;
        _link = [UIUpdateLink updateLinkForView:self actionHandler:^(UIUpdateLink *link, UIUpdateInfo *info) {
            [weakSelf advanceToTime:info.modelTime];
        }];
        _link.enabled = NO;
        _link.requiresContinuousUpdates = YES;
        /// Such slow movement needs no more frames, which saves energy during long broadcasts.
        _link.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 20);
    }
    [self refresh];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CAMetalLayer *layer = (CAMetalLayer *)self.layer;
    CGSize size = CGSizeMake(ceil(CGRectGetWidth(self.bounds) * LWCloudScale), ceil(CGRectGetHeight(self.bounds) * LWCloudScale));
    if (CGSizeEqualToSize(layer.drawableSize, size) || !size.width || !size.height) return;
    layer.drawableSize = size;
    [self draw];
}

- (void)setColors:(NSArray<UIColor *> *)colors {
    if (_colors == colors || [_colors isEqual:colors]) return;
    _colors = [colors copy];
    /// A departing cover keeps its colors while it fades out.
    for (NSUInteger index = 0; index < LWCloudCount && colors.count; index++) {
        CGFloat red = 0, green = 0, blue = 0;
        [colors[index % colors.count] getRed:&red green:&green blue:&blue alpha:NULL];
        _wanted[index] = simd_make_float4(red, green, blue, 1);
        if (_shownStrength <= 0) _shown[index] = _wanted[index];
    }
    [self updateStrength];
}

/// Keeps the text legible in both appearances and with Increase Contrast.
- (void)updateStrength {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    float strength = dark ? 0.55 : 0.3;
    if (self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh) strength *= 0.5;
    _wantedStrength = self.colors.count ? strength : 0;
    [self refresh];
}

/// Whether a color change is still under way.
- (BOOL)isFading {
    if (fabsf(_shownStrength - _wantedStrength) > LWCloudTolerance) return YES;
    if (_wantedStrength <= 0) return NO;
    for (NSUInteger index = 0; index < LWCloudCount; index++) {
        if (simd_distance(_shown[index], _wanted[index]) > LWCloudTolerance) return YES;
    }
    return NO;
}

/// Runs only while visible. Reduce Motion keeps the clouds still but still fades their colors.
- (void)refresh {
    LWViewMotion motion = LWMotionForView(self);
    if (motion == LWViewMotionNone || !self.isFading) {
        memcpy(_shown, _wanted, sizeof(_shown));
        _shownStrength = _wantedStrength;
    }
    BOOL moving = !_background && motion != LWViewMotionNone && (self.isFading || (_shownStrength > 0 && motion == LWViewMotionMove));
    if (moving && !_link.enabled) _lastTime = 0;
    _link.enabled = moving;
    if (!moving) [self draw];
}

/**
 Moves clouds and colors on by the time since the previous frame.
 @param time Model time of the frame in seconds.
 */
- (void)advanceToTime:(NSTimeInterval)time {
    double step = _lastTime ? MIN(MAX(time - _lastTime, 0), LWCloudStep) : 0;
    _lastTime = time;
    if (LWMotionForView(self) == LWViewMotionMove) _drift += step * LWCloudSpeed;
    float share = 1 - exp(-step / LWCloudFade);
    _shownStrength += (_wantedStrength - _shownStrength) * share;
    for (NSUInteger index = 0; index < LWCloudCount; index++) _shown[index] += (_wanted[index] - _shown[index]) * share;
    if (self.isFading || (_wantedStrength > 0 && LWMotionForView(self) == LWViewMotionMove)) [self draw];
    else [self refresh];
}

- (void)draw {
    CAMetalLayer *layer = (CAMetalLayer *)self.layer;
    CGSize size = layer.drawableSize;
    if (_background || !_pipeline || !self.window || size.width < 1 || size.height < 1) return;
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    if (!drawable) return;
    MTLRenderPassDescriptor *pass = MTLRenderPassDescriptor.renderPassDescriptor;
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    simd_float4 state = simd_make_float4(_drift, size.width / size.height, _shownStrength, 0);
    id<MTLCommandBuffer> buffer = [_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
    [encoder setRenderPipelineState:_pipeline];
    [encoder setFragmentBytes:_shown length:sizeof(_shown) atIndex:0];
    [encoder setFragmentBytes:&state length:sizeof(state) atIndex:1];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [buffer presentDrawable:drawable];
    [buffer commit];
}
@end
