// Everything the simulation passes share: one set of bindings.

@group(0) @binding(1) var<storage, read_write> particles: array<Particle>;
@group(0) @binding(4) var<storage, read_write> S: Solids;
@group(0) @binding(5) var<storage, read_write> grains: array<Grain, 1024>;
@group(0) @binding(6) var<storage, read_write> bonds: array<Bond>;
@group(0) @binding(7) var<storage, read_write> sums: array<atomic<i32>>;
@group(0) @binding(8) var<storage, read_write> ice_list: array<atomic<u32>>;  // 0-2 dispatch size, 3 count, then ids

// Integer sums, by owner.
const BODY_SLOTS: u32 = 16u;
const GRAIN_AT: u32 = MAX_BODIES * BODY_SLOTS;
const GRAIN_SLOTS: u32 = 20u;
const CUT: u32 = 18u;           // the slot of a grain that says the knife went through
const PIECE_AT: u32 = GRAIN_AT + MAX_GRAINS * GRAIN_SLOTS;
const PIECE_SLOTS: u32 = 32u;
const LABEL_AT: u32 = PIECE_AT + MAX_GRAINS * PIECE_SLOTS;
const SNAPS_AT: u32 = LABEL_AT + MAX_GRAINS;   // how many bonds have ever broken
// Unburnt vapour before and after the air moved it, and what to multiply by to
// make up the difference.
const VAPOUR_AT: u32 = SNAPS_AT + 1u;

// Fixed-point sums. Per slot: flow (all that is not rigid) momentum and mass on
// the low x, y, z faces, then volume, mass and thickness at the centre.
const FLOW_SUMS: u32 = 9u;
// After those, for ice and rock: volume and volume * velocity on each face, volume at
// the centre, and the highest grain number seen.
const ICE_SUMS: u32 = 8u;
@group(0) @binding(2) var<storage, read_write> acc: array<atomic<i32>>;

// Float fields, one block of slots() each.
@group(0) @binding(3) var<storage, read_write> grid: array<vec4f>;
const FLOW: u32 = 0u;   // flow velocity on low faces; flow density
const BLEND: u32 = 1u;  // velocity of flow and solids together
const GIVE: u32 = 2u;   // how easily pressure moves each face
const CELL: u32 = 3u;   // flow volume, solid volume, ice volume, total
const PUSH: u32 = 4u;   // pressure difference across each low face; pressure
const SOLID: u32 = 5u;  // share of each low face that is solid; grain number
const WIND: u32 = 6u;   // air velocity at centres
const MIST: u32 = 7u;   // steam, foam, warmth of the steam
const WIND2: u32 = 8u;  // the same two, half way through a step
const MIST2: u32 = 9u;
// Between the gas passes those two are free, and the thick liquids use them.
const SLOW: u32 = 8u;
const SLOW2: u32 = 9u;
const WARM: u32 = 10u;  // temperature of whatever fills the cell

fn slot(block: u32, i: u32) -> u32 { return block * slots() + i; }

fn take(i: u32) -> f32 { return f32(atomicExchange(&acc[i], 0)) / FP; }

// Where the low faces of an axis sit inside their cell, in cells.
fn face_offset(a: u32) -> vec3f {
  return vec3f(select(0.5, 0.0, a == 0u), select(0.5, 0.0, a == 1u), select(0.5, 0.0, a == 2u));
}
// Things beside a wall see their own reflection in it.
fn fold(c: vec3i, a: u32) -> vec3i {
  var hi = vec3i(P.n) - 1;
  if (a < 3u) { hi[a] += 1; }
  return clamp(c, vec3i(0), hi);
}
