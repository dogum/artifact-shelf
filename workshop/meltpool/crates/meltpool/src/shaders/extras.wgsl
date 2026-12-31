// Things that are mixed into the air and water: steam, foam, smoke, flames, how
// warm everything is, and which grain of ice is where. Also the light that
// lava and flames throw on their surroundings.
@group(0) @binding(3) var<storage, read> grid: array<vec4f>;
@group(0) @binding(4) var<storage, read_write> embers: array<atomic<u32>>;
@group(0) @binding(19) var to_tex: texture_storage_3d<rgba16float, write>;
@group(0) @binding(20) var to_airs: texture_storage_3d<rgba16float, write>;
@group(0) @binding(21) var to_shine: texture_storage_3d<rgba16float, write>;

fn lump_dims() -> vec3u { return (P.n + 7u) / 8u; }
fn lump(c: vec3u) -> u32 { let d = lump_dims(); return 4u * (c.x + d.x * (c.y + d.y * c.z)); }
const EMBER: f32 = 256.0;

@compute @workgroup_size(4, 4, 4)
fn extras(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let mist = grid[7u * slots() + i];
  let wind = grid[6u * slots() + i];
  let cell = grid[3u * slots() + i];
  let warm = grid[10u * slots() + i].x;
  textureStore(to_tex, id, vec4f(mist.xyz, grid[5u * slots() + i].w));
  textureStore(to_airs, id, vec4f(select(0.0, warm * 1e-3, cell.w > 0.02), mist.w, wind.w, mist.z));

  // What shines: hot stuff where something cooler can see it, and flames.
  var e = vec3f(0.0);
  if (warm > 520.0 && cell.w > 0.3) {
    var seen = 0.0;
    for (var k = 0; k < 6; k++) {
      var q = c;
      q[k / 2] += (k % 2) * 2 - 1;
      if (any(q < vec3i(0)) || any(q >= vec3i(P.n))) { continue; }
      let j = at(q);
      if (grid[3u * slots() + j].w < 0.4 || grid[10u * slots() + j].x < 480.0) { seen += 1.0; }
    }
    e += glow(warm - 120.0) * min(seen, 3.0) * P.h * P.h;
  }
  if (wind.w > 0.003) { e += vec3f(1.0, 0.42, 0.10) * min(wind.w, 1.5) * 105.0 * P.h * P.h * P.h; }
  if (e.x > 0.0) {
    let j = lump(id / 8u);
    for (var k = 0u; k < 3u; k++) { atomicAdd(&embers[j + k], u32(e[k] * EMBER * 256.0)); }
  }
}

@compute @workgroup_size(4, 4, 4)
fn shine(@builtin(global_invocation_id) id: vec3u) {
  let d = lump_dims();
  if (any(id >= d)) { return; }
  let side = 8.0 * P.h;
  var l = vec3f(0.0);
  for (var z = 0u; z < d.z; z++) {
    for (var y = 0u; y < d.y; y++) {
      for (var x = 0u; x < d.x; x++) {
        let j = lump(vec3u(x, y, z));
        let r = atomicLoad(&embers[j]);
        if (r == 0u) { continue; }
        let e = vec3f(f32(r), f32(atomicLoad(&embers[j + 1u])), f32(atomicLoad(&embers[j + 2u]))) / (EMBER * 256.0);
        let o = (vec3f(vec3u(x, y, z)) - vec3f(id)) * side;
        l += e / (dot(o, o) + 0.8 * side * side);
      }
    }
  }
  textureStore(to_shine, id, vec4f(l * 0.13, 1.0));
}
@compute @workgroup_size(64)
fn shine_clear(@builtin(global_invocation_id) id: vec3u) {
  if (id.x < arrayLength(&embers)) { atomicStore(&embers[id.x], 0u); }
}
