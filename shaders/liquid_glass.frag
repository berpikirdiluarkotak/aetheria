#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uLightPos;
uniform float uRadius;
uniform float uTime;
uniform float uIsDark;
uniform vec4 uTintColor;

out vec4 fragColor;

// Continuous rounded box / squircle approximation SDF
float sdSquircle(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  float corner = pow(pow(max(q.x, 0.0), 2.4) + pow(max(q.y, 0.0), 2.4), 1.0 / 2.4);
  return min(max(q.x, q.y), 0.0) + corner - r;
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 halfSize = max(uSize * 0.5, vec2(1.0));
  vec2 p = pos - halfSize;
  float r = min(uRadius, min(halfSize.x, halfSize.y));

  float dist = sdSquircle(p, halfSize - vec2(0.5), r);
  if (dist > 0.5) {
    fragColor = vec4(0.0);
    return;
  }

  vec2 uv = pos / max(uSize, vec2(1.0));
  vec2 lightDir = normalize(uLightPos - uv + vec2(0.0001));
  vec2 edgeNormal = normalize(p + vec2(0.0001));

  // Directional specular rim lighting driven by gyroscope / cursor light position
  float rimFactor = smoothstep(-5.5, -0.4, dist);
  float directional = clamp(dot(edgeNormal, normalize(uLightPos - vec2(0.5))) * 0.5 + 0.5, 0.0, 1.0);
  float diagonal = clamp((1.0 - uv.x * 0.55 - uv.y * 0.45), 0.0, 1.0);
  float specWeight = mix(0.14, 0.65, pow(mix(diagonal, directional, 0.55), 1.6));

  // Subtle chromatic edge refraction band inside the outer ~3px optical bevel
  float bevel = smoothstep(-4.0, -0.8, dist) * (1.0 - smoothstep(-0.8, 0.2, dist));
  vec3 chromaRim = vec3(
    0.96 + 0.04 * sin(uv.x * 8.0 + uTime * 0.4),
    0.98 + 0.02 * cos(uv.y * 7.0),
    1.00
  );

  // Inner subtle dome sheen
  float innerGlow = exp(-dot(uv - uLightPos, uv - uLightPos) * 3.5) * (uIsDark > 0.5 ? 0.10 : 0.22);

  vec3 baseCol = uTintColor.rgb;
  float baseAlpha = uTintColor.a;

  // Specular rim stroke (1.0px bright top-left, softer bottom-right)
  float crispBorder = smoothstep(-1.6, -0.35, dist);
  vec3 rimColor = chromaRim * (uIsDark > 0.5 ? 0.92 : 1.0);

  vec3 finalRgb = mix(baseCol, rimColor, clamp(bevel * 0.22 + crispBorder * specWeight * 0.72, 0.0, 0.9));
  finalRgb += vec3(innerGlow);

  float finalAlpha = clamp(
    baseAlpha + crispBorder * (uIsDark > 0.5 ? 0.34 : 0.48) * specWeight + innerGlow * 0.35,
    0.0,
    0.96
  );

  // Premultiplied alpha output for Flutter FragmentShader
  fragColor = vec4(finalRgb * finalAlpha, finalAlpha);
}
