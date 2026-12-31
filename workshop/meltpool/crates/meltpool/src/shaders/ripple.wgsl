// Ripples finer than the simulation can hold, on a flat sheet laid over the
// water. Splashes, falling drops and bobbing things stir it; it only bends
// light, and never pushes anything.
@group(0) @binding(3) var<storage, read> grid: array<vec4f>;
@group(0) @binding(4) var smp: sampler;
@group(0) @binding(20) var<storage, read_write> crest: array<vec4f>;
@group(0) @binding(21) var<storage, read_write> taps: array<atomic<i32>>;
@group(0) @binding(22) var was: texture_2d<f32>;
@group(0) @binding(23) var now: texture_storage_2d<rgba16float, write>;

const SHEET: vec2u = vec2u(512u, 288u);

// Top of the water in every column, how fast it rises, and what covers it.
@compute @workgroup_size(8, 8)
fn crests(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= P.n.x || id.y >= P.n.z) { return; }
  var out = vec4f(0.0, 0.0, 0.0, 0.0);
  for (var y = i32(P.n.y) - 1; y >= 0; y--) {
    let c = vec3i(i32(id.x), y, i32(id.y));
    let cell = grid[3u * slots() + at(c)];
    if (cell.w > 0.5) {
      let v = 0.5 * (grid[at(c)].y + grid[at(c + vec3i(0, 1, 0))].y);
      out = vec4f(f32(y) + 1.0, v, cell.y / cell.w, 1.0);
      break;
    }
  }
  crest[id.x + P.n.x * id.y] = out;
}
fn crest_at(q: vec2f) -> vec4f {
  let x = clamp(q - 0.5, vec2f(0.0), vec2f(P.n.xz) - 1.0);
  let b = vec2u(x);
  let f = x - floor(x);
  let c = min(b + 1u, P.n.xz - 1u);
  let w = P.n.x;
  return mix(mix(crest[b.x + w * b.y], crest[c.x + w * b.y], f.x), mix(crest[b.x + w * c.y], crest[c.x + w * c.y], f.x), f.y);
}

fn step_(id: vec2u, last: bool) {
  let c = vec2i(id);
  let hi = vec2i(SHEET) - 1;
  let m = textureLoad(was, c, 0);
  let e = textureLoad(was, vec2i(min(c.x + 1, hi.x), c.y), 0).x;
  let w = textureLoad(was, vec2i(max(c.x - 1, 0), c.y), 0).x;
  let n = textureLoad(was, vec2i(c.x, max(c.y - 1, 0)), 0).x;
  let s = textureLoad(was, vec2i(c.x, min(c.y + 1, hi.y)), 0).x;
  let q = (vec2f(id) + 0.5) / vec2f(SHEET) * vec2f(P.n.xz);
  let dt = P.frame_dt * 0.5;
  let top = crest_at(q);
  var v = m.y;
  var h = m.x;
  // 0.4 m/s across a sheet with 7 mm between points
  let dx = tank().x / f32(SHEET.x);
  let k = 0.40 * dt / dx;
  v += min(k * k, 0.45) / dt * (e + w + n + s - 4.0 * h);
  if (!last) {
    let r = 1.6;
    let round_ = 0.25 * (crest_at(q + vec2f(r, 0.0)).y + crest_at(q - vec2f(r, 0.0)).y + crest_at(q + vec2f(0.0, r)).y + crest_at(q - vec2f(0.0, r)).y);
    v += clamp(top.y - round_, -1.0, 1.0) * dt * 7.0;
    v += f32(atomicExchange(&taps[id.x + SHEET.x * id.y], 0)) / 4096.0;
  }
  v *= exp(-dt * mix(1.6, 25.0, top.z));
  h = (h + v * dt) * exp(-dt * 0.8);
  h = clamp(h, -0.02, 0.02);
  textureStore(now, id, vec4f(h, clamp(v, -1.0, 1.0), (e - w) / (2.0 * dx), (s - n) / (2.0 * dx)));
}
@compute @workgroup_size(8, 8)
fn ripple_a(@builtin(global_invocation_id) id: vec3u) { if (all(id.xy < SHEET)) { step_(id.xy, false); } }
@compute @workgroup_size(8, 8)
fn ripple_b(@builtin(global_invocation_id) id: vec3u) { if (all(id.xy < SHEET)) { step_(id.xy, true); } }
