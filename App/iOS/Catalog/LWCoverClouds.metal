#include <metal_stdlib>
using namespace metal;

/// Screen position from zero at the top left to one at the bottom right.
struct CloudVertex {
    float4 position [[position]];
    float2 place;
};

/// One triangle covers the whole layer without a vertex buffer.
vertex CloudVertex cloudVertex(uint index [[vertex_id]]) {
    float2 corner = float2((index << 1) & 2, index & 2);
    return {float4(corner.x * 2 - 1, 1 - corner.y * 2, 0, 1), corner};
}

/// Integer hashing gives the same pattern on every GPU.
static float cloudHash(int2 cell) {
    uint value = uint(cell.x) * 374761393u + uint(cell.y) * 668265263u;
    value = (value ^ (value >> 13)) * 1274126177u;
    return float((value ^ (value >> 16)) & 0xffffu) / 65535.0;
}

/// Smooth noise from zero to one with one random value per cell corner.
static float cloudNoise(float2 point) {
    int2 cell = int2(floor(point));
    float2 part = fract(point);
    part = part * part * part * (part * (part * 6 - 15) + 10);
    return mix(mix(cloudHash(cell), cloudHash(cell + int2(1, 0)), part.x),
               mix(cloudHash(cell + int2(0, 1)), cloudHash(cell + int2(1, 1)), part.x), part.y);
}

/// Three octaves keep the edges soft.
static float cloudLayers(float2 point) {
    return (cloudNoise(point) * 6 + cloudNoise(point * 2.03 + 11.7) * 2 + cloudNoise(point * 4.01 + 37.3)) / 9;
}

/**
 Mixes four cover colors through a field that is bent by a second, slower field.
 @param colors Red, green and blue of each cloud.
 @param state Drift in cells, width divided by height, and maximum opacity.
 */
fragment float4 cloudFragment(CloudVertex in [[stage_in]],
                              constant float4 *colors [[buffer(0)]],
                              constant float4 &state [[buffer(1)]]) {
    float drift = state.x;
    /// The screen height spans under two cells, so each cloud is about as large as the cover.
    float2 point = in.place * float2(state.y, 1) * 1.8;
    float2 bend = float2(cloudLayers(point + float2(drift, -drift * 0.6)),
                         cloudLayers(point + float2(5.2 - drift * 0.7, 1.3 + drift)));
    point += (bend - 0.5) * 1.2;
    float3 color = 0;
    float total = 0;
    for (int index = 0; index < 4; index++) {
        /// Every color drifts in its own direction.
        float angle = index * 1.571 + 0.6;
        float amount = cloudLayers(point + float2(index * 19.1, index * 7.7) + drift * float2(cos(angle), sin(angle)));
        amount = smoothstep(0.2, 0.8, amount) + 0.02;
        amount *= amount * amount;
        color += colors[index].rgb * amount;
        total += amount;
    }
    float density = mix(0.35, 1.0, smoothstep(0.25, 0.75, cloudLayers(point * 1.1 + float2(71.3, 23.9) - drift * 0.5)));
    float opacity = state.z * density;
    /// Half a color step of noise hides banding in the wide gradients.
    float grain = (cloudHash(int2(in.position.xy)) - 0.5) / 255;
    return float4(saturate(color / total * opacity + grain), opacity);
}
