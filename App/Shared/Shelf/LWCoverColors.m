//
//  LWCoverColors.m
//  The arithmetic behind the two colors of a book.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWCoverColors.h"
#import "Macros.h"
@import LWBooks;

const double LWCoverColorsMinimumContrast = 4.5;

/// How many colors the pixels are gathered into.
enum { kClusterCount = 5 };

/// From this alpha on a pixel belongs to the cover rather than to what shows behind it.
static const uint8_t kVisibleAlpha = 128;

/// The end of the gathering for covers whose colors do not settle. The example covers settle within 30 rounds.
static const int kMaximumRounds = 50;

/// From this share on near-white or near-black counts as the color of the cover.
static const double kExtremeShare = 0.70;

/// Near-white and near-black give way only where another color has at least this share.
static const double kAlternativeShare = 0.12;

/// What a gray counts for beside a color of this chroma, so that among grays the area decides.
static const double kGrayChroma = 0.03;

/// The hue a rainbow begins with, in radians. Pink ends in front of it and red begins behind it.
static const double kFirstHue = 0.2;

/// The lightness above which a pale color is near-white.
static const double kNearWhiteLightness = 0.93;

/// The lightness below which a pale color is near-black.
static const double kNearBlackLightness = 0.25;

/// The chroma below which a color is pale enough to be near-white or near-black.
static const double kPaleChroma = 0.04;

/// From this lightness on a pale color counts as light.
static const double kLightLightness = 0.82;

/// The chroma from which on a color is strong rather than pale, however light it is, such as a bright yellow.
static const double kStrongChroma = 0.08;

/// From this share of light colors on the book of a cover is light.
static const double kLightShare = 0.55;

/// The lightness of a white book. Pure white would leave nothing of its light and its edges on the white shelf.
static const double kPaperLightness = 0.955;

/// The lightness of a light book in a color.
static const double kTintLightness = 0.90;

/// The chroma of a white book, a breath of its cover's color.
static const double kPaperChroma = 0.010;

/// The most chroma of a pale tint.
static const double kTintChroma = 0.055;

/// The lightness of dark lettering, that of the design's `#1a1500`.
static const double kInkLightness = 0.20;

/// How much of the ground's chroma dark lettering keeps, as in the design's pairs.
static const double kInkChromaShare = 0.3;

/// How far one step moves the lightness of a ground that misses the contrast.
static const double kLightnessStep = 0.005;

/// The lightness of a book whose color follows from its name. White lettering is readable on every hue.
static const double kNameLightness = 0.45;

/// The chroma of a book whose color follows from its name, low enough for sRGB to show it in every hue.
static const double kNameChroma = 0.07;

/// White lettering.
static const uint32_t kWhite = 0xFFFFFF;

/// A color in OKLab, where distances match what the eye sees.
typedef struct {
    /// Lightness, from `0` for black to `1` for white.
    double lightness;
    /// From green below `0` to red above `0`.
    double a;
    /// From blue below `0` to yellow above `0`.
    double b;
} LWLab;

/// One of the colors the pixels are gathered into.
typedef struct {
    /// The mean of its pixels.
    LWLab color;
    /// Its share of the visible pixels, from `0` to `1`.
    double share;
} LWCluster;

// MARK: - Color spaces

/// The light of an sRGB channel, both from `0` to `1`.
static double LWLinear(double channel) {
    return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4);
}

/// The sRGB byte for an amount of light. Light outside `0` to `1` cannot be shown and is cut off.
static uint32_t LWByte(double light) {
    let cut = fmin(1, fmax(0, light));
    let channel = cut <= 0.0031308 ? 12.92 * cut : 1.055 * pow(cut, 1 / 2.4) - 0.055;
    return (uint32_t)lround(channel * UINT8_MAX);
}

/// Converts sRGB channels from `0` to `1`, with the matrices Björn Ottosson published for OKLab.
static LWLab LWLabFromRGB(double red, double green, double blue) {
    let r = LWLinear(red);
    let g = LWLinear(green);
    let b = LWLinear(blue);
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return (LWLab){
        .lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        .a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        .b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    };
}

/// The inverse of `LWLabFromRGB` as `0xRRGGBB`, the nearest channels sRGB can show.
static uint32_t LWRGBFromLab(LWLab color) {
    let l = pow(color.lightness + 0.3963377774 * color.a + 0.2158037573 * color.b, 3);
    let m = pow(color.lightness - 0.1055613458 * color.a - 0.0638541728 * color.b, 3);
    let s = pow(color.lightness - 0.0894841775 * color.a - 1.2914855480 * color.b, 3);
    return LWByte(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s) << 16
        | LWByte(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s) << 8
        | LWByte(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
}

/// The color `0xRRGGBB` in OKLab.
static LWLab LWLabFromValue(uint32_t color) {
    return LWLabFromRGB(((color >> 16) & 0xFF) / 255.0, ((color >> 8) & 0xFF) / 255.0, (color & 0xFF) / 255.0);
}

uint32_t LWCoverColorsMix(uint32_t color, uint32_t base, double share) {
    let one = LWLabFromValue(color), other = LWLabFromValue(base);
    return LWRGBFromLab((LWLab){
        .lightness = other.lightness + (one.lightness - other.lightness) * share,
        .a = other.a + (one.a - other.a) * share,
        .b = other.b + (one.b - other.b) * share,
    });
}

/// How colorful a color is, from `0` for gray to about `0.32` for the strongest color of sRGB.
static double LWChroma(LWLab color) {
    return hypot(color.a, color.b);
}

/// Where a color stands in a rainbow that begins with red, from `0` to a full turn. Grays stand behind it, the lightest first.
static double LWPlaceInRainbow(LWLab color) {
    if (LWChroma(color) < kGrayChroma) return 2 * M_PI + 1 - color.lightness;
    let turn = atan2(color.b, color.a) - kFirstHue;
    return turn < 0 ? turn + 2 * M_PI : turn;
}

NSComparisonResult LWCoverColorsCompare(uint32_t first, uint32_t second) {
    let one = LWPlaceInRainbow(LWLabFromValue(first)), other = LWPlaceInRainbow(LWLabFromValue(second));
    if (one != other) return one < other ? NSOrderedAscending : NSOrderedDescending;
    return first == second ? NSOrderedSame : first < second ? NSOrderedAscending : NSOrderedDescending;
}

/// The square of the distance between two colors, which is enough to compare distances.
static double LWSquaredDistance(LWLab first, LWLab second) {
    let lightness = first.lightness - second.lightness;
    let a = first.a - second.a;
    let b = first.b - second.b;
    return lightness * lightness + a * a + b * b;
}

// MARK: - Contrast

/// The relative luminance of WCAG 2 for `0xRRGGBB`, from `0` to `1`.
static double LWLuminance(uint32_t color) {
    return 0.2126 * LWLinear(((color >> 16) & 0xFF) / 255.0)
        + 0.7152 * LWLinear(((color >> 8) & 0xFF) / 255.0)
        + 0.0722 * LWLinear((color & 0xFF) / 255.0);
}

double LWCoverColorsContrast(uint32_t first, uint32_t second) {
    let one = LWLuminance(first) + 0.05;
    let other = LWLuminance(second) + 0.05;
    return fmax(one, other) / fmin(one, other);
}

/**
 Pairs a ground with the better of white and a very dark shade of itself.

 A medium ground is readable with neither. It moves away from its lettering in small steps until it is, so it
 gets darker under white and lighter under dark lettering.
 */
static LWCoverColors LWColorsForGround(LWLab ground) {
    let dark = LWRGBFromLab((LWLab){kInkLightness, ground.a * kInkChromaShare, ground.b * kInkChromaShare});
    var color = LWRGBFromLab(ground);
    let takesWhite = LWCoverColorsContrast(color, kWhite) >= LWCoverColorsContrast(color, dark);
    let ink = takesWhite ? kWhite : dark;
    while (LWCoverColorsContrast(color, ink) < LWCoverColorsMinimumContrast) {
        ground.lightness += takesWhite ? -kLightnessStep : kLightnessStep;
        color = LWRGBFromLab(ground);
    }
    return (LWCoverColors){color, ink};
}

// MARK: - Gathering

/// The index of the cluster nearest to a color. The first wins a tie, so the result never depends on chance.
static int LWNearest(LWLab color, const LWCluster *clusters, int count, double *distance) {
    var nearest = 0;
    *distance = INFINITY;
    for (int index = 0; index < count; index++) {
        let candidate = LWSquaredDistance(color, clusters[index].color);
        if (candidate < *distance) {
            *distance = candidate;
            nearest = index;
        }
    }
    return nearest;
}

/// Starts each cluster at the color furthest from all clusters before it, the first at the first pixel.
static void LWPlaceClusters(const LWLab *colors, size_t count, LWCluster *clusters) {
    clusters[0] = (LWCluster){colors[0], 0};
    for (int placed = 1; placed < kClusterCount; placed++) {
        var furthest = -1.0;
        for (size_t index = 0; index < count; index++) {
            double distance;
            LWNearest(colors[index], clusters, placed, &distance);
            if (distance > furthest) {
                furthest = distance;
                clusters[placed] = (LWCluster){colors[index], 0};
            }
        }
    }
}

/**
 Gathers colors into clusters with k-means, until no cluster changes its size any more.
 @param colors   The colors, at least one.
 @param count    Their number.
 @param clusters Receives `kClusterCount` clusters. Where there are fewer colors, some have the share `0`.
 */
static void LWGather(const LWLab *colors, size_t count, LWCluster *clusters) {
    LWPlaceClusters(colors, count, clusters);
    size_t sizes[kClusterCount] = {0};
    for (int round = 0; round < kMaximumRounds; round++) {
        LWLab sums[kClusterCount] = {{0, 0, 0}};
        size_t members[kClusterCount] = {0};
        for (size_t index = 0; index < count; index++) {
            double distance;
            let nearest = LWNearest(colors[index], clusters, kClusterCount, &distance);
            sums[nearest].lightness += colors[index].lightness;
            sums[nearest].a += colors[index].a;
            sums[nearest].b += colors[index].b;
            members[nearest]++;
        }
        for (int index = 0; index < kClusterCount; index++) {
            let size = (double)members[index];
            if (members[index] > 0) {
                clusters[index].color = (LWLab){sums[index].lightness / size, sums[index].a / size, sums[index].b / size};
            }
            clusters[index].share = size / (double)count;
        }
        if (memcmp(sizes, members, sizeof(sizes)) == 0) {
            return;
        }
        memcpy(sizes, members, sizeof(sizes));
    }
}

// MARK: - Choice

/// Whether a color is near-white.
static BOOL LWIsNearWhite(LWLab color) {
    return color.lightness > kNearWhiteLightness && LWChroma(color) < kPaleChroma;
}

/// Whether a color is near-black.
static BOOL LWIsNearBlack(LWLab color) {
    return color.lightness < kNearBlackLightness && LWChroma(color) < kPaleChroma;
}

/// A color with its hue but no more than a chroma.
static LWLab LWMuted(LWLab color, double lightness, double chroma) {
    let share = fmin(1, chroma / fmax(LWChroma(color), DBL_EPSILON));
    return (LWLab){lightness, color.a * share, color.b * share};
}

/// The color that stands out most by area and colorfulness together.
static LWLab LWStandout(const LWCluster *clusters) {
    var best = -1.0;
    var standout = clusters[0].color;
    for (int index = 0; index < kClusterCount; index++) {
        let weight = clusters[index].share * LWChroma(clusters[index].color);
        if (weight > best) {
            best = weight;
            standout = clusters[index].color;
        }
    }
    return standout;
}

/**
 Decides whether a book is light and which light color it has. This is the only place that does.
 @param book     The identifier the binding follows from.
 @param clusters The colors of its cover.
 @param ground   Receives the light color. Unchanged where the answer is `NO`.
 */
static BOOL LWChooseLightGround(NSString *book, const LWCluster *clusters, LWLab *ground) {
    var light = 0.0;
    var largest = (LWCluster){{0, 0, 0}, 0};
    for (int index = 0; index < kClusterCount; index++) {
        if (clusters[index].color.lightness >= kLightLightness && LWChroma(clusters[index].color) < kStrongChroma) {
            light += clusters[index].share;
            largest = clusters[index].share > largest.share ? clusters[index] : largest;
        }
    }
    let isPale = light >= kLightShare && LWChroma(largest.color) >= kPaleChroma / 2;
    if (isPale) {
        *ground = LWMuted(largest.color, kTintLightness, kTintChroma);
    } else if (book_prefers_light(book.UTF8String)) {
        let tint = LWStandout(clusters);
        // A cover without any color gives a white book instead of a gray one
        *ground = LWMuted(tint, LWChroma(tint) < kPaleChroma / 2 ? kPaperLightness : kTintLightness, kTintChroma);
    } else if (light >= kLightShare) {
        *ground = LWMuted(LWStandout(clusters), kPaperLightness, kPaperChroma);
    } else {
        return NO;
    }
    return YES;
}

/**
 Chooses the ground among the clusters of a cover.

 Next to white or black, the largest remaining cluster is often skin or a shadow. There the colorfulness counts
 as well, which finds the color a cover is recognized by. White becomes paper, as in a light book.
 */
static LWLab LWChooseGround(const LWCluster *clusters) {
    var largest = clusters[0];
    var white = 0.0, black = 0.0, alternative = 0.0, best = 0.0;
    var standout = clusters[0];
    for (int index = 0; index < kClusterCount; index++) {
        let cluster = clusters[index];
        if (cluster.share > largest.share) {
            largest = cluster;
        }
        if (LWIsNearWhite(cluster.color)) {
            white += cluster.share;
        } else if (LWIsNearBlack(cluster.color)) {
            black += cluster.share;
        } else {
            alternative = fmax(alternative, cluster.share);
            let weight = cluster.share * (LWChroma(cluster.color) + kGrayChroma);
            if (weight > best) {
                best = weight;
                standout = cluster;
            }
        }
    }

    let isWhite = LWIsNearWhite(largest.color);
    let isExtreme = isWhite || LWIsNearBlack(largest.color);
    if (isExtreme && (isWhite ? white : black) < kExtremeShare && alternative >= kAlternativeShare) {
        return standout.color;
    }
    return isWhite ? LWMuted(largest.color, kPaperLightness, kPaperChroma) : largest.color;
}

// MARK: - Results

BOOL LWCoverColorsFromPixels(NSString *book, const uint8_t *pixels, size_t count, LWCoverColors *colors) {
    LWLab *visible = calloc(count, sizeof(LWLab));
    if (visible == NULL) {
        return NO;
    }

    size_t found = 0;
    for (size_t index = 0; index < count; index++) {
        let pixel = pixels + index * LWCoverColorsBytesPerPixel;
        let alpha = pixel[3];
        if (alpha >= kVisibleAlpha) {
            visible[found++] = LWLabFromRGB(fmin(1, (double)pixel[0] / alpha), fmin(1, (double)pixel[1] / alpha),
                                            fmin(1, (double)pixel[2] / alpha));
        }
    }
    if (found > 0) {
        LWCluster clusters[kClusterCount];
        LWGather(visible, found, clusters);
        LWLab ground;
        if (!LWChooseLightGround(book, clusters, &ground)) {
            ground = LWChooseGround(clusters);
        }
        *colors = LWColorsForGround(ground);
    }
    free(visible);
    return found > 0;
}

/// The 32-bit FNV-1a hash of a name. Unlike `-hash` it is the same in every version of the system.
static uint32_t LWHash(NSString *name) {
    let bytes = [name.precomposedStringWithCanonicalMapping dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
    var hash = (uint32_t)2166136261;
    for (NSUInteger index = 0; index < bytes.length; index++) {
        hash = (hash ^ ((const uint8_t *)bytes.bytes)[index]) * 16777619;
    }
    return hash;
}

LWCoverColors LWCoverColorsFromName(NSString *book, NSString *name) {
    let hue = 2 * M_PI * LWHash(name) / ((double)UINT32_MAX + 1);
    let color = (LWLab){kNameLightness, kNameChroma * cos(hue), kNameChroma * sin(hue)};
    return LWColorsForGround(book_prefers_light(book.UTF8String) ? LWMuted(color, kTintLightness, kTintChroma) : color);
}
