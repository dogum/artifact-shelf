// Draws the tank by following light backwards from the eye: through the cut
// side of the pool, into water and ice, out again, until it meets something
// solid.

@group(0) @binding(6) var floor_light: texture_2d<f32>;
@group(0) @binding(8) var<storage, read> grains: array<Grain, 1024>;
@group(0) @binding(9) var<storage, read> bonds: array<Bond>;
@group(0) @binding(10) var<storage, read> facets: array<Facet>;
@group(0) @binding(15) var airs: texture_3d<f32>;    // temperature of things / 1000 C, smoke, flame, heat of the air
@group(0) @binding(16) var<storage, read> skin: array<vec4f>;  // see fire.wgsl
@group(0) @binding(11) var picture: texture_storage_2d<rgba16float, write>;

fn bend_of(m: u32) -> f32 {
  if (m == AIR) { return 1.0; }
  if (m == ICE) { return 1.31; }
  if (m == JELLY) { return 1.37; }
  if (m == OIL) { return 1.47; }
  if (m == HONEY) { return 1.49; }
  return 1.333;
}
fn fresnel(c: f32, n1: f32, n2: f32) -> f32 {
  let g2 = n2 * n2 / (n1 * n1) - 1.0 + c * c;
  if (g2 <= 0.0) { return 1.0; }
  let g = sqrt(g2);
  let a = (g - c) / (g + c);
  let b = (c * (g + c) - 1.0) / (c * (g - c) + 1.0);
  return 0.5 * a * a * (1.0 + b * b);
}

// A dark studio with a grid of soft panels overhead and a strip on each side.
fn sky(d: vec3f) -> vec3f {
  var c = mix(vec3f(0.018, 0.027, 0.040), vec3f(0.006, 0.009, 0.016), smoothstep(-0.1, 0.6, d.y));
  c += vec3f(0.020, 0.032, 0.044) * exp(-abs(d.y + 0.02) * 7.0);
  if (d.y > 0.04) {
    let q = d.xz / d.y - LIGHT.xz / LIGHT.y;
    let cell = abs(fract(q * vec2f(1.35, 1.9)) - 0.5);
    let panel = smoothstep(0.47, 0.42, cell.x) * smoothstep(0.47, 0.41, cell.y);
    let edge = smoothstep(1.50, 1.44, abs(q.x)) * smoothstep(0.82, 0.76, abs(q.y));
    c += LAMP * E.lamp * (3.4 * panel + 0.15) * edge;
  }
  let side = vec2f(d.z / max(abs(d.x), 1e-3), d.y / max(abs(d.x), 1e-3));
  let strip = smoothstep(0.55, 0.45, abs(side.x + 0.2)) * smoothstep(0.02, 0.08, side.y) * smoothstep(1.1, 0.9, side.y);
  c += select(vec3f(0.10, 0.34, 0.46), vec3f(0.62, 0.40, 0.22), d.x > 0.0) * strip * 0.8 * (0.2 + 0.8 * E.lamp);
  return c;
}

// Lamp light passing height k * SLICE, 1 on average.
fn light_slice(k: i32, x: vec2f) -> vec3f {
  let uv = floor_uv(x);
  if (k > 0) {
    let part = vec2f(0.5 * f32((k - 1) & 1), 0.5 + 0.25 * f32((k - 1) >> 1));
    let inside = clamp(uv, vec2f(0.002), vec2f(0.998));
    return min(textureSampleLevel(floor_light, smp, part + inside * vec2f(0.5, 0.25), 0.0).rgb, vec3f(4.0));
  }
  var c = vec3f(0.0);
  for (var j = 0; j < 4; j++) {
    let o = vec2f(f32(j & 1), f32(j >> 1)) * 2.0 - 1.0;
    c += min(textureSampleLevel(floor_light, smp, (uv + o * vec2f(0.0014, 0.0022)) * vec2f(1.0, 0.5), 0.0).rgb, vec3f(4.0));
  }
  return mix(vec3f(dot(c, vec3f(0.0833))), 0.25 * c, 0.3);
}

const ON_FLOOR: u32 = 0u;    // the sharp pattern on the tiles
const BETWEEN: u32 = 1u;     // anywhere in the water, or on a wall
const ON_TOP: u32 = 2u;      // on something that itself blocks the light below
const NEAR_FLOOR: u32 = 3u;  // the floor's pattern, lifted a little

fn dapple(x: vec3f, where_: u32) -> vec3f {
  if (where_ == ON_FLOOR) {
    return min(textureSampleLevel(floor_light, smp, floor_uv(x.xz) * vec2f(1.0, 0.5), 0.0).rgb, vec3f(7.0));
  }
  // Between two of the heights, slide along the bent lamp light to each.
  let lean = LIGHT.xz / LIGHT.y * 0.74;
  if (where_ == NEAR_FLOOR) { return light_slice(0, x.xz - lean * x.y); }
  let level = clamp(x.y / SLICE, 0.0, 4.0);
  let k = i32(ceil(level));
  let high = light_slice(k, x.xz - lean * (x.y - f32(k) * SLICE));
  if (where_ == ON_TOP || k == 0) { return high; }
  let low = light_slice(k - 1, x.xz - lean * (x.y - f32(k - 1) * SLICE));
  return mix(high, low, f32(k) - level);
}

// Light of lava and flames, gathered on a coarse grid by the extras pass.
fn ember_light(x: vec3f, wet: bool) -> vec3f {
  let e = textureSampleLevel(shine, smp, x / tank(), 0.0).rgb;
  return e * select(vec3f(1.0), vec3f(0.55, 0.85, 0.9), wet);
}

// Light arriving at a point from every side. `net` says how much of the lamp
// light under water comes from the net of rays, which knows about shadows;
// the rest is worked out here from the bodies in the way. `me` is the body the
// point is on, if any: it does not throw a shadow on itself.
// `open` is how much of the lamp gets there, or below 0 to have that guessed
// from the bodies in the way.
var<private> grain_: f32 = 0.0;
fn lit(x: vec3f, wet: bool, net: f32, where_: u32, me: i32, traced: f32) -> vec3f {
  let size = tank();
  var l = select(vec3f(0.055, 0.075, 0.095), vec3f(0.080, 0.115, 0.135), wet) * (0.12 + 0.88 * E.lamp);
  var open = abs(traced);
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let r = S.b[b].pos - x;
    let d2 = dot(r, r);
    let big = S.b[b].radius;
    let along = dot(r, LIGHT);
    if (traced < 0.0 && along > 0.0 && i32(b) != me) {
      let miss = sqrt(max(d2 - along * along, 0.0));
      let dark = 0.85 * (1.0 - smoothstep(big * 0.55 - 0.10 * along, big + 0.16 * along, miss));
      open *= 1.0 - dark * smoothstep(0.0, 0.5 * big, along);
    }
    if (S.b[b].temp > 480.0 && S.b[b].fuel < 0.0 && i32(b) != me) {
      let fade = select(vec3f(1.0), exp(-WATER_FADE * sqrt(d2) * 1.3), wet);
      l += glow(S.b[b].temp) * fade * 0.42 * big * big / max(d2, big * big);
    }
  }
  var lamp = LAMP * E.lamp * open;
  if (wet) {
    lamp = LAMP * E.lamp * mix(vec3f(open), 0.16 + 0.88 * dapple(x, where_), net) * exp(-WATER_FADE * max(E.rim - x.y, 0.0));
  }
  l += lamp * 0.95;
  l += ember_light(x, wet);
  let ends = min(x.x, size.x - x.x);
  l += POOL * (0.25 + 0.75 * E.lamp) * (0.13 + 0.50 * exp(-ends * 1.3)) * select(0.2, 1.0, wet);
  return l;
}
fn light_at(x: vec3f, wet: bool) -> vec3f { return lit(x, wet, 1.0, BETWEEN, -1, -1.0); }
// The same on a surface: its shadows are traced, and what stands close by
// keeps light out.
fn lit_on(x: vec3f, n: vec3f, wet: bool, net: f32, where_: u32, me: i32) -> vec3f {
  var open = 1.0;
  if (E.lamp > 0.01) {
    // A lamp of some size: another point of it each frame, so edges go soft.
    let a = grain_ * 6.2832;
    let r = 0.075 * sqrt(fract(grain_ * 7.31));
    let to = normalize(LIGHT + vec3f(cos(a) * r, 0.0, sin(a) * r));
    if (body_hit(x, to, 4.0).body >= 0) { open = 0.12; }
  }
  let l = lit(x, wet, net, where_, me, open);
  var shut = 0.0;
  for (var k = 0; k < 2; k++) {
    let far = select(0.045, 0.14, k == 1);
    let p = x + n * far;
    var d = far;
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u) { continue; }
      let r = p - S.b[b].pos;
      let big = S.b[b].radius + far;
      if (dot(r, r) > big * big) { continue; }
      d = min(d, shape_far(S.b[b].shape, S.b[b].dims, unturn(S.b[b].rot, r)));
    }
    shut += 0.42 * clamp(1.0 - d / far, 0.0, 1.0);
  }
  return l * (1.0 - shut);
}

// What a surface is like where light meets it. Everything a ray can end on is
// first described like this, and then lit in one place (`shade`): compilers
// copy a function out wherever it is used, and the lighting is long.
struct Paint {
  base: vec3f, lean: f32,   // colour, and how squarely it faces the lamp
  gloss: vec3f, n: vec3f,   // what it mirrors, and which way
  glow: vec3f,
  sandy: f32,               // how far pool light on it is evened out
}
fn dye_sand(x: vec3f, n0: vec3f, wet: bool, dist: f32) -> Paint {
  // Single grains near by, blending to an even colour far off, with wind-blown
  // looking ripples over the top.
  let far = clamp(dist * E.sharp * 190.0 - 0.15, 0.0, 1.0);
  let g = x * 250.0;
  let grain = mix(noise3(g), 0.5, far);
  let tint = noise3(x * 33.0) * 0.6 + noise3(x * 9.0) * 0.4;
  let dark = smoothstep(0.80, 0.86, noise3(g * 0.71 + 40.0)) * (1.0 - far);
  var base = mix(vec3f(0.60, 0.43, 0.24), vec3f(0.90, 0.74, 0.50), 0.55 * grain + 0.45 * tint) * (1.0 - 0.55 * dark);
  if (wet) { base *= vec3f(1.05, 0.76, 0.52); }
  let bump = vec3f(noise3(g + vec3f(0.7, 0.0, 0.0)), noise3(g + vec3f(0.0, 0.7, 0.0)), noise3(g + vec3f(0.0, 0.0, 0.7))) - noise3(g);
  let lumps = vec3f(noise3(x * 26.0 + 3.0), noise3(x * 26.0 + 19.0), noise3(x * 26.0 + 41.0)) - 0.5;
  let n = normalize(n0 - bump * 0.9 * (1.0 - far) + lumps * 0.45);
  // Keep the sand sandy: pool light is mostly a hint of green on it.
  return Paint(base * 0.85, 0.38 + 0.72 * clamp(dot(n, LIGHT), 0.0, 1.0), vec3f(0.0), n, vec3f(0.0), 1.0);
}

// Lava and the rock it turns into. The surface chills first, so it is a skin of
// dark plates with the heat showing through the cracks between them.
fn warmth_at(x: vec3f) -> f32 { return textureSampleLevel(airs, smp, x / tank(), 0.0).x * 1000.0; }
fn cracks(x: vec3f) -> f32 {
  // Distance to the nearest edge of a rounded cell pattern, 0 on an edge.
  let i = floor(x);
  let f = fract(x);
  var d1 = 9.0;
  var d2 = 9.0;
  for (var k = 0u; k < 27u; k++) {
    let o = vec3f(vec3u(k % 3u, (k / 3u) % 3u, k / 9u)) - 1.0;
    let c = i + o;
    let r = o + vec3f(hash3(c), hash3(c + 41.0), hash3(c + 83.0)) * 0.9 - f;
    let d = dot(r, r);
    if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
  }
  return sqrt(d2) - sqrt(d1);
}
fn dye_lava(x: vec3f, n0: vec3f, rd: vec3f, wet: bool, rock: bool) -> Paint {
  let t = max(warmth_at(x - n0 * 0.5 * P.h), warmth_at(x - n0 * 1.1 * P.h));
  let warp = vec3f(noise3(x * 9.0), noise3(x * 9.0 + 31.0), noise3(x * 9.0 + 67.0)) - 0.5;
  let q = x * select(11.0, 8.0, rock) + warp * 1.6;
  let gap_ = cracks(q);
  let grit = noise3(x * 70.0) * 0.6 + noise3(x * 190.0) * 0.4;
  let plate = smoothstep(0.02, 0.22, gap_);
  // Lava just out of the ground is bright all over; the skin grows as it cools.
  let skin = plate * (1.0 - smoothstep(1130.0, 1190.0, t));
  let shown = t - skin * (330.0 + 130.0 * grit) - select(0.0, 90.0, rock) * plate;
  let bump = vec3f(noise3(x * 60.0 + vec3f(0.7, 0.0, 0.0)), noise3(x * 60.0 + vec3f(0.0, 0.7, 0.0)), noise3(x * 60.0 + vec3f(0.0, 0.0, 0.7))) - noise3(x * 60.0);
  let n = normalize(n0 - bump * 0.8 + warp * 0.35 * plate);
  let base = mix(vec3f(0.020, 0.018, 0.018), vec3f(0.085, 0.078, 0.074), grit) * (0.45 + 0.55 * smoothstep(0.0, 0.15, gap_));
  let f = 0.03 + 0.25 * pow(1.0 - max(dot(n, -rd), 0.0), 5.0);
  return Paint(base, 0.35 + 0.85 * clamp(dot(n, LIGHT), 0.0, 1.0), vec3f(f * select(0.35, 1.0, wet)), n, glow(shown) * 1.25, 0.0);
}

// Mirror image of whatever is above a surface: lamps, and any body.
fn mirror_view(x: vec3f, d: vec3f, plain: bool) -> vec3f {
  var c = sky(d);
  if (plain) { return c; }
  let size = tank();
  // the tiled rim, where a low ray meets it
  let inv = 1.0 / select(d, vec3f(1e-5), abs(d) < vec3f(1e-5));
  let wall = max(-x * inv, (size - x) * inv);
  let t = min(wall.x, wall.z);
  let y = x.y + d.y * t;
  if (y < E.rim) {
    let band = smoothstep(E.rim - 0.21, E.rim - 0.19, y);
    c = mix(vec3f(0.26, 0.31, 0.33), vec3f(0.02, 0.07, 0.11), band) * smoothstep(-0.3, 1.2, y);
  }
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let r = S.b[b].pos - x;
    let along = dot(r, d);
    if (along < 0.0) { continue; }
    let miss = length(r - d * along);
    let edge = smoothstep(S.b[b].radius * 1.03, S.b[b].radius * 0.95, miss);
    c = mix(c, S.b[b].color * 0.35 * (0.1 + 0.9 * E.lamp) + select(vec3f(0.0), glow(S.b[b].temp), S.b[b].fuel < 0.0), edge);
  }
  return c;
}

// What the skin of a wooden thing is like at q, on its own axes.
fn skin_at(b: u32, q: vec3f) -> vec4f {
  let e = shape_box(S.b[b].shape, S.b[b].dims) * 0.25;
  let u = clamp(q / e + 3.5, vec3f(0.0), vec3f(7.0));
  let i = floor(u);
  let f = u - i;
  var sum = vec4f(0.0);
  var all_ = 0.0;
  for (var k = 0u; k < 8u; k++) {
    let o = vec3f(vec3u(k & 1u, (k >> 1u) & 1u, k >> 2u));
    let c = vec3u(min(i + o, vec3f(7.0)));
    let v = skin[512u * b + c.x + 8u * (c.y + 8u * c.z)];
    let w = mix(1.0 - f, f, o);
    let s = w.x * w.y * w.z * step(-0.5, v.w) + 1e-6;
    sum += s * v;
    all_ += s;
  }
  return sum / all_;
}

fn dye_body(b: u32, x: vec3f, n: vec3f, rd: vec3f, wet: bool) -> Paint {
  let q = unturn(S.b[b].rot, x - S.b[b].pos);
  let lean = 0.45 + 0.55 * clamp(dot(n, LIGHT) * 0.8 + 0.2, 0.0, 1.0);
  let c = max(dot(n, -rd), 0.0);
  var base = S.b[b].color;
  if (S.b[b].look == 1u) {
    let t = S.b[b].temp;
    let u = q / S.b[b].radius;
    let coarse = noise3(u * 4.0 + 7.0) * 0.55 + noise3(u * 9.0) * 0.45;
    let fine = noise3(u * 24.0) * 0.6 + noise3(u * 61.0) * 0.4;
    let burnt = smoothstep(200.0, 480.0, t);
    // Clean steel is mostly mirror; scaled steel is mostly soot.
    base = mix(base * 0.22, vec3f(0.085, 0.078, 0.080), burnt) * (0.75 + 0.5 * fine);
    // Flakes of scale sit a little cooler than the steel between them.
    let flake = smoothstep(0.50, 0.60, coarse + 0.18 * (fine - 0.5));
    let rim = pow(1.0 - c, 3.0);
    let heat = t - 150.0 * flake * (0.7 + 0.6 * fine) - 45.0 * rim - 30.0 * fine;
    var f = mix(0.52 + 0.45 * rim, (0.05 + 0.26 * rim) * 0.25, burnt) * (1.0 - 0.6 * flake * burnt);
    var shown = glow(heat);
    if (wet && t > 230.0) {
      // Hot steel under water wears a silver skin of steam.
      let film = noise3(u * 7.0 + vec3f(0.0, -E.time * 2.6, 0.0));
      let k = rim * 0.8 + 0.25 * smoothstep(0.6, 0.8, film);
      shown *= 1.0 - k;
      base = mix(base, vec3f(0.5), k);
      f = mix(f, 0.6, k);
    }
    return Paint(base, lean, f * vec3f(0.96, 0.97, 1.0), normalize(n + (vec3f(fine) - 0.5) * 0.05), shown, 0.0);
  }
  if (S.b[b].look == 2u) {
    let boxy = S.b[b].shape == 2u;
    let d = shape_box(S.b[b].shape, S.b[b].dims);
    let e = d - abs(q);
    var face = q.xy;
    var ed = min(e.x, e.y);
    if (boxy) {
      if (e.x < e.y && e.x < e.z) { face = q.zy; ed = min(e.z, e.y); }
      else if (e.y < e.z) { face = q.xz; ed = min(e.x, e.z); }
    } else {
      let m = abs(unturn(S.b[b].rot, n));
      if (m.x > m.y && m.x > m.z) { face = q.yz; } else if (m.y > m.z) { face = q.xz; }
    }
    let row = face.y / clamp(0.42 * min(d.x, d.y), 0.03, 0.12) + 0.25;
    let plank = abs(fract(row) - 0.5);
    let ring = noise3(vec3f(face.x * 5.0, face.y * 46.0, floor(row) * 9.0 + 3.0));
    let fibre = noise3(vec3f(face.x * 22.0, face.y * 210.0, 5.0));
    base *= 0.62 + 0.42 * ring + 0.18 * fibre;
    base *= 0.85 + 0.3 * hash3(vec3f(floor(row), 3.0, 8.0));
    base *= 1.0 - 0.75 * smoothstep(0.455, 0.485, plank);
    if (boxy && min(d.x, min(d.y, d.z)) > 0.07) {
      let frame = 1.0 - smoothstep(0.024, 0.030, ed);
      base = mix(base, S.b[b].color * (0.95 + 0.3 * fibre), frame);
      base *= 1.0 - 0.6 * smoothstep(0.006, 0.0, abs(ed - 0.027));
    }
    // Scorched, then charred in little squares with embers in the cracks.
    let rough = noise3(q * 31.0) * 0.6 + noise3(q * 83.0) * 0.4;
    let s = skin_at(b, q + (vec3f(rough, noise3(q * 29.0 + 5.0), noise3(q * 27.0 + 9.0)) - 0.5) * 0.06);
    let scorch = smoothstep(170.0, 300.0, s.x) * 0.55 + smoothstep(0.97, 0.80, s.y);
    let black = clamp(scorch + 0.5 * (rough - 0.5), 0.0, 1.0) * step(0.02, scorch);
    base = mix(base, vec3f(0.018, 0.016, 0.015) * (0.6 + 1.1 * rough), black);
    base = mix(base, vec3f(0.30, 0.29, 0.28) * rough, 0.5 * smoothstep(0.25, 0.0, s.y) * smoothstep(0.55, 0.7, rough));
    var ember = vec3f(0.0);
    if (s.x > 380.0) {
      let g = cracks(q * 34.0);
      ember = glow(s.x + 230.0 - 420.0 * smoothstep(0.0, 0.28, g) - 160.0 * rough + 60.0 * noise3(q * 12.0 + E.time * 0.7)) * 1.1;
    }
    base *= 1.0 - 0.45 * smoothstep(0.0, 0.3, s.z) * (1.0 - black);
    if (wet) { base *= vec3f(1.30, 0.98, 0.72); }
    let f = (0.03 + 0.12 * pow(1.0 - c, 5.0)) * (1.0 - 0.8 * black) + 0.10 * smoothstep(0.0, 0.3, s.z);
    return Paint(base, lean, vec3f(f), n, ember, 0.0);
  }
  if (S.b[b].look == 3u) {
    let coarse = noise3(q * 7.0 + 3.0) * 0.6 + noise3(q * 19.0) * 0.4;
    let fine = noise3(q * 70.0) * 0.5 + noise3(q * 170.0) * 0.5;
    base *= 0.62 + 0.45 * coarse + 0.35 * fine;
    if (wet) { base *= 0.62; }
    return Paint(base, lean, vec3f(0.03), n, glow(S.b[b].temp), 0.0);
  }
  if (S.b[b].shape == 3u) {
    let a = atan2(q.z, q.x) / PI * 4.0;
    base = mix(vec3f(0.84, 0.83, 0.80), vec3f(0.84, 0.09, 0.05), step(0.5, fract(a)));
  }
  let f = 0.04 + 0.5 * pow(1.0 - c, 5.0);
  return Paint(base, lean, vec3f(f), n, glow(S.b[b].temp), 0.0);
}

// Small glazed tiles, filtered so distant grout does not shimmer.
fn dye_wall(x: vec3f, n: vec3f, rd: vec3f, dist: f32) -> Paint {
  var uv = x.xy;
  if (abs(n.x) > 0.5) { uv = x.zy; }
  if (abs(n.y) > 0.5) { uv = x.xz; }
  let band = abs(n.y) < 0.5 && uv.y > E.rim - 0.2 && uv.y < E.rim;
  let size = select(0.1, 0.05, band);
  let u = uv / size;
  let g = 0.5 - abs(fract(u) - 0.5);
  let blur = clamp(dist * E.sharp / size / max(abs(dot(rd, n)), 0.25), 0.004, 0.5);
  let line = smoothstep(vec2f(0.028 - blur), vec2f(0.034 + blur), g);
  let tile = line.x * line.y;
  let id = floor(u);
  let v = hash3(vec3f(id, 1.0 + n.x * 2.0 + n.y * 5.0));
  var base = mix(vec3f(0.50, 0.66, 0.70), vec3f(0.74, 0.84, 0.85), v);
  if (band) { base = mix(vec3f(0.020, 0.085, 0.16), vec3f(0.05, 0.20, 0.30), v * v); }
  base = mix(vec3f(0.33, 0.36, 0.36), base, tile);
  let shine_ = tile * (0.03 + 0.5 * pow(1.0 - max(dot(n, -rd), 0.0), 5.0));
  return Paint(base * 0.62, 1.0, vec3f(shine_), n, vec3f(0.0), 0.0);
}

// Where a ray has ended.
const NOWHERE: u32 = 0u;
const ON_BODY: u32 = 1u;
const ON_WALL: u32 = 2u;
const ON_HEAP: u32 = 3u;   // sand, lava or rock
struct End { what: u32, id: u32, x: vec3f, n: vec3f, rd: vec3f, dist: f32, wet: bool }
fn shade(e: End) -> vec3f {
  var n = e.n;
  var net = 1.0;
  var where_ = BETWEEN;
  var me = -1;
  var off = 0.02;
  if (e.what == ON_BODY) {
    let q = unturn(S.b[e.id].rot, e.x - S.b[e.id].pos);
    let soft = select(0.0, 0.016, S.b[e.id].shape == 2u);
    n = turn(S.b[e.id].rot, shape_distance(S.b[e.id].shape, S.b[e.id].dims - soft, q).xyz);
    net = 0.6;
    where_ = ON_TOP;
    me = i32(e.id);
    off = 0.012;
  } else if (e.what == ON_HEAP) {
    net = select(0.7, 0.8, e.id == SAND);
    where_ = select(ON_TOP, NEAR_FLOOR, e.id == SAND);
  } else if (n.y > 0.5) {
    where_ = ON_FLOOR;
    off = 0.0;
  }
  var l = lit_on(e.x + n * off, n, e.wet, net, where_, me);

  var p: Paint;
  if (e.what == ON_BODY) {
    p = dye_body(e.id, e.x, n, e.rd, e.wet);
    if (e.wet && S.b[e.id].look != 1u) { l = mix(vec3f(dot(l, vec3f(0.38, 0.42, 0.20))), l, 0.45); }
  } else if (e.what == ON_HEAP) {
    if (e.id == SAND) { p = dye_sand(e.x, n, e.wet, e.dist); } else { p = dye_lava(e.x, n, e.rd, e.wet, e.id == ROCK); }
    if (e.wet && p.sandy > 0.0) { l = mix(vec3f(dot(l, vec3f(0.42, 0.42, 0.16))), l, 0.45); }
  } else {
    p = dye_wall(e.x, n, e.rd, e.dist);
    if (n.y > 0.5) {
      if (e.wet) { l += LAMP * E.lamp * exp(-WATER_FADE * E.rim * 0.8) * dapple(e.x, ON_FLOOR) * 0.33; }
    } else {
      l *= 0.80;
    }
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u || S.b[b].temp < 480.0 || S.b[b].fuel >= 0.0) { continue; }
      let r = S.b[b].pos - e.x;
      let d = length(r);
      let k = min(S.b[b].radius / d, 1.0);
      l += glow(S.b[b].temp) * k * k * max(dot(n, r / d), 0.0) * 0.45;
    }
    if (e.wet) { p.gloss = vec3f(0.0); }
  }
  let seen = mirror_view(e.x, reflect(e.rd, p.n), e.what == ON_WALL);
  return p.base * max(l, vec3f(0.0)) * p.lean + p.gloss * seen + p.glow;
}

// The room behind the tank: plain, so nothing competes with the pool.
fn room(d: vec3f) -> vec3f {
  let up = clamp(d.y, -1.0, 1.0);
  return mix(vec3f(0.030, 0.045, 0.062), vec3f(0.007, 0.010, 0.017), smoothstep(-0.25, 0.55, up)) * (0.35 + 0.65 * E.lamp);
}
fn backdrop(ro: vec3f, rd: vec3f) -> vec3f {
  let size = tank();
  if (rd.y < -0.001) {
    let t = (-0.06 - ro.y) / rd.y;
    let x = ro + rd * t;
    let q = abs(x.xz - 0.5 * size.xz) - 0.5 * size.xz;
    let d = length(max(q, vec2f(0.0)));
    var c = vec3f(0.013, 0.018, 0.025);
    c += POOL * 0.13 * (0.25 + 0.75 * E.lamp) * exp(-d * 1.7);
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u) { continue; }
      let r = S.b[b].pos - x;
      c += select(vec3f(0.0), glow(S.b[b].temp), S.b[b].fuel < 0.0) * 0.006 * S.b[b].radius / (0.3 + dot(r, r));
    }
    let f = 0.02 + 0.98 * pow(1.0 - abs(rd.y), 5.0);
    c += f * room(reflect(rd, vec3f(0.0, 1.0, 0.0)));
    return mix(c, room(vec3f(rd.x, 0.0, rd.z)), smoothstep(4.0, 16.0, t));
  }
  return room(rd);
}

// ---- the inside of ice -----------------------------------------------------

struct Inside { col: vec3f, thr: vec3f }

fn grain_near(x: vec3f) -> u32 {
  let c = clamp(vec3i(x / P.h), vec3i(0), vec3i(P.n) - 1);
  return u32(textureLoad(extras, c, 0).w);
}
// Steps across facets until the point is inside the grain it is given.
fn settle_grain(g0: u32, x: vec3f) -> u32 {
  var g = g0;
  for (var k = 0; k < 4 && g > 0u; k++) {
    let q = unturn(grains[g].rot, x - grains[g].anchor);
    var next = 0u;
    var worst = 0.002;
    for (var i = grains[g].first; i < grains[g].first + grains[g].faces; i++) {
      let f = facets[i];
      if (f.bond == 0xffffffffu || bonds[f.bond].strength <= 0.0) { continue; }
      let d = dot(f.n, q) - f.d;
      if (d > worst) { worst = d; next = select(bonds[f.bond].a, bonds[f.bond].b, bonds[f.bond].a == g); }
    }
    if (next == 0u) { break; }
    g = next;
  }
  return g;
}

// Light through ice, grain by grain. Every face between grains catches a
// little light; a face that has cracked catches a lot.
fn through_ice(o: vec3f, d: vec3f, len: f32, light: vec3f) -> Inside {
  var col = vec3f(0.0);
  var thr = vec3f(1.0);
  let l = light * vec3f(0.92, 0.98, 1.0);
  let l2 = light * vec3f(0.86, 0.96, 1.0);
  var t = 0.0;
  var g = settle_grain(grain_near(o + d * 0.004), o + d * 0.004);
  for (var hop = 0; hop < 7; hop++) {
    if (g == 0u || grains[g].faces == 0u) { break; }
    let q = unturn(grains[g].rot, o + d * t - grains[g].anchor);
    let w = unturn(grains[g].rot, d);
    var out = len - t;
    var by = 0xffffffffu;
    var bn = vec3f(0.0);
    for (var i = grains[g].first; i < grains[g].first + grains[g].faces; i++) {
      let f = facets[i];
      let k = dot(f.n, w);
      if (k <= 1e-4) { continue; }
      let s = (f.d - dot(f.n, q)) / k;
      if (s < out) { out = max(s, 0.0); by = f.bond; bn = f.n; }
    }
    // Fine bubbles, thicker in the heart of each grain.
    let mid = q + w * out * 0.5;
    let seed = f32(g) * 7.13;
    let milk = noise3(mid * 11.0 + seed) * 0.65 + noise3(mid * 34.0 + seed) * 0.35;
    let slush = 1.0 - grains[g].held;
    let haze = 0.22 + 2.6 * smoothstep(0.48, 0.90, milk) + 9.0 * slush;
    let a = 1.0 - exp(-haze * out);
    col += thr * mix(l, l2, t / len) * vec3f(0.80, 0.91, 0.97) * a * 0.62;
    thr *= (1.0 - a) * exp(-vec3f(0.62, 0.16, 0.09) * out);
    t += out + 1e-4;
    if (t >= len || by == 0xffffffffu) { break; }
    let whole = bonds[by].strength > 0.0;
    let p = q + w * out;
    let grit = noise3(p * 42.0 + seed) * 0.6 + noise3(p * 130.0) * 0.4;
    let edge_on = 1.0 / max(abs(dot(bn, w)), 0.22);
    var sheet = 0.018 * edge_on;
    if (!whole) { sheet = clamp((0.07 + 0.36 * smoothstep(0.42, 0.80, grit)) * edge_on * 0.75, 0.0, 0.75); }
    col += thr * l * vec3f(0.84, 0.95, 1.0) * sheet * 0.72;
    thr *= 1.0 - sheet;
    if (!whole) {
      g = settle_grain(grain_near(o + d * (t + 0.01)), o + d * (t + 0.01));
      let z = unturn(grains[g].rot, o + d * t - grains[g].anchor);
      if (g == 0u || dot(z, z) > 0.2) { break; }
      continue;
    }
    g = select(bonds[by].a, bonds[by].b, bonds[by].a == g);
  }
  if (t < len) {
    let a = 1.0 - exp(-2.0 * (len - t));
    col += thr * l * vec3f(0.80, 0.91, 0.97) * a * 0.6;
    thr *= 1.0 - a;
  }
  return Inside(col, thr);
}

// Steam, flames and smoke, in one walk along the ray. The grid only knows how
// much of each is where; wisps and tongues are finer than that, so the lookups
// are stirred, faster and in longer streaks where it rises fast.
fn through_air(x: vec3f, rd: vec3f, len: f32, rnd: f32) -> Inside {
  var col = vec3f(0.0);
  var thr = vec3f(1.0);
  let size = tank();
  let fire = P.burns == 1u;
  let k = select(12, 26, fire);
  let part = len / f32(k);
  let t = E.time;
  for (var i = 0; i < k; i++) {
    let p = x + rd * part * (f32(i) + rnd);
    var calm = vec4f(0.0);
    if (fire) { calm = textureSampleLevel(airs, smp, p / size, 0.0); }
    let burning = max(calm.z, calm.y) >= 0.002 || calm.w >= 0.3;
    let q = p * 9.0 - vec3f(0.0, t * select(2.2, 9.0, calm.z > 0.01), 0.0);
    let stir = vec3f(noise3(q), noise3(q + 17.0), noise3(q + 43.0)) - 0.5;
    let e = textureSampleLevel(extras, smp, (p + stir * 0.13) / size, 0.0);
    var a = vec4f(0.0);   // steam, smoke
    let curl = noise3(p * 17.0 - vec3f(0.0, t * 2.6, 0.0) + stir * 2.0);
    if (e.x >= 0.004) { a.x = 1.0 - exp(-e.x * smoothstep(0.15, 0.85, curl + 0.35 * min(e.x, 1.0)) * 5.2 * part); }
    if (burning) {
      let f = textureSampleLevel(airs, smp, (p + stir * vec3f(0.13, 0.10, 0.13)) / size, 0.0);
      if (f.z > 0.004) {
        let lick = noise3(vec3f(p.x * 26.0, p.y * 9.0 - t * 11.0, p.z * 26.0) + stir * 3.0);
        let d = f.z * smoothstep(0.30, 0.66, lick + 0.40 * min(f.z * 1.6, 1.0));
        let b = 1.0 - exp(-d * part * 24.0);
        // Yellow where the soot is hot, redder at the tips.
        let hot = clamp(f.w / 8.0, 0.0, 1.0) * 0.6 + 0.5 * min(d, 1.0);
        col += thr * mix(vec3f(2.2, 0.30, 0.03), vec3f(4.4, 1.75, 0.30), smoothstep(0.15, 0.95, hot)) * b;
        thr *= 1.0 - 0.45 * b;
      }
      if (f.y > 0.003) { a.y = 1.0 - exp(-f.y * smoothstep(0.1, 0.9, curl + 0.3 * min(f.y, 1.0)) * part * 9.0); }
    }
    if (a.x + a.y < 0.001) { continue; }
    // Thin edges catch the lamp, thick middles shade themselves.
    let up = textureSampleLevel(extras, smp, (p + LIGHT * 0.12) / size, 0.0).x
           + textureSampleLevel(extras, smp, (p + LIGHT * 0.30) / size, 0.0).x;
    let l = light_at(p, false);
    col += thr * l * (0.25 + 0.75 * exp(-up * 0.7)) * vec3f(0.78, 0.84, 0.90) * a.x * 0.85;
    thr *= 1.0 - a.x;
    col += thr * l * vec3f(0.12, 0.117, 0.113) * a.y;
    thr *= 1.0 - a.y;
  }
  return Inside(col, thr);
}

// ---- the path of one ray ---------------------------------------------------

struct Shot { color: vec3f, depth: f32 }

fn trace(eye: vec3f, dir: vec3f, rnd: f32) -> Shot {
  let size = tank();
  let inv0 = 1.0 / select(dir, vec3f(1e-6), abs(dir) < vec3f(1e-6));
  let a0 = -eye * inv0;
  let b0 = (size - eye) * inv0;
  let mn = min(a0, b0);
  let mx = max(a0, b0);
  let t0 = max(max(mn.x, mn.y), max(mn.z, 0.0));
  let t1 = min(mx.x, min(mx.y, mx.z));
  if (t0 >= t1) { return Shot(backdrop(eye, dir), 60.0); }

  let cell = 0.5 * P.h;
  var x = eye + dir * (t0 + 1e-4);
  var rd = dir;
  var col = vec3f(0.0);
  var thr = vec3f(1.0);
  var m = medium_of(shape_at(x));
  var depth = 60.0;
  var gone = t0;
  var end = End(NOWHERE, 0u, vec3f(0.0), vec3f(0.0), dir, 0.0, false);

  if (t0 > 0.0 && m != AIR) {
    // In through the cut side.
    var n = vec3f(0.0, 1.0, 0.0);
    if (mn.x == t0) { n = vec3f(-sign(dir.x), 0.0, 0.0); }
    else if (mn.z == t0) { n = vec3f(0.0, 0.0, -sign(dir.z)); }
    // A real cut face seen edge-on is a mirror, and hides the pool. Hold back.
    let f = min(fresnel(max(dot(-rd, n), 0.0), 1.0, bend_of(m)), 0.25);
    col += f * sky(reflect(rd, n)) * 0.8;
    thr *= 1.0 - f;
    if (!is_clear(m)) {
      return Shot(shade(End(ON_HEAP, m, x, normalize(n + LIGHT * 0.6), dir, t0, false)) * 0.95, t0);
    }
    rd = refract(rd, n, 1.0 / bend_of(m));
    depth = t0;
  }
  // Fine bright edges, so the open part of the tank can be seen.
  {
    let e = min(x, size - x);
    let near = vec3f(1.0) - smoothstep(vec3f(0.0), vec3f(max(0.005, t0 * E.sharp * 1.2)), e);
    let two = near.x * near.y + near.y * near.z + near.x * near.z;
    col += vec3f(0.10, 0.17, 0.20) * clamp(two, 0.0, 1.0) * 1.4;
  }

  for (var turns = 0; turns < 9; turns++) {
    let inv = 1.0 / select(rd, vec3f(1e-6), abs(rd) < vec3f(1e-6));
    let ends = max(-x * inv, (size - x) * inv);
    let wall = max(min(ends.x, min(ends.y, ends.z)), 0.0);
    let solid = body_hit(x, rd, wall);
    let step_ = follow(x, rd, m, solid.t, select(0.0, 0.12 * cell, turns > 0));
    let len = step_.t;

    // What lies along the way.
    if (m == WATER) {
      let k = 3;
      let part = len / f32(k);
      for (var i = 0; i < k; i++) {
        let p = x + rd * part * (f32(i) + rnd);
        let e = textureSampleLevel(extras, smp, p / size, 0.0);
        let foam = e.y;
        let cloud = 0.028 + 5.0 * foam;
        let l = light_at(p, true);
        let a = 1.0 - exp(-cloud * part);
        col += thr * l * mix(vec3f(0.30, 0.80, 0.92), vec3f(0.95), clamp(foam * 3.0, 0.0, 1.0)) * a;
        thr *= exp(-(WATER_FADE + cloud) * part);
      }
    } else if (m == AIR) {
      let a = through_air(x, rd, len, rnd);
      col += thr * a.col;
      thr *= a.thr;
    } else {
      let deep = m == JELLY && x.y < E.rim - 0.3;
      let l = light_at(x + rd * min(len * 0.5, 0.25), deep);
      if (m == ICE) {
        let i = through_ice(x, rd, max(len, 1e-3), l);
        col += thr * i.col;
        thr *= i.thr;
      } else if (m == JELLY) {
        col += thr * l * vec3f(0.95, 0.16, 0.30) * (1.0 - exp(-2.2 * len)) * 0.8;
        thr *= exp(-vec3f(1.1, 6.0, 4.6) * len);
      } else {
        // Oil and honey: clear, but strongly coloured. Blue goes first, then
        // green.
        let thick = select(vec3f(0.22, 1.15, 6.5), vec3f(0.9, 5.5, 34.0), m == HONEY);
        let cloud = select(0.10, 0.9, m == HONEY);
        let tint = select(vec3f(1.0, 0.64, 0.12), vec3f(1.0, 0.46, 0.05), m == HONEY);
        col += thr * dot(l, vec3f(0.4, 0.45, 0.15)) * tint * (1.0 - exp(-cloud * len)) * 0.8;
        thr *= exp(-(thick + cloud) * len);
      }
    }
    if (max(thr.x, max(thr.y, thr.z)) < 0.012) { break; }

    x += rd * len;
    gone += len;
    if (!step_.hit) {
      if (depth > 50.0) { depth = gone; }
      if (solid.body >= 0) {
        end = End(ON_BODY, u32(solid.body), x, vec3f(0.0), rd, gone, m != AIR);
        break;
      }
      if (len < wall - 1e-3) { break; }
      // Left the tank: tiles below the rim, open air above it.
      var n = vec3f(0.0, -sign(rd.y), 0.0);
      if (wall == ends.x) { n = vec3f(-sign(rd.x), 0.0, 0.0); }
      else if (wall == ends.z) { n = vec3f(0.0, 0.0, -sign(rd.z)); }
      if (n.y < -0.5 || (x.y > E.rim && abs(n.y) < 0.5)) {
        if (depth == gone) { depth = 60.0; }
        return Shot(col + thr * backdrop(x, rd), depth);
      }
      end = End(ON_WALL, 0u, x, n, rd, gone, m != AIR);
      break;
    }

    // A surface.
    if (depth > 50.0) { depth = gone; }
    let now = medium_of(step_.s);
    if (now == m) { x += rd * 0.25 * cell; continue; }
    let by = channel(m, now);
    var wide = 1.0;
    if (by == 1u) { wide = 0.7; } else if (by == 2u || by >= 6u) { wide = 2.0; }
    var n = normal_at(x, by, wide);
    if (by == 0u && (m == WATER || now == WATER)) { n = rippled(n, x); }
    if (dot(n, rd) > 0.0) { n = -n; }

    if (!is_clear(now)) {
      end = End(ON_HEAP, now, x, n, rd, gone, m != AIR);
      break;
    }
    let n1 = bend_of(m);
    let n2 = bend_of(now);
    let c = max(dot(-rd, n), 0.0);
    let f = fresnel(c, n1, n2);
    if (f > 0.999) {
      // The underside of the surface is a mirror.
      rd = reflect(rd, n);
      x += n * 0.06 * cell;
      continue;
    }
    if (m == AIR || (m == WATER && now == ICE)) {
      let l = light_at(x, m == WATER);
      var a = 0.0;
      var c_ = vec3f(0.0);
      if (m == AIR) {
        col += thr * f * mirror_view(x, reflect(rd, n), false);
        if (now == ICE) {
          // Dry ice has a frosted skin; wet ice hardly any.
          let q = x * 38.0;
          a = 0.05 + 0.15 * smoothstep(0.40, 0.85, noise3(q) * 0.6 + noise3(q * 3.1) * 0.4);
          c_ = vec3f(0.88, 0.95, 1.0) * 0.75 * (0.45 + 0.55 * clamp(dot(n, LIGHT), 0.0, 1.0));
        } else if (now == WATER) {
          let white = clamp(textureSampleLevel(extras, smp, (x - n * 0.5 * P.h) / size, 0.0).y * 1.6, 0.0, 0.85);
          if (white > 0.02) {
            let fleck = noise3(x * 55.0) * 0.6 + noise3(x * 140.0) * 0.4;
            a = white * smoothstep(0.75 - white, 1.05 - white, fleck);
            c_ = vec3f(0.86, 0.92, 0.94) * 0.62;
          }
        }
      } else {
        a = 0.05 + 0.35 * pow(1.0 - c, 3.0);
        c_ = vec3f(0.80, 0.94, 1.0) * 0.55;
      }
      col += thr * a * c_ * l;
      thr *= 1.0 - a;
    }
    thr *= 1.0 - f;
    rd = normalize(refract(rd, n, n1 / n2));
    m = now;
    x -= n * 0.03 * cell;
  }
  if (end.what != NOWHERE) { return Shot(col + thr * shade(end), depth); }
  // Out of turns: whatever is left is lost in the blue of the pool.
  return Shot(col + thr * POOL * 0.35, depth);
}

@compute @workgroup_size(8, 8)
fn draw(@builtin(global_invocation_id) id: vec3u) {
  if (any(vec2f(id.xy) >= E.small)) { return; }
  let at_ = (vec2f(id.xy) + 0.5 + E.jitter) / E.small * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0);
  let rd = normalize(E.ahead + (E.right * at_.x * E.aspect + E.up * (at_.y - E.lift)) * E.zoom);
  let base = fract(52.9829189 * fract(dot(vec2f(id.xy), vec2f(0.06711056, 0.00583715))));
  let rnd = fract(base + f32(E.frame % 64u) * 0.61803399);
  grain_ = fract(rnd * 5.17 + base);
  let s = trace(E.pos, rd, rnd);
  textureStore(picture, id.xy, vec4f(min(s.color, vec3f(60.0)), s.depth * dot(rd, E.ahead)));
}
