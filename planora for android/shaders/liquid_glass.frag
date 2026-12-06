// Glisse-inspired optical Liquid Glass specular, Fresnel bevel & dispersion fragment shader.
// Preserves crisp transparency through BackdropFilter-blurred surfaces with jewel-like rim light.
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
  float innerDist = max(-dist, 0.0);
  float edgeBand = exp(-innerDist / 2.2);
  float innerBevel = smoothstep(5.0, 0.0, innerDist);
  float topLeft = clamp(1.22 - (norm.x * 0.58 + norm.y * 0.92), 0.0, 1.0);
  float bottomRight = clamp((norm.x * 0.42 + norm.y * 0.78) - 0.22, 0.0, 1.0);

  // Glisse curved lens sheen: bright top-edge specular + razor Fresnel rim + clear center.
  float specular = pow(clamp(1.0 - norm.y * 1.65, 0.0, 1.0), 2.5) * 0.26;
  float rim = edgeBand * (0.64 * topLeft + 0.28 * bottomRight) + innerBevel * 0.10;
  float alpha = clamp((uTint.a * 0.44) + (specular + rim) * uHighlightAlpha, 0.0, 0.78);

  vec3 glassColor = mix(uTint.rgb, vec3(1.0), clamp(specular * 0.55 + rim * 0.85, 0.0, 1.0));
  glassColor.r += edgeBand * (1.0 - norm.x) * 0.032 * uHighlightAlpha;
  glassColor.b += edgeBand * norm.x * 0.038 * uHighlightAlpha;

  fragColor = vec4(clamp(glassColor, 0.0, 1.0) * alpha, alpha);
}
