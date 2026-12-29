#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uIntensity;
uniform vec3 uColor0;
uniform vec3 uColor1;
uniform vec3 uColor2;
uniform vec3 uColor3;
uniform vec3 uColor4;
uniform vec3 uColor5;

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

// Quintic-smoothed value noise for velvety zero-grain gradients
float valueNoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 2-octave ultra-low-frequency fBM for silky, blurred smoky clouds (zero sharp edges or grain)
float softCloud(vec2 p) {
  float v = 0.64 * valueNoise(p);
  mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
  v += 0.36 * valueNoise(rot * p * 1.65 + vec2(2.3, 5.7));
  return v;
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 res = max(uSize, vec2(1.0));
  vec2 uv = fragCoord / res;
  vec2 p = (fragCoord - 0.5 * res) / min(res.x, res.y);

  // Smooth, random-like organic smoke drift (continuous unwrapped time)
  float t = uTime * 0.22;

  vec2 flow1 = vec2(
    softCloud(p * 0.78 + vec2(t * 0.38, -t * 0.27)),
    softCloud(p * 0.78 + vec2(-t * 0.33 + 4.1, t * 0.25 + 1.8))
  );
  vec2 flow2 = vec2(
    softCloud(p * 0.92 + 1.25 * flow1 + vec2(t * 0.21 + 2.4, t * 0.30 + 6.1)),
    softCloud(p * 0.92 + 1.25 * flow1 + vec2(-t * 0.25 + 7.9, -t * 0.18 + 3.0))
  );

  float cloudA = softCloud(p * 0.82 + 1.15 * flow2 + vec2(t * 0.16, -t * 0.19));
  float cloudB = softCloud(p * 0.95 - 1.10 * flow1 + vec2(-t * 0.18 + 5.2, t * 0.15 + 2.6));
  float cloudC = softCloud(p * 0.72 + 1.05 * (flow1 - flow2) + vec2(t * 0.14 + 8.7, t * 0.22));

  // Rich blending of real album cover colors across the drifting smoke
  vec3 tint0 = mix(uColor0, uColor1, smoothstep(0.16, 0.84, cloudA));
  vec3 tint1 = mix(uColor2, uColor3, smoothstep(0.18, 0.82, cloudB));
  vec3 tint2 = mix(uColor4, uColor5, smoothstep(0.20, 0.80, cloudC));

  vec3 mist = mix(tint0, tint1, smoothstep(0.22, 0.80, flow2.x));
  mist = mix(mist, tint2, smoothstep(0.24, 0.82, flow2.y) * 0.68);

  // Album-tinted deep atmospheric base (rich color, never pitch black, never harsh)
  vec3 deepBase = mix(
    vec3(0.035, 0.038, 0.052),
    (uColor0 * 0.45 + uColor1 * 0.30 + uColor2 * 0.25) * 0.42,
    0.85
  );

  float smokeDensity = smoothstep(0.12, 0.86, (cloudA * 0.45 + cloudB * 0.35 + cloudC * 0.20));
  float brightness = (0.72 + 0.16 * uIntensity);
  vec3 color = mix(deepBase, mist * brightness, smokeDensity * 0.92);

  // Soft cinematic scrim so white lyrics stay crystal clear without crushing colors to black
  float vignette = 1.0 - smoothstep(0.45, 1.45, length(p)) * 0.24;
  float topScrim = mix(0.82, 0.98, smoothstep(0.0, 0.22, uv.y));
  float bottomScrim = mix(1.0, 0.56, smoothstep(0.55, 1.0, uv.y));
  color *= vignette * topScrim * bottomScrim;

  // Micro-dither (< 1/255) to eliminate 8-bit OLED banding
  float dither = (fract(sin(dot(fragCoord, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
  fragColor = vec4(clamp(color + dither, 0.0, 1.0), 1.0);
}
