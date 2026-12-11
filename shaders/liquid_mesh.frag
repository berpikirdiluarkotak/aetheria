#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uAudioEnergy;
uniform vec4 uColorPrimary;
uniform vec4 uColorSecondary;
uniform vec4 uColorAccent;
uniform vec4 uColorBase;

out vec4 fragColor;

vec3 mod289(vec3 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec2 mod289(vec2 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec3 permute(vec3 x) { return mod289(((x * 34.0) + 1.0) * x); }

float snoise(vec2 v) {
  const vec4 C = vec4(
    0.211324865405187,
    0.366025403784439,
    -0.577350269189626,
    0.024390243902439
  );
  vec2 i  = floor(v + dot(v, C.yy));
  vec2 x0 = v - i + dot(i, C.xx);
  vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
  vec4 x12 = x0.xyxy + C.xxzz;
  x12.xy -= i1;
  i = mod289(i);
  vec3 p = permute(
    permute(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0)
  );
  vec3 m = max(
    0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)),
    0.0
  );
  m = m * m;
  m = m * m;
  vec3 x = 2.0 * fract(p * C.www) - 1.0;
  vec3 h = abs(x) - 0.5;
  vec3 ox = floor(x + 0.5);
  vec3 a0 = x - ox;
  m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
  vec3 g;
  g.x  = a0.x  * x0.x  + h.x  * x0.y;
  g.yz = a0.yz * x12.xz + h.yz * x12.yw;
  return 130.0 * dot(m, g);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);
  vec2 st = vec2((uv.x - 0.5) * aspect + 0.5, uv.y);

  // Organic 18-25s breathing cycle modulated gently by audio pulse
  float t = uTime * 0.28;
  float pulse = 1.0 + uAudioEnergy * 0.08;

  // Domain warp using multi-octave simplex noise
  float n1 = snoise(st * 1.45 + vec2(t * 0.35, -t * 0.22));
  float n2 = snoise(st * 2.10 + vec2(-t * 0.25, t * 0.31) + n1 * 0.45);
  vec2 warped = st + vec2(n1, n2) * 0.18 * pulse;

  // 4 drifting mesh focal points
  vec2 p1 = vec2(0.25 + 0.18 * sin(t * 0.70), 0.28 + 0.16 * cos(t * 0.55));
  vec2 p2 = vec2(0.76 + 0.16 * cos(t * 0.62), 0.34 + 0.18 * sin(t * 0.48));
  vec2 p3 = vec2(0.35 + 0.20 * cos(t * 0.52), 0.74 + 0.15 * sin(t * 0.66));
  vec2 p4 = vec2(0.72 + 0.15 * sin(t * 0.44), 0.76 + 0.14 * cos(t * 0.58));

  float w1 = exp(-3.2 * dot(warped - p1, warped - p1));
  float w2 = exp(-2.9 * dot(warped - p2, warped - p2));
  float w3 = exp(-3.4 * dot(warped - p3, warped - p3));
  float w4 = exp(-2.6 * dot(warped - p4, warped - p4));
  float wSum = w1 + w2 + w3 + w4 + 0.35;

  vec3 col = (
    uColorPrimary.rgb * w1 +
    uColorSecondary.rgb * w2 +
    uColorAccent.rgb * w3 +
    uColorBase.rgb * (w4 + 0.35)
  ) / wSum;

  // Subtle ambient vignette & 8-bit dither to prevent gradient banding
  float dither = fract(sin(dot(FlutterFragCoord().xy, vec2(12.9898, 78.233))) * 43758.5453);
  col += (dither - 0.5) * (1.0 / 255.0);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
