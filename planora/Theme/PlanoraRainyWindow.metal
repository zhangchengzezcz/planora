#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

namespace {

inline float3 rainyHash31(float p) {
    float3 p3 = fract(float3(p) * float3(0.1031, 0.11369, 0.13787));
    p3 += dot(p3, p3.yzx + 19.19);
    return fract(float3((p3.x + p3.y) * p3.z, (p3.x + p3.z) * p3.y, (p3.y + p3.z) * p3.x));
}

inline float rainyNoise(float t) {
    return sin(t + sin(t * 2.13 + 0.7) * 0.55) * 0.5 + 0.5;
}

// Micro condensation droplets static on the pane.
inline float staticDropsLayer(float2 uv, float t) {
    uv *= 38.0;
    float2 id = floor(uv);
    uv = fract(uv) - 0.5;
    float3 n = rainyHash31(id.x * 107.45 + id.y * 3543.654);
    float2 p = (n.xy - 0.5) * 0.72;
    float d = length(uv - p);
    float fade = 1.0 - smoothstep(0.025, 0.98, fract(t * 0.04 + n.z));
    float c = (1.0 - smoothstep(0.06, 0.29, d)) * fract(n.z * 10.0) * fade;
    return c;
}

// Gravity-driven sliding droplets that snake down the glass and wipe fog trails (+Y down).
inline float2 slidingDropLayer(float2 uv, float t, float scale) {
    float2 scaled = uv * scale;
    float2 aspect = float2(2.0, 1.0);
    float2 box = scaled * aspect;

    // Move grid cells downward smoothly (+Y down means subtracting from Y).
    box.y -= t * 0.24;

    float2 id = floor(box);
    float colShift = fract(sin(id.x * 71.37) * 43758.5453);
    box.y += colShift;
    id = floor(box);

    float3 n = rainyHash31(id.x * 35.2 + id.y * 2376.1);
    float2 st = fract(box) - float2(0.5, 0.0);

    // Organic sinusoidal path around dust specks (depends on screen Y so trail aligns).
    float x = (n.x - 0.5) * 0.72;
    float w = scaled.y * 9.5;
    float wiggle = sin(3.0 * w) * pow(sin(w), 6.0);
    x += (0.34 - abs(x)) * wiggle * 0.40;

    // Hang briefly then accelerate downward from top (0.14) toward bottom (0.86).
    float phase = fract(t * 0.16 + n.z);
    float dropY = mix(0.16, 0.84, pow(phase, 1.75));
    float xDist = (st.x - x) * 0.5;
    float yDist = st.y - dropY;

    // Smoothly fade near every cell boundary so adjacent grid cells never show visible seams.
    float cellFade = smoothstep(0.0, 0.08, st.y)
                   * (1.0 - smoothstep(0.92, 1.0, st.y))
                   * (1.0 - smoothstep(0.36, 0.48, abs(st.x)));

    // Slightly elongated tear-drop dome in physical screen proportions.
    float dropRad = length(float2(xDist, yDist * 0.85));
    float mainDrop = (1.0 - smoothstep(0.018, 0.052, dropRad)) * cellFade;

    // Trailing micro-droplets left above the descending drop (st.y < dropY).
    float aboveMask = 1.0 - smoothstep(dropY - 0.04, dropY + 0.02, st.y);
    float trailTaper = smoothstep(0.04, 0.16, st.y) * smoothstep(-0.02, 0.36, dropY - st.y);
    float trailR = sqrt(max(trailTaper, 0.0));
    float wakeY = (fract(scaled.y * 7.5) - 0.5) / 7.5;
    float wakeDist = length(float2(xDist, wakeY));
    float trailDrops = (1.0 - smoothstep(0.010, 0.032 * max(trailR, 0.25), wakeDist)) * aboveMask * trailTaper * cellFade;

    // Continuous wiped fog-free trail path left behind the drop.
    float trailWidth = (1.0 - smoothstep(0.016, 0.048 * max(trailR, 0.35), abs(xDist))) * aboveMask * trailTaper * cellFade;
    float fogCleared = clamp(max(mainDrop, trailWidth * 0.92), 0.0, 1.0);
    float heightMask = max(mainDrop, trailDrops * 0.85);
    return float2(heightMask, fogCleared);
}

inline float2 evaluateRainField(float2 uv, float t, float rainAmount) {
    float s = staticDropsLayer(uv, t) * rainAmount;
    float2 l1 = slidingDropLayer(uv, t * 0.95, 3.2) * rainAmount;
    float2 l2 = slidingDropLayer(uv * 1.18 + float2(1.37, 2.91), t * 1.22, 5.4) * rainAmount;

    float c = clamp(s * 0.52 + l1.x + l2.x * 0.85, 0.0, 1.0);
    float cleared = clamp(max(l1.y, l2.y * 0.88), 0.0, 1.0);
    return float2(c, cleared);
}

} // namespace

[[ stitchable ]] half4 rainyWindow(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float time,
    float rainAmount,
    float isDark
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float minDim = max(min(safeSize.x, safeSize.y), 1.0);
    float2 uv = (position - 0.5 * safeSize) / safeSize.y;

    float clampedRain = clamp(rainAmount, 0.0, 1.0);
    float t = fmod(time, 3600.0);

    float2 field = evaluateRainField(uv, t, clampedRain);
    float dropHeight = field.x;
    float trailCleared = field.y;

    // Finite-difference optical normal of each water droplet dome.
    float2 eps = float2(1.1 / safeSize.y, 0.0);
    float cx = evaluateRainField(uv + eps.xy, t, clampedRain).x;
    float cy = evaluateRainField(uv + eps.yx, t, clampedRain).x;
    float2 normal = float2(cx - dropHeight, cy - dropHeight);

    // Refract background pixels through droplet lenses (strong optical bend inside droplets).
    float refractionPx = mix(22.0, 38.0, clampedRain);
    float2 refractedPos = position + normal * (refractionPx * 14.0);
    refractedPos = clamp(refractedPos, float2(0.0), safeSize - 1.0);
    half4 sharpSample = layer.sample(refractedPos);

    // Softly defocused multi-tap glass blur where the window is fogged up.
    float fogAmount = clamp((1.0 - trailCleared) * (0.68 + 0.24 * clampedRain), 0.0, 0.94);
    float blurRadius = mix(1.5, 9.5, fogAmount) * (minDim / 680.0);
    half4 blurred = half4(0.0h);
    blurred += layer.sample(clamp(refractedPos + float2(-blurRadius, -blurRadius), float2(0.0), safeSize - 1.0));
    blurred += layer.sample(clamp(refractedPos + float2(blurRadius, -blurRadius), float2(0.0), safeSize - 1.0));
    blurred += layer.sample(clamp(refractedPos + float2(-blurRadius, blurRadius), float2(0.0), safeSize - 1.0));
    blurred += layer.sample(clamp(refractedPos + float2(blurRadius, blurRadius), float2(0.0), safeSize - 1.0));
    blurred += sharpSample;
    blurred *= 0.2h;

    // Drops & wiped trails reveal crisp refracted forest/city pixels; fogged area diffuses softly.
    float dropSharpness = clamp(max(dropHeight * 1.15, trailCleared * 0.92), 0.0, 1.0);
    half3 rgb = mix(blurred.rgb, sharpSample.rgb, half(dropSharpness));

    // Atmospheric steam condensation veil (cool misty ivory by day, rainy night slate by night).
    half3 steamTint = (isDark > 0.5)
        ? half3(0.08h, 0.12h, 0.17h)
        : half3(0.88h, 0.92h, 0.91h);
    half steamAlpha = half(fogAmount * ((isDark > 0.5) ? 0.34 : 0.42));
    rgb = mix(rgb, steamTint, steamAlpha);

    // Subtle meniscus refraction rim highlight & bottom shadow derived physically from dome normal.
    float normalMag = length(normal);
    float rimGlow = clamp(normalMag * 2.2, 0.0, 1.0);
    float topHighlight = clamp((-normal.y - normal.x * 0.4) * 3.8, 0.0, 1.0) * dropHeight;
    float bottomEdge = clamp((normal.y + normal.x * 0.3) * 3.2, 0.0, 1.0) * dropHeight;

    rgb += half3(1.0h) * half(topHighlight * ((isDark > 0.5) ? 0.24 : 0.34));
    rgb -= half3(0.18h) * half(bottomEdge * ((isDark > 0.5) ? 0.35 : 0.28));
    rgb = mix(rgb, rgb * half3(1.06h), half(rimGlow * 0.18));

    return half4(clamp(rgb, half3(0.0h), half3(1.0h)), 1.0h);
}
