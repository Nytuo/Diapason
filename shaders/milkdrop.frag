#version 460 core

// A MilkDrop-like visual: each frame warps the previous one (zoom, rotation, wobble) and fades it, then adds a fresh
// pattern picked by uPreset. Bass, mids and treble (0..1) push the warp and the brightness.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uBass;
uniform float uMid;
uniform float uTreble;
uniform float uBeat;
uniform float uPreset;
uniform float uFeedback;
uniform vec3 uTint;
uniform float uSpeed;
uniform float uIntensity;
uniform float uTrail;
uniform float uWarp;
uniform sampler2D uPrev;

out vec4 fragColor;

const float PI = 3.14159265;

vec3 palette(float t, vec3 tint) {
  vec3 base = 0.5 + 0.5 * cos(6.28318 * (t + vec3(0.0, 0.33, 0.67)));
  return mix(base, base * tint * 1.6, 0.45);
}

mat2 rot(float a) {
  float c = cos(a);
  float s = sin(a);
  return mat2(c, -s, s, c);
}

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
  float v = 0.0;
  float a = 0.5;
  for (int i = 0; i < 4; i++) {
    v += a * noise(p);
    p = rot(0.5) * p * 2.02;
    a *= 0.5;
  }
  return v;
}

/// Folds the plane into [segments] mirrored wedges.
vec2 kaleido(vec2 p, float segments) {
  float r = length(p);
  float a = atan(p.y, p.x);
  float wedge = 2.0 * PI / segments;
  a = mod(a, wedge);
  a = abs(a - wedge * 0.5);
  return vec2(cos(a), sin(a)) * r;
}

vec3 plasma(vec2 p, float t) {
  float v = sin(p.x * 3.0 + t) + sin(p.y * 4.0 - t * 1.3) + sin((p.x + p.y) * 3.0 + t * 0.7);
  v += sin(length(p) * (6.0 + uBass * 8.0) - t * 2.0);
  return palette(v * 0.25 + t * 0.05, uTint) * (0.35 + uBass * 0.9);
}

vec3 kaleidoscope(vec2 p, float t) {
  vec2 q = kaleido(rot(t * 0.15) * p, 6.0);
  float rings = sin(length(q) * 14.0 - t * 3.0 + uBass * 4.0);
  float spokes = sin(q.x * 10.0 + t) * sin(q.y * 10.0 - t * 0.8);
  float v = smoothstep(0.6, 1.0, rings) + smoothstep(0.5, 1.0, spokes) * (0.4 + uMid);
  return palette(length(q) * 0.8 + t * 0.07, uTint) * v * (0.3 + uBass * 0.8);
}

vec3 tunnel(vec2 p, float t) {
  float r = max(length(p), 0.001);
  float a = atan(p.y, p.x);
  float depth = 0.35 / r + t * (0.6 + uBass * 1.5);
  float stripes = sin(a * 8.0 + depth * 6.0) * sin(depth * 10.0);
  float v = smoothstep(0.2, 1.0, stripes) * smoothstep(0.0, 0.25, r);
  return palette(depth * 0.1, uTint) * v * (0.4 + uMid * 0.9);
}

vec3 nebula(vec2 p, float t) {
  vec2 q = p * 2.0;
  float n = fbm(q + vec2(t * 0.1, -t * 0.07) + fbm(q * 1.5 - t * 0.05) * (1.0 + uBass * 2.0));
  float stars = step(0.995 - uTreble * 0.01, hash(floor(p * uSize.y * 0.25)));
  return palette(n + t * 0.03, uTint) * smoothstep(0.35, 0.9, n) * (0.4 + uBass * 0.7) + vec3(stars) * 0.6;
}

vec3 vortex(vec2 p, float t) {
  float r = length(p);
  float a = atan(p.y, p.x);
  float arms = sin(a * 5.0 + log(r + 0.001) * 6.0 - t * (1.5 + uBass * 3.0));
  float v = smoothstep(0.3, 1.0, arms) * smoothstep(1.2, 0.05, r);
  return palette(r - t * 0.1, uTint) * v * (0.35 + uBass * 0.9);
}

// Curtains of light hanging from the top, swaying with the mids.
vec3 aurora(vec2 p, float t) {
  vec3 sum = vec3(0.0);
  for (int i = 0; i < 3; i++) {
    float fi = float(i);
    float sway = fbm(vec2(p.x * 1.4 + fi * 7.0 + t * 0.12, t * 0.08)) - 0.5;
    float base = -0.18 + fi * 0.13 + sway * (0.45 + uMid * 0.4);
    float d = p.y - base;
    float curtain = exp(-abs(d) * (d < 0.0 ? 30.0 : 5.0 - uBass * 2.0));
    float rays = 0.55 + 0.45 * noise(vec2(p.x * 28.0 + fi * 11.0 + sway * 9.0, t * 0.6));
    sum += palette(0.35 + fi * 0.17 + p.x * 0.12 + t * 0.02, uTint) * curtain * rays;
  }
  float stars = step(0.997 - uTreble * 0.004, hash(floor(p * uSize.y * 0.3)));
  return sum * (0.35 + uBass * 0.55) + vec3(stars) * 0.5;
}

// Rolling waves seen from the side; the bass raises the swell.
vec3 ocean(vec2 p, float t) {
  vec3 sum = vec3(0.0);
  for (int i = 0; i < 6; i++) {
    float fi = float(i);
    float depth = fi / 5.0;
    float y = -0.12 + depth * 0.55;
    float wave = sin(p.x * (4.0 + fi * 1.3) + t * (0.9 + depth) + fi * 2.1) * (0.025 + uBass * 0.07)
        + sin(p.x * (11.0 - fi) - t * 1.7) * (0.008 + uMid * 0.025);
    float crest = exp(-abs(p.y - y - wave) * (90.0 - depth * 40.0));
    sum += palette(0.5 + depth * 0.22 + t * 0.015, uTint) * crest * (0.45 + depth * 0.65);
  }
  float moon = smoothstep(0.13 + uBass * 0.03, 0.1, length(p - vec2(0.0, -0.3)));
  return sum * (0.7 + uTreble * 0.6) + palette(t * 0.03, uTint) * moon * 0.7;
}

// A spiral galaxy turning slowly, its core pulsing with the bass.
vec3 galaxy(vec2 p, float t) {
  vec2 q = vec2(p.x, p.y * 1.7);
  float r = length(q);
  float a = atan(q.y, q.x);
  float arm = 0.5 + 0.5 * cos(a * 2.0 - log(r + 0.02) * 7.0 + t * 0.9);
  float dust = fbm(rot(t * 0.2 - r * 3.0) * q * 7.0);
  float disc = exp(-r * 3.2) * (0.25 + pow(arm, 3.0) * 1.5) * (0.4 + dust);
  float core = exp(-r * (16.0 - uBass * 9.0));
  vec2 cell = floor(rot(t * 0.12) * q * 90.0);
  float stars = step(0.985 - uTreble * 0.015, hash(cell)) * exp(-r * 1.8);
  return palette(0.6 + r * 0.7 - t * 0.02, uTint) * disc + vec3(1.0, 0.92, 0.8) * core * (0.8 + uBeat)
      + vec3(stars) * (0.5 + uTreble);
}

// Drifting points of light that flare on the beat.
vec3 fireflies(vec2 p, float t) {
  vec3 sum = vec3(0.0);
  for (int i = 0; i < 28; i++) {
    float fi = float(i);
    float s1 = hash(vec2(fi, 1.3));
    float s2 = hash(vec2(fi, 7.9));
    vec2 centre = vec2(sin(t * (0.12 + s1 * 0.3) + s2 * 31.0) * 0.85, cos(t * (0.1 + s2 * 0.25) + s1 * 47.0) * 0.45);
    float flicker = 0.5 + 0.5 * sin(t * (1.0 + s1 * 3.0) + fi);
    float size = 0.0042 + s2 * 0.0045 + uBeat * 0.004 * s1 + uBass * 0.002;
    float d = length(p - centre);
    sum += palette(s1 * 0.5 + t * 0.03, uTint) * (size / (d + 0.006)) * smoothstep(0.4, 0.0, d) * flicker;
  }
  return sum * (1.0 + uTreble * 0.8);
}

// An eighties horizon: a striped sun over a grid rushing towards the viewer.
vec3 synthwave(vec2 p, float t) {
  float horizon = 0.04;
  vec3 pink = palette(0.85, uTint);
  vec3 blue = palette(0.55, uTint);
  if (p.y > horizon) {
    float depth = 0.14 / (p.y - horizon);
    float ridge = noise(vec2(floor(p.x * depth * 5.0), floor(depth * 3.0 + t * 1.6))) * uBass * 0.25;
    float rows = abs(fract(depth * 3.0 + t * 1.6 - ridge) - 0.5);
    float cols = abs(fract(p.x * depth * 5.0) - 0.5);
    float line = smoothstep(0.43, 0.5, rows) + smoothstep(0.45, 0.5, cols);
    float fade = smoothstep(0.0, 0.14, p.y - horizon);
    return mix(pink, blue, fade) * line * fade * (0.8 + uMid);
  }
  vec2 s = p - vec2(0.0, -0.17);
  float radius = 0.2 + uBass * 0.035;
  float sun = smoothstep(radius, radius - 0.006, length(s));
  float stripes = s.y < 0.0 ? 1.0 : step(0.35, fract(s.y * 34.0 - t * 0.5));
  vec3 sunColor = mix(vec3(1.0, 0.85, 0.3), pink, clamp(s.y / radius * 0.5 + 0.5, 0.0, 1.0));
  float peaks = fbm(vec2(p.x * 5.0, 3.0)) * 0.2 * smoothstep(0.15, 0.55, abs(p.x));
  float mountain = smoothstep(0.006, 0.0, abs(p.y - (horizon - peaks)));
  float stars = step(0.997 - uTreble * 0.004, hash(floor(p * uSize.y * 0.3)));
  return sunColor * sun * stripes + blue * mountain + vec3(stars) * 0.5 * (1.0 - sun)
      + pink * exp(-abs(p.y - horizon) * 40.0) * (0.3 + uBeat * 0.6);
}

// A Julia set whose constant wanders with the music.
vec3 fractal(vec2 p, float t) {
  vec2 z = rot(t * 0.07) * p * (2.4 - uBass * 0.5);
  float angle = t * 0.18 + uMid * 0.35;
  vec2 c = vec2(cos(angle), sin(angle)) * (0.7885 - uBass * 0.02);
  float n = 0.0;
  float glow = 0.0;
  for (int i = 0; i < 40; i++) {
    z = vec2(z.x * z.x - z.y * z.y, 2.0 * z.x * z.y) + c;
    if (dot(z, z) > 16.0) {
      break;
    }
    n += 1.0;
    glow += exp(-abs(length(z) - 0.5) * 9.0);
  }
  float edge = n < 39.5 ? pow(n / 40.0, 0.6) : 0.0;
  return palette(n * 0.045 + t * 0.04, uTint) * (edge * 1.4 + glow * 0.035) * (0.55 + uBass * 0.7);
}

// Rain on still water: rings from a few moving drops interfering with each other.
vec3 ripples(vec2 p, float t) {
  float sum = 0.0;
  for (int i = 0; i < 4; i++) {
    float fi = float(i);
    vec2 centre = vec2(sin(t * 0.23 + fi * 2.4) * 0.55, cos(t * 0.31 + fi * 1.7) * 0.3);
    float d = length(p - centre);
    sum += sin(d * (34.0 + uMid * 18.0) - t * (3.0 + uBass * 4.0)) * exp(-d * 2.2);
  }
  float lines = smoothstep(0.55, 1.35, abs(sum));
  return palette(sum * 0.18 + t * 0.04, uTint) * lines * (0.45 + uBass * 0.8);
}

// A honeycomb whose cells light up in rings from the centre.
vec3 honeycomb(vec2 p, float t) {
  vec2 q = rot(t * 0.05) * p * 9.0;
  vec2 r = vec2(1.0, 1.7320508);
  vec2 h = r * 0.5;
  vec2 a = mod(q, r) - h;
  vec2 b = mod(q - h, r) - h;
  vec2 g = dot(a, a) < dot(b, b) ? a : b;
  vec2 id = q - g;
  vec2 ag = abs(g);
  float edge = 0.5 - max(ag.x, dot(ag, vec2(0.5, 0.8660254)));
  float wave = sin(length(id) * 1.15 - t * 2.6);
  float lit = smoothstep(0.55 - uBass * 0.45, 1.0, wave);
  float twinkle = step(0.93 - uTreble * 0.12, hash(floor(id * 3.0) + floor(t * 2.0)));
  float outline = smoothstep(0.07, 0.0, edge);
  float fill = smoothstep(0.06, 0.14, edge) * (lit + twinkle * 0.5);
  return palette(length(id) * 0.05 - t * 0.04, uTint) * (outline * (0.2 + uMid * 0.6) + fill * (0.5 + uBeat * 0.5));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / uSize;
  float aspect = uSize.x / max(uSize.y, 1.0);
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
  int preset = int(uPreset + 0.5);
  float t = uTime;

  // The warp: zoom towards the centre, turn a little, wobble with the mids. Sampling inside the previous frame makes
  // everything drift outwards.
  vec2 w = p;
  float zoom = 0.985 - uBass * 0.035 - uBeat * 0.03;
  float turn = (0.004 + uMid * 0.012) * uWarp;
  if (preset == 2) {
    zoom = 0.96 - uBass * 0.04;
  } else if (preset == 4) {
    turn = (0.02 + uBass * 0.03) * uWarp;
  }
  // How much of the new pattern goes in each frame, and how much shorter the trails are, for presets drawing crisp
  // shapes that the feedback would otherwise smear into a fog.
  float gain = 1.0;
  float persistence = 1.0;
  if (preset == 5) {
    zoom = 0.997 - uBeat * 0.006;
    turn = 0.0;
  } else if (preset == 6) {
    zoom = 1.0;
    turn = 0.0;
    persistence = 0.72;
    gain = 1.9;
  } else if (preset == 7) {
    zoom = 0.996 - uBeat * 0.012;
    turn = (0.006 + uBass * 0.012) * uWarp;
    persistence = 0.9;
    gain = 1.3;
  } else if (preset == 8) {
    zoom = 0.99 - uBeat * 0.02;
    turn = 0.002 * uWarp;
    gain = 1.4;
  } else if (preset == 9) {
    zoom = 1.0;
    turn = 0.0;
    persistence = 0.45;
    gain = 2.6;
  } else if (preset >= 10) {
    zoom = 0.992 - uBeat * 0.015;
    persistence = 0.8;
    gain = preset == 11 ? 2.4 : 1.6;
  }
  w = rot(turn) * w * (1.0 - (1.0 - zoom) * uWarp);
  // Still scenes only get a trace of the wobble.
  float wobble = (preset == 6 || preset == 9) ? 0.0003 : 0.003;
  w += vec2(sin(p.y * 6.0 + t), cos(p.x * 6.0 - t * 0.9)) * wobble * uWarp * (1.0 + uMid * 3.0);
  if (preset == 1) {
    w = kaleido(w, 6.0);
  }
  vec2 prevUv = w / vec2(aspect, 1.0) + 0.5;
#ifdef IMPELLER_TARGET_OPENGLES
  prevUv.y = 1.0 - prevUv.y;
#endif
  vec3 prev = vec3(0.0);
  if (uFeedback > 0.5 && prevUv.x >= 0.0 && prevUv.x <= 1.0 && prevUv.y >= 0.0 && prevUv.y <= 1.0) {
    prev = texture(uPrev, prevUv).rgb;
  }
  float decay = clamp((uTrail + uMid * 0.04) * persistence, 0.2, 0.985);

  vec3 fresh;
  if (preset == 0) {
    fresh = plasma(p, t);
  } else if (preset == 1) {
    fresh = kaleidoscope(p, t);
  } else if (preset == 2) {
    fresh = tunnel(p, t);
  } else if (preset == 3) {
    fresh = nebula(p, t);
  } else if (preset == 4) {
    fresh = vortex(p, t);
  } else if (preset == 5) {
    fresh = aurora(p, t);
  } else if (preset == 6) {
    fresh = ocean(p, t);
  } else if (preset == 7) {
    fresh = galaxy(p, t);
  } else if (preset == 8) {
    fresh = fireflies(p, t);
  } else if (preset == 9) {
    fresh = synthwave(p, t);
  } else if (preset == 10) {
    fresh = fractal(p, t);
  } else if (preset == 11) {
    fresh = ripples(p, t);
  } else {
    fresh = honeycomb(p, t);
  }

  vec3 color = prev * decay + fresh * uIntensity * gain * (0.18 + uBeat * 0.25);
  // Keep highlights from saturating to flat white.
  color = color / (1.0 + max(max(color.r, color.g), color.b) * 0.15);
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
