// Particles in order.
//
// The tank is cut into blocks of 4x4x4 cells, and before every step the
// particles are listed block by block. One workgroup then takes one block:
// it adds its particles up in its own fast memory and only the totals go out
// to the shared grid. That is what makes a million particles affordable.

@group(0) @binding(9) var<storage, read_write> bins: array<atomic<u32>>;   // per block: start in its row, fill mark; then row starts
@group(0) @binding(10) var<storage, read_write> order: array<u32>;

const ROW: u32 = 256u;
fn block_dims() -> vec3u { return (P.n + 3u) / 4u; }
// One more than there are: the last holds the free places in the list.
fn block_total() -> u32 { let b = block_dims(); return b.x * b.y * b.z + 1u; }
fn block_index(b: vec3u) -> u32 { let d = block_dims(); return b.x + d.x * (b.y + d.y * b.z); }
fn block_of(x: vec3f) -> u32 {
  return block_index(vec3u(clamp(x / P.h, vec3f(0.0), vec3f(P.n) - 1.0)) / 4u);
}

fn bin_start(b: u32) -> u32 {
  let n = block_total();
  if (b >= n) { return P.count; }
  return atomicLoad(&bins[b]) + atomicLoad(&bins[2u * n + b / ROW]);
}
// A block's own patch of grid: its 4 cells and the faces around them, from
// one before to one after.
const SIDE: u32 = 7u;
const PATCH: u32 = 343u;
var<workgroup> span: vec2u;
fn patch_at(c: vec3i) -> u32 { return u32(c.x + 1 + 7 * (c.y + 1 + 7 * (c.z + 1))); }
fn patch_cell(i: u32) -> vec3i {
  return vec3i(i32(i % SIDE), i32((i / SIDE) % SIDE), i32(i / (SIDE * SIDE))) - 1;
}
