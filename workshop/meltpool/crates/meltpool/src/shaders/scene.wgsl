// What the eye can see and how light behaves there. Shared by the passes that
// follow rays: the picture itself and the light on the pool floor.

struct Eye {
  pos: vec3f, aspect: f32,
  right: vec3f, zoom: f32,
  up: vec3f, time: f32,
  ahead: vec3f, rim: f32,         // height of the pool edge
  was_pos: vec3f, lift: f32,      // last frame's camera; how far the picture is slid up
  was_right: vec3f, frame: u32,
  was_up: vec3f, sharp: f32,      // size of a pixel, radians
  was_ahead: vec3f, was_lift: f32,
  small: vec2f, full: vec2f,      // traced size and final size, pixels
  jitter: vec2f, lamp: f32, still: f32,
}
@group(0) @binding(1) var<uniform> E: Eye;
@group(0) @binding(2) var shapes: texture_3d<f32>;
@group(0) @binding(3) var extras: texture_3d<f32>;   // steam, foam, warmth of the steam, ice grain
@group(0) @binding(4) var smp: sampler;
@group(0) @binding(5) var<storage, read> S: Solids;
@group(0) @binding(7) var<storage, read> bricks: array<u32>;

@group(0) @binding(12) var ripples: texture_2d<f32>;
@group(0) @binding(13) var others: texture_3d<f32>;  // distances to oil, honey, lava, rock
@group(0) @binding(14) var shine: texture_3d<f32>;   // glow of lava and flames reaching each place

const AIR: u32 = 99u;
const LIGHT: vec3f = vec3f(0.2098, 0.9681, 0.1370);   // towards the main lamp
const LAMP: vec3f = vec3f(1.0, 0.95, 0.87);
const POOL: vec3f = vec3f(0.07, 0.50, 0.60);          // underwater lamps
const WATER_FADE: vec3f = vec3f(0.44, 0.100, 0.070);  // absorbed per metre

// The light map covers a little more than the floor, so that slanting light
// on the walls can be looked up too.
const FLOOR_SPAN: f32 = 1.4;
fn floor_uv(x: vec2f) -> vec2f { return (x / tank().xz + 0.2) / FLOOR_SPAN; }
// The same light a little higher up, this far apart. The map has the floor in
// its top half and four of these in the bottom half.
const SLICE: f32 = 0.25;

// Distances to all there is: x wet or solid, ice, sand, jelly; then oil, honey,
// lava, rock.
struct Near { a: vec4f, b: vec4f }
const FAR: vec4f = vec4f(3.0);
fn shape_at(x: vec3f) -> Near {
  let q = x / tank();
  var n = Near(textureSampleLevel(shapes, smp, q, 0.0), FAR);
  if (P.syrup == 1u) { n.b = textureSampleLevel(others, smp, q, 0.0); }
  return n;
}

fn medium_of(s: Near) -> u32 {
  if (s.a.y < 0.0) { return ICE; }
  if (s.b.w < 0.0) { return ROCK; }
  if (s.b.z < 0.0) { return LAVA; }
  if (s.a.z < 0.0) { return SAND; }
  if (s.a.w < 0.0) { return JELLY; }
  if (s.b.y < 0.0) { return HONEY; }
  if (s.b.x < 0.0) { return OIL; }
  if (s.a.x < 0.0) { return WATER; }
  return AIR;
}
fn least(v: vec4f) -> f32 { return min(min(v.x, v.y), min(v.z, v.w)); }
// How far until the medium changes, in fine cells. Each is cut short by those
// that come before it in the list above.
fn gap(s: Near, m: u32) -> f32 {
  if (m == AIR) { return min(least(s.a), least(s.b)); }
  let stone = min(s.b.z, s.b.w);
  if (m == ICE) { return min(-s.a.y, 9.0); }
  if (m == JELLY) { return min(min(-s.a.w, s.a.y), min(s.a.z, stone)); }
  let hard = min(min(s.a.y, s.a.z), min(s.a.w, stone));
  if (m == HONEY) { return min(-s.b.y, hard); }
  if (m == OIL) { return min(min(-s.b.x, s.b.y), hard); }
  if (m == WATER) { return min(min(-s.a.x, min(s.b.x, s.b.y)), hard); }
  if (m == SAND) { return -s.a.z; }
  return -min(s.b.z, s.b.w);
}
// Can light get into it?
fn is_clear(m: u32) -> bool { return m != SAND && m != LAVA && m != ROCK; }

fn hash3(p: vec3f) -> f32 {
  var q = fract(p * vec3f(0.1031, 0.1030, 0.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
fn noise3(x: vec3f) -> f32 {
  let i = floor(x);
  let f = fract(x);
  let u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(mix(hash3(i), hash3(i + vec3f(1.0, 0.0, 0.0)), u.x),
        mix(hash3(i + vec3f(0.0, 1.0, 0.0)), hash3(i + vec3f(1.0, 1.0, 0.0)), u.x), u.y),
    mix(mix(hash3(i + vec3f(0.0, 0.0, 1.0)), hash3(i + vec3f(1.0, 0.0, 1.0)), u.x),
        mix(hash3(i + vec3f(0.0, 1.0, 1.0)), hash3(i + vec3f(1.0, 1.0, 1.0)), u.x), u.y), u.z);
}

// One of the eight distances: whose surface is this? 0-3 are those in
// `shapes`, 4-7 those in `others`.
fn channel(a: u32, b: u32) -> u32 {
  if (a == ICE || b == ICE) { return 1u; }
  if (a == ROCK || b == ROCK) { return 7u; }
  if (a == LAVA || b == LAVA) { return 6u; }
  if (a == SAND || b == SAND) { return 2u; }
  if (a == JELLY || b == JELLY) { return 3u; }
  if (a == HONEY || b == HONEY) { return 5u; }
  if (a == OIL || b == OIL) { return select(4u, 0u, a == AIR || b == AIR); }
  return 0u;
}
fn normal_at(x: vec3f, by: u32, e: f32) -> vec3f {
  let r = e * 0.5 * P.h;
  // Four corners of a tetrahedron: a gradient for four lookups.
  let k = vec2f(1.0, -1.0);
  var o = array<vec3f, 4>(k.xyy, k.yyx, k.yxy, k.xxx);
  var g = vec3f(0.0);
  for (var i = 0; i < 4; i++) {
    let q = (x + o[i] * r) / tank();
    if (by < 4u) { g += o[i] * textureSampleLevel(shapes, smp, q, 0.0)[by]; }
    else { g += o[i] * textureSampleLevel(others, smp, q, 0.0)[by - 4u]; }
  }
  return g / max(length(g), 1e-5);
}

// Tilts a mostly level water surface by the fine ripples on it.
fn rippled(n: vec3f, x: vec3f) -> vec3f {
  let s = textureSampleLevel(ripples, smp, x.xz / tank().xz, 0.0).zw;
  let level = smoothstep(0.35, 0.8, abs(n.y));
  return normalize(n - vec3f(s.x, 0.0, s.y) * n.y * level * 1.5);
}

struct Step { t: f32, hit: bool, s: Near }

fn brick_dims() -> vec3u { return (P.n + 1u) / 2u; }

// Follows a straight ray through one medium until it changes, or `far`.
fn follow(o: vec3f, d: vec3f, m: u32, far: f32, start: f32) -> Step {
  let cell = 0.5 * P.h;
  let brick = 2.0 * P.h;
  let inv = 1.0 / select(d, vec3f(1e-6), abs(d) < vec3f(1e-6));
  let bd = vec3i(brick_dims());
  var t = start;
  var before = start;
  var s = Near(FAR, FAR);
  for (var i = 0; i < 110; i++) {
    if (t >= far) { return Step(far, false, s); }
    let x = o + d * t;
    let b = clamp(vec3i(x / brick), vec3i(0), bd - 1);
    let empty = bricks[u32(b.x + bd.x * (b.y + bd.y * b.z)) + u32(bd.x * bd.y * bd.z)];
    if (empty > 0u) {
      // Nothing within this many bricks: go straight to the edge of them.
      let r = f32(empty - 1u);
      let lo = (vec3f(b) - r) * brick;
      let hi = (vec3f(b) + 1.0 + r) * brick;
      let e = max((lo - x) * inv, (hi - x) * inv);
      before = t;
      t += min(e.x, min(e.y, e.z)) + 0.02 * cell;
      continue;
    }
    s = shape_at(x);
    let g = gap(s, m);
    if (g < 0.012) {
      if (t == start) { t += 0.3 * cell; if (i < 4) { continue; } }
      // Home in between the last point inside and this one.
      var a = before;
      var c = t;
      for (var k = 0; k < 5; k++) {
        let mid = 0.5 * (a + c);
        s = shape_at(o + d * mid);
        if (gap(s, m) < 0.012) { c = mid; } else { a = mid; }
      }
      return Step(c, true, shape_at(o + d * min(c + 0.03 * cell, far)));
    }
    before = t;
    t += max(g * 0.82, 0.3) * cell;
  }
  return Step(min(t, far), false, s);
}

struct Touch { t: f32, body: i32 }

// First body along a ray.
fn body_hit(o: vec3f, d: vec3f, far: f32) -> Touch {
  var best = Touch(far, -1);
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let r = S.b[b].pos - o;
    let along = dot(r, d);
    let miss2 = dot(r, r) - along * along;
    let big = S.b[b].radius;
    if (miss2 > big * big || along < -big) { continue; }
    let half = sqrt(big * big - miss2);
    if (S.b[b].shape == 1u) {
      let t = along - half;
      if (t > 0.0 && t < best.t) { best = Touch(t, i32(b)); }
      continue;
    }
    // Boxes with slightly rounded edges, and rings: walk by distance.
    let soft = select(0.0, 0.016, S.b[b].shape == 2u);
    let lo = unturn(S.b[b].rot, -r);
    let ld = unturn(S.b[b].rot, d);
    var t = max(along - half, 0.0);
    let end = min(along + half, best.t);
    let most = select(40, 72, S.b[b].shape >= 5u);
    for (var k = 0; k < most && t < end; k++) {
      let q = shape_far(S.b[b].shape, S.b[b].dims - soft, lo + ld * t) - soft;
      if (q < 0.0006) { best = Touch(t, i32(b)); break; }
      t += q;
    }
  }
  return best;
}
