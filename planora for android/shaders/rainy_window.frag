#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uRainAmount;
uniform float uIsDark;
uniform sampler2D uPhoto;
uniform sampler2D uFogTex;

out vec4 fragColor;

vec3 rainyHash31(float p) {
  vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.11369, 0.13787));
  p3 += dot(p3, p3.yzx + 19.19);
  return fract(vec3(
    (p3.x + p3.y) * p3.z,
    (p3.x + p3.z) * p3.y,
    (p3.y + p3.z) * p3.x
  ));
}

float staticDropsLayer(vec2 uv, float t) {
  uv *= 38.0;
  vec2 id = floor(uv);
  uv = fract(uv) - 0.5;
  vec3 n = rainyHash31(id.x * 107.45 + id.y * 3543.654);
  vec2 p = (n.xy - 0.5) * 0.72;
  float d = length(uv - p);
  float fade = 1.0 - smoothstep(0.025, 0.98, fract(t * 0.04 + n.z));
  return (1.0 - smoothstep(0.06, 0.29, d)) * fract(n.z * 10.0) * fade;
}

vec2 slidingDropLayer(vec2 uv, float t, float scale) {
  vec2 scaled = uv * scale;
  vec2 aspect = vec2(2.0, 1.0);
  vec2 box = scaled * aspect;
  box.y -= t * 0.24;

  vec2 id = floor(box);
  float colShift = fract(sin(id.x * 71.37) * 43758.5453);
  box.y += colShift;
  id = floor(box);

  vec3 n = rainyHash31(id.x * 35.2 + id.y * 2376.1);
  vec2 st = fract(box) - vec2(0.5, 0.0);

  // Organic sinusoidal path around dust specks (depends on screen Y so trail aligns).
  float x = (n.x - 0.5) * 0.72;
  float w = scaled.y * 9.5;
  float wiggle = sin(3.0 * w) * pow(sin(w), 6.0);
  x += (0.34 - abs(x)) * wiggle * 0.40;

  // Hang briefly then accelerate downward from top toward bottom.
  float phase = fract(t * 0.16 + n.z);
  float dropY = mix(0.16, 0.84, pow(phase, 1.75));
  float xDist = (st.x - x) * 0.5;
  float yDist = st.y - dropY;

  // Smoothly fade near every cell boundary so adjacent grid cells never show seams.
  float cellFade = smoothstep(0.0, 0.08, st.y)
                 * (1.0 - smoothstep(0.92, 1.0, st.y))
                 * (1.0 - smoothstep(0.36, 0.48, abs(st.x)));

  float dropRad = length(vec2(xDist, yDist * 0.85));
  float mainDrop = (1.0 - smoothstep(0.018, 0.052, dropRad)) * cellFade;

  float aboveMask = 1.0 - smoothstep(dropY - 0.04, dropY + 0.02, st.y);
  float trailTaper = smoothstep(0.04, 0.16, st.y) * smoothstep(-0.02, 0.36, dropY - st.y);
  float trailR = sqrt(max(trailTaper, 0.0));
  float wakeY = (fract(scaled.y * 7.5) - 0.5) / 7.5;
  float wakeDist = length(vec2(xDist, wakeY));
  float trailDrops = (1.0 - smoothstep(0.010, 0.032 * max(trailR, 0.25), wakeDist)) * aboveMask * trailTaper * cellFade;

  float trailWidth = (1.0 - smoothstep(0.016, 0.048 * max(trailR, 0.35), abs(xDist))) * aboveMask * trailTaper * cellFade;
  float fogCleared = clamp(max(mainDrop, trailWidth * 0.92), 0.0, 1.0);
  return vec2(max(mainDrop, trailDrops * 0.85), fogCleared);
}

vec2 evaluateRainField(vec2 uv, float t, float rainAmount) {
  float s = staticDropsLayer(uv, t) * rainAmount;
  vec2 l1 = slidingDropLayer(uv, t * 0.95, 3.2) * rainAmount;
  vec2 l2 = slidingDropLayer(uv * 1.18 + vec2(1.37, 2.91), t * 1.22, 5.4) * rainAmount;
  float c = clamp(s * 0.52 + l1.x + l2.x * 0.85, 0.0, 1.0);
  float cleared = clamp(max(l1.y, l2.y * 0.88), 0.0, 1.0);
  return vec2(c, cleared);
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 normUv = clamp(pos / safeSize, 0.0, 1.0);
  vec2 aspectUv = (pos - 0.5 * safeSize) / safeSize.y;

  float rain = clamp(uRainAmount, 0.0, 1.0);
  float t = mod(uTime, 3600.0);

  vec2 field = evaluateRainField(aspectUv, t, rain);
  float dropHeight = field.x;
  float trailCleared = field.y;

  vec2 eps = vec2(1.1 / safeSize.y, 0.0);
  float cx = evaluateRainField(aspectUv + eps.xy, t, rain).x;
  float cy = evaluateRainField(aspectUv + eps.yx, t, rain).x;
  vec2 normal = vec2(cx - dropHeight, cy - dropHeight);

  // Refract real photo UV through each droplet lens.
  vec2 refrUv = clamp(normUv + normal * mix(0.06, 0.11, rain), 0.0, 1.0);
  vec3 sharp = texture(uPhoto, refrUv).rgb;

  // Optical fog diffusion inside steamed areas outside rain trails.
  float fogAmount = clamp((1.0 - trailCleared) * (0.68 + 0.24 * rain), 0.0, 0.94);
  float spread = mix(0.002, 0.012, fogAmount);
  vec3 blurred = (
    texture(uPhoto, clamp(refrUv + vec2(-spread, -spread), 0.0, 1.0)).rgb +
    texture(uPhoto, clamp(refrUv + vec2(spread, -spread), 0.0, 1.0)).rgb +
    texture(uPhoto, clamp(refrUv + vec2(-spread, spread), 0.0, 1.0)).rgb +
    texture(uPhoto, clamp(refrUv + vec2(spread, spread), 0.0, 1.0)).rgb +
    sharp
  ) * 0.2;

  float dropSharp = clamp(max(dropHeight * 1.15, trailCleared * 0.92), 0.0, 1.0);
  vec3 rgb = mix(blurred, sharp, dropSharp);

  // Real DSLR photographic condensation micro-beads high-pass modulated onto fogged pane.
  float fogGrain = texture(uFogTex, normUv).r - 0.5;
  rgb += fogGrain * (0.22 * fogAmount);

  vec3 steamTint = (uIsDark > 0.5)
    ? vec3(0.08, 0.12, 0.17)
    : vec3(0.88, 0.92, 0.91);
  float steamAlpha = fogAmount * ((uIsDark > 0.5) ? 0.34 : 0.42);
  rgb = mix(rgb, steamTint, steamAlpha);

  // Meniscus rim highlight & bottom shadow derived from droplet dome normal.
  float normalMag = length(normal);
  float topHighlight = clamp((-normal.y - normal.x * 0.4) * 3.8, 0.0, 1.0) * dropHeight;
  float bottomEdge = clamp((normal.y + normal.x * 0.3) * 3.2, 0.0, 1.0) * dropHeight;
  rgb += vec3(1.0) * (topHighlight * ((uIsDark > 0.5) ? 0.24 : 0.34));
  rgb -= vec3(0.18) * (bottomEdge * ((uIsDark > 0.5) ? 0.35 : 0.28));
  rgb = mix(rgb, rgb * 1.06, clamp(normalMag * 2.2, 0.0, 1.0) * 0.18);

  fragColor = vec4(clamp(rgb, 0.0, 1.0), 1.0);
}
