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
  float specWeight = mix(0.20, 0.85, pow(mix(diagonal, directional, 0.62), 1.45));

  // Apple Liquid Glass optical chromatic bevel + inner curved meniscus dispersion
  float bevel = smoothstep(-6.0, -0.9, dist) * (1.0 - smoothstep(-0.9, 0.2, dist));
  vec3 chromaRim = vec3(
    0.94 + 0.06 * sin(uv.x * 9.0 + uTime * 0.4),
    0.97 + 0.03 * cos(uv.y * 8.0),
    1.00
  );

  // Curved top-down specular catchlight + pointer caustic sheen
  float topSheen = exp(-uv.y * 4.2) * (uIsDark > 0.5 ? 0.12 : 0.28);
  float innerGlow = exp(-dot(uv - uLightPos, uv - uLightPos) * 2.8) * (uIsDark > 0.5 ? 0.16 : 0.30);

  vec3 baseCol = uTintColor.rgb;
  float baseAlpha = uTintColor.a;

  // Crisp 1.2px specular rim stroke + secondary optical inner lip
  float crispBorder = smoothstep(-1.8, -0.30, dist);
  vec3 rimColor = chromaRim * (uIsDark > 0.5 ? 0.98 : 1.0);

  vec3 finalRgb = mix(baseCol, rimColor, clamp(bevel * 0.32 + crispBorder * specWeight * 0.86, 0.0, 0.94));
  finalRgb += vec3(innerGlow + topSheen);

  float finalAlpha = clamp(
    baseAlpha + crispBorder * (uIsDark > 0.5 ? 0.46 : 0.58) * specWeight + (innerGlow + topSheen) * 0.42,
    0.0,
    0.94
  );

  // Premultiplied alpha output for Flutter FragmentShader
  fragColor = vec4(finalRgb * finalAlpha, finalAlpha);
}
