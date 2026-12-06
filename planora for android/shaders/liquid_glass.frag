// FlClash prism_ui-inspired Liquid Glass specular & Fresnel sheen fragment shader.
// Draws subtle top-left refractive light, dispersion tint, and edge highlights
// over BackdropFilter-blurred surfaces without muddying typography.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uRadius;
uniform vec4 uTint;
uniform float uHighlightAlpha;

out vec4 fragColor;

float roundedBoxSDF(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  vec2 uv = FlutterFragCoord().xy;
  vec2 halfSize = max(uSize * 0.5, vec2(1.0));
  vec2 centered = uv - halfSize;
  float r = min(uRadius, min(halfSize.x, halfSize.y));
  float dist = roundedBoxSDF(centered, halfSize, r);
  if (dist > 0.5) {
    fragColor = vec4(0.0);
    return;
  }

  vec2 norm = uv / max(uSize, vec2(1.0));
  float edgeBand = clamp(1.0 - abs(dist) / 3.2, 0.0, 1.0);
  float topLeft = clamp(1.15 - (norm.x * 0.55 + norm.y * 0.85), 0.0, 1.0);
  float bottomRight = clamp((norm.x * 0.45 + norm.y * 0.75) - 0.15, 0.0, 1.0);

  // Subtle chromatic rim + top specular reflection matching Apple/FlClash Liquid Glass.
  float specular = pow(clamp(1.0 - norm.y * 1.45, 0.0, 1.0), 2.2) * 0.35;
  float rim = edgeBand * (0.42 * topLeft + 0.16 * bottomRight);
  float alpha = clamp((uTint.a * 0.65) + (specular + rim) * uHighlightAlpha, 0.0, 0.92);

  vec3 glassColor = mix(uTint.rgb, vec3(1.0), clamp(specular * 0.6 + rim * 0.75, 0.0, 1.0));
  // Subtle micro-dispersion near curved rim corners.
  glassColor.r += edgeBand * (1.0 - norm.x) * 0.018 * uHighlightAlpha;
  glassColor.b += edgeBand * norm.x * 0.022 * uHighlightAlpha;

  fragColor = vec4(clamp(glassColor, 0.0, 1.0) * alpha, alpha);
}
