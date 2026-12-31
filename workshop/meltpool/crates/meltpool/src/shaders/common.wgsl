// Shared by every pass.
//
// Units: metres, seconds, degrees C. Mass is counted in "cells of water"
// (1.0 = one grid cell full of water) and heat in the energy that warms one
// such cell by 1 C, so every sum on the grid stays near 1.
//
// The tank is n.x * n.y * n.z cells with its inside corner at the origin.
// Velocities live on cell faces and everything else at cell centres. Arrays
// carry one spare layer all round, so neighbours never need a bounds check.

const FP: f32 = 1048576.0;      // grid fixed point: range +-2048, step 1e-6
const FPB: f32 = 65536.0;       // sums for rigid things: range +-32768
const MAX_BODIES: u32 = 64u;
const MAX_GRAINS: u32 = 1024u;
const MAX_BONDS: u32 = 8192u;
const WELDS_EACH: u32 = 6u;
const WELDS: u32 = 6144u;       // WELDS_EACH * MAX_GRAINS
const PI: f32 = 3.14159265;

const WATER: u32 = 0u;
const ICE: u32 = 1u;
const SAND: u32 = 2u;
const JELLY: u32 = 3u;
const OIL: u32 = 4u;
const HONEY: u32 = 5u;
const LAVA: u32 = 6u;
const ROCK: u32 = 7u;
const STEAM: u32 = 8u;   // from here on it takes up no room on the grid
const GONE: u32 = 9u;    // drained or burnt: a free place in the list

// Heat content of water per unit mass, in "degrees of liquid water".
// Below 0 it is ice; 0..FUSION is melting ice; then liquid; then boiling.
const FUSION: f32 = 79.8;       // 334 kJ/kg
const BOIL_START: f32 = 179.8;  // liquid at 100 C
const BOIL_END: f32 = 718.8;    // + 2257 kJ/kg
const ICE_CAP: f32 = 0.5;       // 2.1 kJ/kg K
const STEAM_CAP: f32 = 0.48;
// Basalt, in the same units: solid up to ROCK_SOFT, liquid from ROCK_LIQUID.
const ROCK_CAP: f32 = 0.25;     // 1.05 kJ/kg K
const ROCK_MELTS: f32 = 1050.0; // C
const ROCK_SOFT: f32 = 262.5;   // ROCK_CAP * ROCK_MELTS
const ROCK_LIQUID: f32 = 358.0; // + 400 kJ/kg

struct Material {
  rho: f32,       // density / water
  shear: f32,     // shear modulus / water density, (m/s)^2
  friction: f32,  // shear stress held per unit of pressure
  heat_cap: f32,  // specific heat / water
  conduct: f32,   // conductivity / (water density * specific heat), m^2/s
  expand: f32,    // volume gained per degree C
  pull: f32,      // resistance to being stretched apart, as shear
  thick: f32,     // kinematic viscosity at 20 C (lava: just melted), m^2/s
  thin: f32,      // how fast heat thins it, per degree C
  pad0: f32, pad1: f32, pad2: f32,
}

struct Params {
  n: vec3u, count: u32,
  h: f32, dt: f32, gravity: f32, time: f32,
  heat_dt: f32, air_temp: f32, air_rate: f32, body_count: u32,
  tool_ro: vec3f, tool_mode: u32,     // 0 none, 1 push, 2 heat, 3 freeze, 4 erase, 5 cut
  tool_rd: vec3f, tool_radius: f32,
  tool_turn: vec3f, tool_power: f32,  // d(tool_rd)/dt
  tool_start: u32, blend: f32, drift: f32, frame: u32,
  frame_dt: f32, steam_share: f32, glue: f32, pad0: u32,
  rest: f32, grain_count: u32, bond_count: u32, syrup: u32,  // 1: something is thick
  breeze: u32, snaps_at: u32, port_count: u32, burns: u32,  // a fan is on; where broken bonds are counted; drains; something can burn
  ports: array<vec4f, 8>,     // drains: middle and radius
  probes: array<vec4f, 4>,    // place, and 1 if in use
  materials: array<Material, 8>,
}

// 64 bytes. The affine velocity field and elastic shape are half floats.
//   tag  bits 0-3 kind, 4 grain edge, 8-17 grain number, 24-31 seed
struct Particle {
  x: vec3f, tag: u32,
  v: vec3f, h: f32,     // heat content per unit mass
  c: vec4u,             // affine rows x and y, then z.x z.y
  d: vec4u,             // z.z and mass; then shape change xx yy, zz xy, xz yz
}

struct Body {
  pos: vec3f, shape: u32,   // 0 empty, then see shape_far
  vel: vec3f, mass: f32,
  rot: vec4f,
  spin: vec3f, radius: f32, // bounding radius
  dims: vec3f, temp: f32,
  inertia: vec3f, heat_cap: f32,
  density: f32, exchange: f32, purse: f32, wind: f32,  // wind: how fast a fan blows, m/s
  color: vec3f, look: u32,
  pivot: vec3f, hold: u32,  // where it hangs, in the room or on its mate; 0 free, 1 fixed, 2 hinge, 3 locked
  arm: vec3f, mate: i32,    // the same point on the body itself; what it hangs on, -1 for the room
  axle: vec3f, motor: f32,  // axis of the hinge on the body; speed its motor wants, rad/s
  axis: vec3f, torque: f32, // the same axis in the room or on the mate; the most the motor can turn with
  fuel: f32, burn: f32, twist: f32, depth: f32,  // share left to burn (-1: cannot), how hard it burns, how far it has turned; kg of wood behind each m^2, or for steel its surface in m^2
  patches: f32, grip: f32, grip_area: f32, spare: f32,  // how many patches of skin are at the surface; the grain it is frozen into, and over how many cells
}

struct Grain {
  pos: vec3f, mass: f32,
  vel: vec3f, size: f32,
  spin: vec3f, born: f32,     // mass it started with
  prev: vec3f, first: u32,    // where it was before the move still to be made; its facets
  dq: vec4f,                  // and the turn still to be made
  i0: vec4f,                  // inverse inertia: xx yy zz xy
  i1: vec4f,                  // xz yz
  need: vec3f, faces: u32,    // momentum its bonds must supply
  phi: vec3f, held: f32,      // strain that supplies it; bond strength left
  cpos: vec3f, cmass: f32,    // for the first grain of a joined piece: the piece
  cvel: vec3f, rock: f32,     // 1 if it is rock, 0 if ice
  cspin: vec3f, rested: f32,  // seconds since it last grew
  kick: vec3f, pad2: f32,     // what walls add to that
  twist: vec3f, pad3: f32,
  rot: vec4f,                 // how it has turned since it formed
  anchor: vec3f, pad4: f32,   // where the middle it grew from is now
}
struct Bond { a: u32, b: u32, area: f32, strength: f32 }
// A flat side of a grain, seen from the middle it grew from.
struct Facet { n: vec3f, d: f32, bond: u32, pad0: u32, pad1: u32, pad2: u32 }

struct Pick { pos: vec3f, body: i32, depth: f32, hit: u32, pad0: u32, pad1: u32 }

struct Solids { b: array<Body, 64>, pick: Pick }

@group(0) @binding(0) var<uniform> P: Params;

// Two numbers in 16 bits each. The built-in way may round to nearest or toward
// zero, depending on the hardware, and small steps add up over thousands of
// frames. This rounds to nearest everywhere, so every GPU gets the same answer.
// (ROUGH is switched on by a check, to imitate the other kind of hardware.)
const ROUGH: bool = false;
fn half_of(v: f32) -> u32 {
  let b = bitcast<u32>(v);
  let sign = (b >> 16u) & 0x8000u;
  let mag = b & 0x7fffffffu;
  if (mag >= 0x477fe000u) { return sign | 0x7bffu; }
  if (mag < 0x38800000u) { return sign | u32(abs(v) * 16777216.0 + select(0.5, 0.0, ROUGH)); }
  return sign | ((mag + select(0x1000u, 0u, ROUGH) - 0x38000000u) >> 13u);
}
fn halves(v: vec2f) -> u32 { return half_of(v.x) | (half_of(v.y) << 16u); }

fn kind_of(tag: u32) -> u32 { return tag & 15u; }
fn now_is(tag: u32, kind: u32) -> u32 { return (tag & ~15u) | kind; }
// Ice and rock come in rigid pieces; everything else on the grid flows.
fn is_hard(kind: u32) -> bool { return kind == ICE || kind == ROCK; }
fn grain_of(tag: u32) -> u32 { return (tag >> 8u) & 1023u; }
fn seed_of(tag: u32) -> f32 { return f32(tag >> 24u) / 255.0; }
fn mass_of(p: Particle) -> f32 { return unpack2x16float(p.d.x).y; }

// Array slot of a cell, or of the low faces of that cell.
fn at(c: vec3i) -> u32 {
  let m = vec3i(P.n) + 2;
  return u32(c.x + 1 + m.x * (c.y + 1 + m.y * (c.z + 1)));
}
fn slots() -> u32 { let m = P.n + 2u; return m.x * m.y * m.z; }
fn tank() -> vec3f { return vec3f(P.n) * P.h; }

fn turn(q: vec4f, v: vec3f) -> vec3f {
  let t = 2.0 * cross(q.xyz, v);
  return v + q.w * t + cross(q.xyz, t);
}
fn unturn(q: vec4f, v: vec3f) -> vec3f { return turn(vec4f(-q.xyz, q.w), v); }
fn spun(q: vec4f, w: vec3f, dt: f32) -> vec4f {
  let h = 0.5 * dt * w;
  return normalize(q + vec4f(h * q.w + cross(h, q.xyz), -dot(h, q.xyz)));
}

fn slab(a: vec3f) -> f32 { return length(max(a, vec3f(0.0))) + min(max(a.x, max(a.y, a.z)), 0.0); }
fn slab2(a: vec2f) -> f32 { return length(max(a, vec2f(0.0))) + min(max(a.x, a.y), 0.0); }
// Turns the plane so that one of `n` equal sectors lies along x.
fn sector(p: vec2f, n: f32) -> vec2f {
  let w = 2.0 * PI / n;
  let a = atan2(p.y, p.x);
  let b = a - w * round(a / w);
  return length(p) * vec2f(cos(b), sin(b));
}
// Signed distance to a body's surface. y is the axis of everything round.
fn shape_far(shape: u32, dims: vec3f, q: vec3f) -> f32 {
  let thin = max(dims.z, 0.35 * P.h);
  let r = length(q.xz);
  switch shape {
    case 1u: { return length(q) - dims.x; }
    case 2u: { return slab(abs(q) - dims); }
    case 3u: { return length(vec2f(r - dims.x, q.y)) - dims.y; }
    case 4u: { return slab2(vec2f(r - dims.x, abs(q.y) - dims.y)); }
    case 5u: {
      // A water wheel: eight buckets between two rims, on spokes.
      let R = dims.x;
      let y = abs(q.y);
      let s = sector(q.xz, 8.0);
      let paddle = slab(vec3f(abs(s.x - 0.80 * R) - 0.20 * R, y - dims.y, abs(s.y) - thin));
      let floor_ = slab2(vec2f(abs(r - 0.61 * R) - thin, y - dims.y));
      let rim = slab2(vec2f(abs(r - 0.80 * R) - 0.20 * R, abs(y - dims.y) - thin));
      let spoke = slab(vec3f(abs(s.x - 0.33 * R) - 0.33 * R, y - 1.5 * thin, abs(s.y) - thin));
      let hub = slab2(vec2f(r - 0.12 * R, y - dims.y));
      return min(min(paddle, floor_), min(rim, min(spoke, hub)));
    }
    case 6u: {
      // A propeller: three blades, steeper near the hub.
      let R = dims.x;
      let s = sector(q.xz, 3.0);
      let a = mix(1.15, 0.45, clamp(s.x / R, 0.0, 1.0));
      let u = cos(a) * s.y + sin(a) * q.y;
      let w = cos(a) * q.y - sin(a) * s.y;
      let wide = dims.y * (0.55 + 0.9 * clamp(s.x / R, 0.0, 1.0) * (1.25 - clamp(s.x / R, 0.0, 1.0)));
      let blade = slab(vec3f(abs(s.x - 0.55 * R) - 0.45 * R, abs(u) - wide, abs(w) - 0.7 * thin)) * 0.85;
      let hub = length(vec3f(q.x, 0.45 * q.y, q.z)) - 0.17 * R;
      return min(blade, hub);
    }
    case 7u: {
      // A basin: a box, open at the top.
      let thin = max(0.022, 0.35 * P.h);
      let inner = slab(vec3f(abs(q.x) - dims.x + 2.0 * thin, abs(q.y - 2.0 * thin - dims.y) - 2.0 * dims.y, abs(q.z) - dims.z + 2.0 * thin));
      return max(slab(abs(q) - dims), -inner);
    }
    case 8u: { return slab2(vec2f(abs(r - dims.x + thin) - thin, abs(q.y) - dims.y)); }
    default: {
      // A fan: a short pipe with a motor and turning blades.
      let R = dims.x;
      let pipe = slab2(vec2f(abs(r - R + thin) - thin, abs(q.y) - dims.y));
      let t = P.time * 14.0;
      let s = sector(vec2f(q.x * cos(t) - q.z * sin(t), q.x * sin(t) + q.z * cos(t)), 5.0);
      let w = 0.86 * q.y - 0.5 * s.y;
      let blade = slab(vec3f(abs(s.x - 0.48 * R) - 0.38 * R, abs(0.86 * s.y + 0.5 * q.y) - 0.20 * R, abs(w) - 0.3 * thin));
      let hub = slab2(vec2f(r - 0.16 * R, abs(q.y) - 0.8 * dims.y));
      return min(pipe, min(blade, hub));
    }
  }
}
// Half the size of the box around it.
fn shape_box(shape: u32, d: vec3f) -> vec3f {
  switch shape {
    case 1u: { return d; }
    case 2u, 7u: { return d; }
    case 3u: { return vec3f(d.x + d.y, d.y, d.x + d.y); }
    case 5u: { return vec3f(d.x, d.y + max(d.z, 0.35 * P.h), d.x); }
    case 6u: { return vec3f(d.x, max(1.1 * d.y, 0.38 * d.x), d.x); }
    default: { return vec3f(d.x, d.y, d.x); }
  }
}
// The same with the outward normal: (n, d).
fn shape_distance(shape: u32, dims: vec3f, q: vec3f) -> vec4f {
  if (shape == 1u) {
    let l = max(length(q), 1e-6);
    return vec4f(q / l, l - dims.x);
  }
  if (shape == 3u) {
    let ring = max(length(q.xz), 1e-6);
    let s = vec2f(ring - dims.x, q.y);
    let l = max(length(s), 1e-6);
    let n = s / l;
    return vec4f(n.x * q.x / ring, n.y, n.x * q.z / ring, l - dims.y);
  }
  if (shape >= 4u) {
    // Four corners of a tetrahedron, then the point itself.
    var n = vec3f(0.0);
    var d = 0.0;
    for (var k = 0; k < 5; k++) {
      let o = select(vec3f(0.0), vec3f(select(-1.0, 1.0, k == 0 || k == 3), select(-1.0, 1.0, k == 2 || k == 3), select(-1.0, 1.0, k == 1 || k == 3)), k < 4);
      d = shape_far(shape, dims, q + o * 0.0015);
      n += o * d;
    }
    return vec4f(n / max(length(n), 1e-9), d);
  }
  let a = abs(q) - dims;
  let sgn = select(vec3f(-1.0), vec3f(1.0), q >= vec3f(0.0));
  let deepest = max(a.x, max(a.y, a.z));
  if (deepest <= 0.0) {
    var n = vec3f(0.0, sgn.y, 0.0);
    if (a.x == deepest) { n = vec3f(sgn.x, 0.0, 0.0); }
    else if (a.z == deepest) { n = vec3f(0.0, 0.0, sgn.z); }
    return vec4f(n, deepest);
  }
  let o = max(a, vec3f(0.0));
  let l = length(o);
  return vec4f(o / l * sgn, l);
}

// Heat content -> temperature.
fn temperature(kind: u32, h: f32) -> f32 {
  if (kind == LAVA || kind == ROCK) {
    if (h < ROCK_SOFT) { return h / ROCK_CAP; }
    return ROCK_MELTS + max(h - ROCK_LIQUID, 0.0) / ROCK_CAP;
  }
  if (kind >= SAND && kind <= HONEY) { return h / P.materials[kind].heat_cap; }
  if (h < 0.0) { return h / ICE_CAP; }
  if (h < FUSION) { return 0.0; }
  if (h < BOIL_START) { return h - FUSION; }
  if (h < BOIL_END) { return 100.0; }
  return 100.0 + (h - BOIL_END) / STEAM_CAP;
}

// Rest volume in cells. Thermal expansion is in here, and it is what makes
// warm water rise.
fn rest_volume(kind: u32, m: f32, h: f32) -> f32 {
  let k = select(kind, WATER, kind >= STEAM);
  return m / P.materials[k].rho * (1.0 + P.materials[k].expand * temperature(kind, h));
}

// How thick it is at this heat, m^2/s. Lava stiffens a hundredfold on its way
// from liquid to rock, and honey runs like water when it is hot.
fn thickness(kind: u32, h: f32) -> f32 {
  let mat = P.materials[kind];
  if (mat.thick <= 0.0) { return 0.0; }
  if (kind == LAVA) {
    let solid = clamp((ROCK_LIQUID - h) / (ROCK_LIQUID - ROCK_SOFT), 0.0, 1.0);
    return mat.thick * exp(4.6 * solid - mat.thin * max(temperature(kind, h) - ROCK_MELTS, 0.0));
  }
  return mat.thick * exp(-mat.thin * (min(temperature(kind, h), 200.0) - 20.0));
}

// Glow of hot steel: nothing below about 480 C, then red, orange, yellow.
fn glow(t: f32) -> vec3f {
  let k = clamp((t - 480.0) / 600.0, 0.0, 1.4);
  return vec3f(1.0, 0.014 + 0.050 * k * k, 0.0015 + 0.004 * k * k * k) * k * k * 6.5;
}
