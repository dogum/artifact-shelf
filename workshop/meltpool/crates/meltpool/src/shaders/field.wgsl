// From particles to smooth shapes the renderer can follow light through.
//
// The result is a 3D texture with four distances in it, measured in fine cells
// (half a simulation cell): to anything wet or solid, to ice, to sand and to
// jelly. Negative is inside. When there is oil, honey, lava or rock about, a
// second one holds the distances to those.

@group(0) @binding(1) var<storage, read_write> particles: array<Particle>;
@group(0) @binding(3) var<storage, read_write> grid: array<vec4f>;
@group(0) @binding(4) var<storage, read_write> S: Solids;
@group(0) @binding(5) var<storage, read_write> grains: array<Grain, 1024>;
@group(0) @binding(6) var<storage, read_write> bonds: array<Bond>;
@group(0) @binding(13) var<storage, read_write> ink: array<atomic<u32>>;
@group(0) @binding(14) var<storage, read_write> facets: array<Facet>;
@group(0) @binding(15) var<storage, read_write> bricks: array<u32>;
@group(0) @binding(16) var from_tex: texture_3d<f32>;
@group(0) @binding(17) var past_tex: texture_3d<f32>;
@group(0) @binding(18) var smp: sampler;
@group(0) @binding(19) var to_tex: texture_storage_3d<rgba16float, write>;

fn fine() -> vec3u { return P.n * 2u; }
fn slot(block: u32, i: u32) -> u32 { return block * slots() + i; }

// ---- particles to four densities -------------------------------------------

// Two sums share a word: everything and ice, then sand and jelly.
const INK: f32 = 4096.0;
const POT: i32 = 10;
var<workgroup> pot: array<atomic<u32>, 2000>;

@compute @workgroup_size(64)
fn splat(@builtin(workgroup_id) block: vec3u, @builtin(local_invocation_index) me: u32) { splat_kinds(block, me, false); }
@compute @workgroup_size(64)
fn splat_more(@builtin(workgroup_id) block: vec3u, @builtin(local_invocation_index) me: u32) { splat_kinds(block, me, true); }

fn splat_kinds(block: vec3u, me: u32, more: bool) {
  let corner = vec3i(block * 8u);
  if (me == 0u) {
    let b = block_index(block);
    span = vec2u(bin_start(b), bin_start(b + 1u));
  }
  let mine = workgroupUniformLoad(&span);
  if (mine.x >= mine.y) { return; }
  for (var k = mine.x + me; k < mine.y; k += 64u) {
    let p = particles[order[k]];
    let kind = kind_of(p.tag);
    if (kind >= STEAM || (more && kind < OIL)) { continue; }
    let q = p.x * 2.0 / P.h - vec3f(corner) - 0.5;
    let b = vec3i(floor(q - 0.5));
    let f = q - vec3f(b);
    let a = 1.5 - f;
    let m = f - 1.0;
    let c = f - 0.5;
    var w = array<vec3f, 3>(0.5 * a * a, 0.75 - m * m, 0.5 * c * c);
    let v = rest_volume(kind, mass_of(p), p.h) * 8.0 * INK;
    // Which bodies are so close that this might show on their far side?
    var walls = 0u;
    var who = array<u32, 3>(0u, 0u, 0u);
    let home = grid[slot(3u, at(vec3i(clamp(p.x / P.h, vec3f(0.0), vec3f(P.n) - 1.0))))];
    if (home.y - home.z > 0.02) {
      for (var o = 0u; o < P.body_count && walls < 3u; o++) {
        if (S.b[o].shape == 0u) { continue; }
        let r = p.x - S.b[o].pos;
        let far = S.b[o].radius + P.h;
        if (dot(r, r) > far * far) { continue; }
        if (abs(shape_far(S.b[o].shape, S.b[o].dims, unturn(S.b[o].rot, r))) < 1.2 * P.h) { who[walls] = o; walls++; }
      }
    }
    for (var i = 0; i < 27; i++) {
      let o = vec3i(i % 3, (i / 3) % 3, i / 9);
      let n = b + o + 1;
      let at_ = 2u * u32(n.x + POT * (n.y + POT * n.z));
      let x = u32(v * w[o.x].x * w[o.y].y * w[o.z].z + 0.5);
      if (walls > 0u) {
        let there = (vec3f(corner + b + o) + 0.5) * 0.5 * P.h;
        var cut = false;
        for (var k = 0u; k < walls; k++) {
          let s = who[k];
          let half = unturn(S.b[s].rot, mix(p.x, there, 0.5) - S.b[s].pos);
          cut = cut || shape_far(S.b[s].shape, S.b[s].dims, half) < 0.0;
        }
        if (cut) { continue; }
      }
      if (more) {
        atomicAdd(&pot[at_ + ((kind - OIL) >> 1u)], x << (16u * (kind & 1u)));
        continue;
      }
      atomicAdd(&pot[at_], select(x, x | (x << 16u), kind == ICE));
      if (kind == SAND) { atomicAdd(&pot[at_ + 1u], x); }
      if (kind == JELLY) { atomicAdd(&pot[at_ + 1u], x << 16u); }
    }
  }
  workgroupBarrier();
  let hi = vec3i(fine()) - 1;
  for (var k = i32(me); k < POT * POT * POT; k += 64) {
    let c = clamp(corner + vec3i(k % POT, (k / POT) % POT, k / (POT * POT)) - 1, vec3i(0), hi);
    let n = 2u * (u32(c.x) + fine().x * (u32(c.y) + fine().y * u32(c.z)));
    for (var j = 0u; j < 2u; j++) {
      let v = atomicLoad(&pot[2u * u32(k) + j]);
      if (v != 0u) { atomicAdd(&ink[n + j], v); }
    }
  }
}

@compute @workgroup_size(4, 4, 4)
fn lift(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= fine())) { return; }
  let n = 2u * (id.x + fine().x * (id.y + fine().y * id.z));
  let a = atomicExchange(&ink[n], 0u);
  let b = atomicExchange(&ink[n + 1u], 0u);
  let v = vec4f(f32(a & 0xffffu), f32(a >> 16u), f32(b & 0xffffu), f32(b >> 16u)) / INK;
  textureStore(to_tex, id, min(v, vec4f(1.0)));
}

// Eight linear lookups at the corners of a cell average its 27 neighbours.
fn soft(id: vec3u) -> vec4f {
  let size = vec3f(fine());
  let x = (vec3f(id) + 0.5) / size;
  let e = 0.5 / size;
  var s = vec4f(0.0);
  for (var k = 0u; k < 8u; k++) {
    let o = vec3f(vec3u(k & 1u, (k >> 1u) & 1u, k >> 2u)) * 2.0 - 1.0;
    s += textureSampleLevel(from_tex, smp, x + o * e, 0.0);
  }
  return s * 0.125;
}
@compute @workgroup_size(4, 4, 4)
fn blur(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= fine())) { return; }
  textureStore(to_tex, id, soft(id));
}

// ---- densities to distances ------------------------------------------------

// Blurring a flat surface turns it into a smooth ramp of known shape. Undo
// that shape to get the distance back.
fn distance_from(d: vec4f, level: f32) -> vec4f {
  let q = clamp(d / (2.0 * level), vec4f(0.004), vec4f(0.996));
  return clamp(-0.68 * log(q / (1.0 - q)), vec4f(-3.0), vec4f(3.0));
}

// How dense is dense enough to be solid stuff rather than spray? A falling
// stream is thinner than the grid, so no cell of it is ever full. Where nothing
// near is, less will do: ropes and sheets, instead of a drizzle of dots.
fn level_at(c: vec3i, all_: f32) -> f32 {
  if (all_ < 0.02 || all_ > 0.5) { return 0.5; }
  var most = grid[slot(3u, at(c))].w;
  for (var a = 0; a < 6; a++) {
    var q = c;
    q[a / 2] = clamp(q[a / 2] + 1 - 2 * (a % 2), 0, i32(P.n[a / 2]) - 1);
    most = max(most, grid[slot(3u, at(q))].w);
  }
  return mix(select(0.13, 0.40, c.y < 2), 0.5, smoothstep(0.40, 0.80, most));
}

// Distance to a grain's exposed flat sides.
fn grain_distance(g: u32, x: vec3f) -> f32 {
  let q = unturn(grains[g].rot, x - grains[g].anchor);
  var d = -1e3;
  let first = grains[g].first;
  for (var i = first; i < first + grains[g].faces; i++) {
    let f = facets[i];
    if (f.bond != 0xffffffffu && bonds[f.bond].strength > 0.0) { continue; }
    d = max(d, dot(f.n, q) - f.d);
  }
  return d;
}

@compute @workgroup_size(4, 4, 4)
fn shape(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= fine())) { return; }
  let x = (vec3f(id) + 0.5) * 0.5 * P.h;
  let unit = 2.0 / P.h;
  var raw = soft(id);
  if (raw.z > 0.002) {
    // Sand gets a wider blur: a heap has no detail as small as a cell, only
    // grains, and those are painted on.
    let q = (vec3f(id) + 0.5) / vec3f(fine());
    let e = 1.7 / vec3f(fine());
    var s = 0.0;
    for (var k = 0u; k < 8u; k++) {
      let o = vec3f(vec3u(k & 1u, (k >> 1u) & 1u, k >> 2u)) * 2.0 - 1.0;
      s += textureSampleLevel(from_tex, smp, q + o * e, 0.0).z;
    }
    raw.z = 0.35 * raw.z + 0.65 * 0.125 * s;
  }
  let c = clamp(vec3i(x / P.h), vec3i(0), vec3i(P.n) - 1);
  var d = distance_from(raw, level_at(c, raw.x));

  // Ice: exact flat sides while it is fresh, the melted shape after that.
  if (P.grain_count > 1u && raw.y > 0.002) {
    let low = vec3i(floor(x / P.h - 0.5));
    var best = 1e3;
    var seen = 0u;
    for (var k = 0u; k < 8u; k++) {
      let q = clamp(low + vec3i(vec3u(k & 1u, (k >> 1u) & 1u, k >> 2u)), vec3i(0), vec3i(P.n) - 1);
      let g = u32(grid[slot(5u, at(q))].w);
      if (g == 0u || g == seen || grains[g].faces == 0u) { continue; }
      seen = g;
      let gone = 1.0 - clamp(grains[g].mass / max(grains[g].born, 1e-3), 0.0, 1.0);
      let flat_ = grain_distance(g, x) * unit;
      best = min(best, max(flat_, d.y - mix(0.9, 0.15, smoothstep(0.02, 0.3, gone))));
    }
    if (best < 1e2) { d.y = clamp(best, -3.0, 3.0); }
  }

  // Wet and hard things draw together, so no sliver of air is left between.
  var near = 1e3;
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let r = x - S.b[b].pos;
    let far = S.b[b].radius + 2.0 * P.h;
    if (dot(r, r) > far * far) { continue; }
    near = min(near, shape_far(S.b[b].shape, S.b[b].dims, unturn(S.b[b].rot, r)) * unit);
  }
  var wet = d.x;
  if (near < 3.0) {
    let k = 1.6;
    let h = clamp(0.5 + 0.5 * (near - wet) / k, 0.0, 1.0);
    // Inside a body counts as wet only where there is water around.
    let joined = mix(near, wet, h) - k * h * (1.0 - h);
    wet = select(joined, max(joined, min(wet, 0.6)), wet > 2.5);
  }
  if (d.y < 2.9) {
    let k = 1.2;
    let h = clamp(0.5 + 0.5 * (d.y - wet) / k, 0.0, 1.0);
    wet = min(wet, mix(d.y, wet, h) - k * h * (1.0 - h) * step(wet, 1.5));
  }

  // Water moves smoothly from frame to frame; particles sampling it do not.
  // Follow the flow back one frame and average with what was there.
  let v = 0.5 * (grid[at(c)].xyz
    + vec3f(grid[at(c + vec3i(1, 0, 0))].x, grid[at(c + vec3i(0, 1, 0))].y, grid[at(c + vec3i(0, 0, 1))].z));
  let back = textureSampleLevel(past_tex, smp, (x - v * P.frame_dt) / tank(), 0.0);
  let now = vec4f(wet, d.yzw);
  let trust = vec4f(0.72, 0.0, 0.72, 0.6) * (1.0 - smoothstep(vec4f(0.5), vec4f(1.2), abs(back - now)))
            * select(0.0, 1.0, P.frame > 1u);
  textureStore(to_tex, id, mix(now, back, trust));
}

@compute @workgroup_size(4, 4, 4)
fn shape_more(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= fine())) { return; }
  let x = (vec3f(id) + 0.5) * 0.5 * P.h;
  let c = clamp(vec3i(x / P.h), vec3i(0), vec3i(P.n) - 1);
  let raw = soft(id);
  let now = distance_from(raw, level_at(c, raw.x + raw.y + raw.z + raw.w));
  let v = 0.5 * (grid[at(c)].xyz
    + vec3f(grid[at(c + vec3i(1, 0, 0))].x, grid[at(c + vec3i(0, 1, 0))].y, grid[at(c + vec3i(0, 0, 1))].z));
  let back = textureSampleLevel(past_tex, smp, (x - v * P.frame_dt) / tank(), 0.0);
  let trust = vec4f(0.7, 0.7, 0.7, 0.0) * (1.0 - smoothstep(vec4f(0.5), vec4f(1.2), abs(back - now)))
            * select(0.0, 1.0, P.frame > 1u);
  textureStore(to_tex, id, mix(now, back, trust));
}

// ---- where the empty space is ----------------------------------------------

// A brick is four fine cells across. Each stores how many bricks away the
// nearest surface could be, so light can cross clear water in one stride.
fn brick_dims() -> vec3u { return (P.n + 1u) / 2u; }
fn brick_at(b: vec3u) -> u32 { let d = brick_dims(); return b.x + d.x * (b.y + d.y * b.z); }
fn brick_total() -> u32 { let d = brick_dims(); return d.x * d.y * d.z; }

@compute @workgroup_size(4, 4, 4)
fn brick_mark(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= brick_dims())) { return; }
  let lo = vec3i(id * 4u) - 1;
  let hi = vec3i(fine()) - 1;
  var least = vec4f(1e3);
  var most = vec4f(-1e3);
  var least2 = vec4f(1e3);
  var most2 = vec4f(-1e3);
  for (var z = 0; z < 6; z++) {
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 6; x++) {
        let q = clamp(lo + vec3i(x, y, z), vec3i(0), hi);
        let s = textureLoad(from_tex, q, 0);
        least = min(least, s);
        most = max(most, s);
        if (P.syrup == 1u) {
          let r = textureLoad(past_tex, q, 0);
          least2 = min(least2, r);
          most2 = max(most2, r);
        }
      }
    }
  }
  // Any of them could change sign here.
  let edge = any((least < vec4f(0.35)) & (most > vec4f(-0.35)))
          || any((least2 < vec4f(0.35)) & (most2 > vec4f(-0.35)));
  bricks[brick_at(id)] = select(64u, 0u, edge);
}

fn spread_bricks(id: vec3u, a: u32, from_: u32, to_: u32) {
  if (any(id >= brick_dims())) { return; }
  var d = 64u;
  for (var k = -12; k <= 12; k++) {
    var q = vec3i(id);
    q[a] += k;
    if (q[a] < 0 || q[a] >= i32(brick_dims()[a])) { continue; }
    d = min(d, max(bricks[from_ + brick_at(vec3u(q))], u32(abs(k))));
  }
  bricks[to_ + brick_at(id)] = min(d, 13u);
}
@compute @workgroup_size(4, 4, 4)
fn brick_x(@builtin(global_invocation_id) id: vec3u) { spread_bricks(id, 0u, 0u, brick_total()); }
@compute @workgroup_size(4, 4, 4)
fn brick_y(@builtin(global_invocation_id) id: vec3u) { spread_bricks(id, 1u, brick_total(), 0u); }
@compute @workgroup_size(4, 4, 4)
fn brick_z(@builtin(global_invocation_id) id: vec3u) { spread_bricks(id, 2u, 0u, brick_total()); }
