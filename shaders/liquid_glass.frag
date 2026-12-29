#include <flutter/runtime_effect.glsl>

// Automatically injected by Flutter Impeller ImageFilter.shader:
uniform vec2 u_size;

// Custom uniforms (all in logical dp — auto-calibrated against u_size):
uniform vec2 u_screen_logical; // logical screen width & height (MediaQuery.sizeOf)
uniform float u_radius;        // corner radius in dp
uniform float u_refract;       // curved bevel refraction strength in dp
uniform float u_chromatic;     // physical RGB prism dispersion at curved bevel in dp
uniform float u_zoom;          // crystal convex center magnification (e.g. 1.14)
uniform float u_bevel;         // curved glass bevel width in dp (e.g. 16.0)
uniform float u_is_dark;       // 1.0 = dark theme, 0.0 = light theme
uniform vec4 u_tint;           // subtle adaptive crystal tint (rgba)
uniform vec4 u_bounds;         // exact widget rect in logical dp (x, y, w, h)

// Automatically injected by Flutter Impeller ImageFilter.shader:
uniform sampler2D u_texture_input;

out vec4 frag_color;

vec2 toTexUv(vec2 topLeftUv) {
  vec2 c = clamp(topLeftUv, vec2(0.001), vec2(0.999));
#ifdef IMPELLER_TARGET_OPENGLES
  c.y = 1.0 - c.y;
#endif
  return c;
}

void main() {
  vec2 size = max(u_size, vec2(2.0));
  vec2 fragPx = FlutterFragCoord().xy;

  // Detect if Impeller gave us a local cropped snapshot vs full-screen snapshot
  bool hasBounds = (u_bounds.z > 2.0 && u_bounds.w > 2.0);
  float screenRatioX = size.x / max(1.0, u_screen_logical.x);
  float screenRatioY = size.y / max(1.0, u_screen_logical.y);
  // Full-screen Impeller backdrop matches screen aspect ratio & >= 0.9x DPR;
  // local cropped backdrop is significantly smaller than full screen on at least one axis.
  bool isLocalTarget = (!hasBounds) ||
      (size.x < u_screen_logical.x * 0.85 || size.y < u_screen_logical.y * 0.85) &&
          (abs(screenRatioX - screenRatioY) > 0.15 ||
              size.x <= u_bounds.z * 5.0 + 16.0);

  // Calibrate dp->px scale accurately for BOTH full-screen AND local cropped targets:
  float coordScale = (isLocalTarget && hasBounds)
      ? clamp(size.x / max(1.0, u_bounds.z), 0.5, 5.0)
      : clamp(screenRatioX, 0.5, 5.0);
  vec2 scaledOrigin = u_bounds.xy * coordScale;
  vec2 scaledSize = u_bounds.zw * coordScale;

  vec2 boxOrigin = isLocalTarget ? vec2(0.0) : scaledOrigin;
  vec2 boxSize = isLocalTarget ? size : scaledSize;
  vec2 halfSize = boxSize * 0.5;
  vec2 boxCenter = boxOrigin + halfSize;
  vec2 p = fragPx - boxCenter;

  // Smooth uniform-only safety check (NEVER use per-pixel step() which slices
  // circle buttons vertically when sliding a page!):
  float validBox = (boxSize.x > 4.0 && boxSize.y > 4.0) ? 1.0 : 0.0;

  float minHalf = min(halfSize.x, halfSize.y);

  // Rounded-rectangle signed distance field in widget space
  float r = clamp(u_radius * coordScale, 0.0, max(0.0, minHalf - 0.5));
  vec2 b = halfSize - vec2(r);
  vec2 q = abs(p) - b;
  float sd = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;

  // Smooth outward unit normal of the rounded-rectangle SDF
  vec2 sgn = vec2(p.x >= 0.0 ? 1.0 : -1.0, p.y >= 0.0 ? 1.0 : -1.0);
  vec2 grad = (q.x > 0.0 || q.y > 0.0)
      ? sgn * max(q, vec2(0.0))
      : ((q.x > q.y) ? vec2(sgn.x, 0.0) : vec2(0.0, sgn.y));
  float glen = length(grad);
  vec2 n = (glen > 0.0001) ? (grad / glen) : vec2(0.0, -1.0);

  // Spherical-dome curved glass bevel profile (Apple Liquid Glass physics)
  float bevelPx = clamp(u_bevel * coordScale, 4.0, max(4.0, minHalf * 0.85));
  float distIn = clamp(-sd, 0.0, bevelPx);
  float t = distIn / bevelPx;          // 0.0 at outer edge -> 1.0 at interior
  float invT = 1.0 - t;                // 1.0 at outer edge -> 0.0 at interior

  // Quarter-circle dome height & optical slope dh/dt
  float domeH = sqrt(max(0.0001, 1.0 - invT * invT));
  float slope = clamp(invT / max(0.22, domeH), 0.0, 4.5);
  float rimBend = smoothstep(0.0, 1.0, invT) * (slope / 4.5);
  float edgeCurve = pow(clamp(invT, 0.0001, 1.0), 2.15);
  float refractProfile = mix(edgeCurve, rimBend, 0.55) * validBox;

  // 1. Curved rim refraction (bends background inward along -n around the glass lip)
  vec2 refractPx = -n * (refractProfile * u_refract * coordScale);

  // 2. Crystal-clear convex center lens magnification (centered strictly on widget)
  float centerMask = smoothstep(0.04, 0.82, t) * validBox;
  float zoomAmt = max(0.0, u_zoom - 1.0) / max(1.0, u_zoom);
  vec2 zoomPx = -p * (zoomAmt * centerMask);

  // Relative displacement cap: NEVER sample more than +/-10dp from fragPx!
  // This makes horizontal stripes AND phantom reflections mathematically impossible
  // even during fast page swipes, scrolls, or Impeller SaveLayer transitions.
  float maxShift = 10.0 * coordScale;
  vec2 deltaPx = clamp(zoomPx + refractPx, vec2(-maxShift), vec2(maxShift));
  vec2 samplePx = clamp(fragPx + deltaPx, vec2(1.0), size - vec2(1.0));
  vec2 sampleUv = samplePx / size;

  // 3. Full GPU Optical Chromatic Dispersion + Multi-Tap Frosted Refraction
  float maxDisp = 3.2 * coordScale;
  vec2 dispPx = clamp(n * (refractProfile * u_chromatic * coordScale), vec2(-maxDisp), vec2(maxDisp));
  vec2 rUv = clamp(samplePx - dispPx, vec2(1.0), size - vec2(1.0)) / size;
  vec2 bUv = clamp(samplePx + dispPx, vec2(1.0), size - vec2(1.0)) / size;

  float blurStep = 1.2 * coordScale;
  vec2 offX = vec2(blurStep, 0.0);
  vec2 offY = vec2(0.0, blurStep);

  vec4 g0Sample = texture(u_texture_input, toTexUv(sampleUv));
  vec4 g1Sample = texture(u_texture_input, toTexUv(clamp(samplePx + offX, vec2(1.0), size - vec2(1.0)) / size));
  vec4 g2Sample = texture(u_texture_input, toTexUv(clamp(samplePx - offX, vec2(1.0), size - vec2(1.0)) / size));
  vec4 g3Sample = texture(u_texture_input, toTexUv(clamp(samplePx + offY, vec2(1.0), size - vec2(1.0)) / size));
  vec4 g4Sample = texture(u_texture_input, toTexUv(clamp(samplePx - offY, vec2(1.0), size - vec2(1.0)) / size));
  vec4 gAvg = (g0Sample * 2.0 + g1Sample + g2Sample + g3Sample + g4Sample) / 6.0;

  float rChan = texture(u_texture_input, toTexUv(rUv)).r;
  float bChan = texture(u_texture_input, toTexUv(bUv)).b;
  vec3 refracted = vec3(
    mix(gAvg.r, rChan, 0.72),
    gAvg.g,
    mix(gAvg.b, bChan, 0.72)
  );
  float bgVis = clamp(gAvg.a, 0.0, 1.0);
  vec3 safeFallback = mix(vec3(0.95, 0.96, 0.98), vec3(0.08, 0.09, 0.11), u_is_dark);
  refracted = mix(safeFallback, refracted, bgVis);

  // 4. Full 4-Corner Auto Background Luminance Detection
  vec2 qHalf = halfSize * 0.45;
  vec3 c1 = texture(u_texture_input, toTexUv(clamp(boxCenter + vec2(-qHalf.x, -qHalf.y), vec2(1.0), size - vec2(1.0)) / size)).rgb;
  vec3 c2 = texture(u_texture_input, toTexUv(clamp(boxCenter + vec2( qHalf.x, -qHalf.y), vec2(1.0), size - vec2(1.0)) / size)).rgb;
  vec3 c3 = texture(u_texture_input, toTexUv(clamp(boxCenter + vec2(-qHalf.x,  qHalf.y), vec2(1.0), size - vec2(1.0)) / size)).rgb;
  vec3 c4 = texture(u_texture_input, toTexUv(clamp(boxCenter + vec2( qHalf.x,  qHalf.y), vec2(1.0), size - vec2(1.0)) / size)).rgb;
  vec3 avgBg = (c1 + c2 + c3 + c4 + refracted) * 0.20;
  float bgLuma = dot(avgBg, vec3(0.299, 0.587, 0.114));
  float adaptiveDark = 1.0 - smoothstep(0.22, 0.62, bgLuma);
  float effectiveDark = mix(u_is_dark, adaptiveDark, validBox * bgVis);

  // Crystal clarity & adaptive tint (prevents washed-out white film over dark content)
  float luma = bgLuma;
  vec3 crystal = clamp(mix(vec3(luma), refracted, mix(1.06, 1.14, effectiveDark)), 0.0, 1.0);
  vec3 adaptiveTintRgb = mix(u_tint.rgb, vec3(0.08, 0.10, 0.14), adaptiveDark * (1.0 - u_is_dark) * 0.85);
  float adaptiveTintAlpha = u_tint.a * mix(1.0, 0.55, adaptiveDark * (1.0 - u_is_dark));
  vec3 glass = mix(crystal, adaptiveTintRgb, adaptiveTintAlpha);

  // 5. Physical 3D Fresnel internal reflection + adaptive specular bevel catchlights
  vec3 N = normalize(vec3(n * (slope * 0.40 * validBox), 1.0));
  float fresnel = pow(clamp(1.0 - N.z, 0.0001, 1.0), 2.2);

  vec3 L1 = normalize(vec3(-0.55, -0.78, 0.42));
  vec3 L2 = normalize(vec3(0.55, 0.78, 0.48));
  float spec1 = pow(max(0.0, dot(N, L1)), 12.0) * mix(0.28, 0.22, effectiveDark);
  float spec2 = pow(max(0.0, dot(N, L2)), 10.0) * mix(0.14, 0.11, effectiveDark);
  float bevelSpec = smoothstep(0.32, 0.96, invT) * (spec1 + spec2) * validBox;

  // Subtle top-to-bottom crystal dome sheen inside the widget
  float localY = clamp((fragPx.y - boxOrigin.y) / max(boxSize.y, 1.0), 0.0, 1.0);
  float domeSheen = (0.5 - localY) * mix(0.035, 0.018, effectiveDark) * validBox;

  glass = mix(glass, vec3(1.0), fresnel * mix(0.16, 0.12, effectiveDark));
  glass += vec3(bevelSpec + domeSheen);

  // Keep inner capsule rim crystal-clean (no dark or glaring white inner ring)
  vec3 finalRgb = clamp(glass, 0.0, 1.0);

  frag_color = vec4(finalRgb, 1.0);
}
