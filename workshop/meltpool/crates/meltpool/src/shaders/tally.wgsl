// Adds up mass and heat by what they are, for live readouts, and reads the
// probes.

@group(0) @binding(1) var<storage, read> particles: array<Particle>;
@group(0) @binding(2) var<storage, read_write> out: array<atomic<i32>, 64>;
@group(0) @binding(3) var<storage, read> grid: array<vec4f>;
@group(0) @binding(4) var<storage, read> sums: array<i32>;

fn put(slot: u32, x: f32) { atomicAdd(&out[slot], i32(round(x))); }

@compute @workgroup_size(64)
fn tally(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= P.count) { return; }
  let p = particles[id.x];
  // A tank holds at most about a million cells; keep the sums inside 32 bits.
  let scale = 512.0;
  let kind = kind_of(p.tag);
  if (kind == GONE) { atomicAdd(&out[GONE], 1); return; }
  let m = mass_of(p);
  put(kind, m * scale);
  // How many move faster than each of a few speeds. The next frames take as
  // many steps as the bulk of it all needs.
  if (kind != STEAM) {
    let v = length(p.v);
    let marks = array<f32, 6>(1.0, 1.5, 2.2, 3.0, 4.0, 5.0);
    for (var k = 0u; k < 6u; k++) { if (v > marks[k]) { atomicAdd(&out[10u + k], 1); } }
  }
  let e = m * 16.0;
  if (kind == LAVA || kind == ROCK) { put(21u, m * 2.0 * p.h); return; }
  if (kind >= SAND && kind <= HONEY) { put(20u, e * p.h); return; }
  put(16u, e * clamp(p.h - FUSION, 0.0, BOIL_START - FUSION));  // warming water
  put(17u, e * clamp(p.h, 0.0, FUSION));                       // melting ice
  put(18u, e * min(p.h, 0.0));                                 // warming ice
  put(19u, m * 2.0 * max(p.h - BOIL_START, 0.0));              // making steam: big, so coarser
}

// What a probe feels: temperature, pressure, speed and how deep it is.
@compute @workgroup_size(1)
fn read_probes() {
  atomicStore(&out[22], sums[P.snaps_at]);
  let s = slots();
  for (var k = 0u; k < 4u; k++) {
    let at_ = P.probes[k];
    if (at_.w <= 0.0) { continue; }
    let c = vec3i(clamp(at_.xyz / P.h, vec3f(0.0), vec3f(P.n) - 1.0));
    let i = at(c);
    let cell = grid[3u * s + i];
    let wet = cell.w > 0.4;
    let v = 0.5 * (grid[i].xyz + vec3f(grid[at(c + vec3i(1, 0, 0))].x, grid[at(c + vec3i(0, 1, 0))].y, grid[at(c + vec3i(0, 0, 1))].z));
    let wind = grid[6u * s + i].xyz;
    let warm = select(P.air_temp + 100.0 * grid[7u * s + i].z, grid[10u * s + i].x, wet);
    var top = 0;
    for (var y = 0; y < i32(P.n.y); y++) { if (grid[3u * s + at(vec3i(c.x, y, c.z))].w > 0.5) { top = y + 1; } }
    let j = 32u + 4u * k;
    atomicStore(&out[j], bitcast<i32>(warm));
    atomicStore(&out[j + 1u], bitcast<i32>(select(0.0, grid[4u * s + i].w * P.h / P.dt, wet)));   // kPa
    atomicStore(&out[j + 2u], bitcast<i32>(length(select(wind, v, wet))));
    atomicStore(&out[j + 3u], bitcast<i32>(f32(top) * P.h));
  }
}
