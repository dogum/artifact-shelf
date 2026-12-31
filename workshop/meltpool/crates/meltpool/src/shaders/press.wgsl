// The one pressure that holds everything apart.
//
// Finds the pressure that stops volume from piling up anywhere, given how
// easily each face moves (light things move easily, steel barely). Water,
// ice, sand, jelly and bodies all enter the same equation, so any of them can
// hold up or push away any other. Solved by multigrid: sweeps on the full
// grid fix the fine detail, sweeps on ever coarser copies fix the rest.

struct Level {
  n: vec3u, start: u32,        // cells, and where this level's slots begin
  up: vec3u, up_start: u32,    // the next finer level
  odd: u32, clamp_: u32,       // which half to sweep; hold pressure above zero
  size: f32, pad: u32,         // cells of the full grid along one side
}
@group(0) @binding(1) var<uniform> L: Level;
@group(0) @binding(3) var<storage, read_write> grid: array<vec4f>;
@group(0) @binding(4) var<storage, read_write> links: array<vec4f>;  // low-face conductances, diagonal
@group(0) @binding(5) var<storage, read_write> rhs: array<f32>;
@group(0) @binding(6) var<storage, read_write> x: array<f32>;
// Total conductance to open air on the full grid, and how much of the cell is
// in the equation.
@group(0) @binding(7) var<storage, read_write> open: array<vec2f>;

const FLOW: u32 = 0u;
const BLEND: u32 = 1u;
const GIVE: u32 = 2u;
const CELL: u32 = 3u;
const PUSH: u32 = 4u;
const WIND: u32 = 6u;
const MIST: u32 = 7u;
const WIND2: u32 = 8u;
const MIST2: u32 = 9u;
fn slot(block: u32, i: u32) -> u32 { return block * slots() + i; }

fn spot(n: vec3u, start: u32, c: vec3i) -> u32 {
  let m = vec3i(n) + 2;
  return start + u32(c.x + 1 + m.x * (c.y + 1 + m.y * (c.z + 1)));
}
fn here(c: vec3i) -> u32 { return spot(L.n, L.start, c); }
fn fine(c: vec3i) -> u32 { return spot(L.up, L.up_start, c); }

// Conductance of the low face of c along axis a, on the full grid, and how
// much of that leads to open air.
fn link(c: vec3i, a: u32) -> vec2f {
  if (c[a] <= 0 || c[a] >= i32(P.n[a])) { return vec2f(0.0); }
  var o = vec3i(0);
  o[a] = 1;
  let f0 = grid[slot(CELL, at(c))].w;
  let f1 = grid[slot(CELL, at(c - o))].w;
  let b = grid[slot(GIVE, at(c))][a];
  if (f0 > 0.5 && f1 > 0.5) { return vec2f(b, 0.0); }
  if (f0 > 0.5 || f1 > 0.5) { return vec2f(b); }
  return vec2f(0.0);
}

@compute @workgroup_size(4, 4, 4)
fn set_up(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let i = here(c);
  let lx = link(c, 0u);
  let ly = link(c, 1u);
  let lz = link(c, 2u);
  let low = vec3f(lx.x, ly.x, lz.x);
  let fill = grid[slot(CELL, at(c))].w;
  if (any(id >= P.n) || fill <= 0.5) {
    links[i] = vec4f(low, 0.0);
    open[i] = vec2f(0.0);
    rhs[i] = 0.0;
    x[i] = 0.0;
    return;
  }
  let all = lx + ly + lz + link(c + vec3i(1, 0, 0), 0u) + link(c + vec3i(0, 1, 0), 1u) + link(c + vec3i(0, 0, 1), 2u);
  links[i] = vec4f(low, all.x);
  open[i] = vec2f(all.y, 1.0);
  x[i] = grid[slot(PUSH, at(c))].w;   // start from the last answer
  let j = slot(BLEND, at(c));
  let out = grid[slot(BLEND, at(c + vec3i(1, 0, 0)))].x - grid[j].x
          + grid[slot(BLEND, at(c + vec3i(0, 1, 0)))].y - grid[j].y
          + grid[slot(BLEND, at(c + vec3i(0, 0, 1)))].z - grid[j].z;
  // Lean against crowding, so that volume holds over minutes and not just
  // over one step. Judged over a small neighbourhood, because single cells
  // always look a little uneven where two materials meet.
  var near = 0.0;
  for (var k = 0u; k < 27u; k++) {
    let o = vec3i(vec3u(k % 3u, (k / 3u) % 3u, k / 9u)) - 1;
    let w = vec3f(2.0) - abs(vec3f(o));
    near += w.x * w.y * w.z * grid[slot(CELL, at(clamp(c + o, vec3i(0), vec3i(P.n) - 1)))].w / 64.0;
  }
  var extra = max(near - 1.02, 0.0);
  if (near < 1.0 && c.y + 1 < i32(P.n.y)) {
    // A gap with water on top of it is a gap that closes. Without this, a
    // splash would leave the pool frothy and swollen for good. But a gap that
    // opens under something solid on the floor is where it is coming off, and
    // water has yet to seep in. Closing that would hold it down.
    let mine = grid[slot(CELL, at(c))];
    let above = grid[slot(CELL, at(c + vec3i(0, 1, 0)))].w;
    let stuck = select(0.0, smoothstep(0.3, 0.6, (mine.y + mine.z) / fill), c.y == 0);
    extra = min(max(fill, near) - 0.99, 0.0) * smoothstep(0.4, 0.8, above) * (1.0 - stuck);
  }
  rhs[i] = -out + clamp(extra, -0.4, 0.5) * P.drift * P.h / P.dt;
}

// A coarse cell joins its neighbours through all the fine faces between them.
// Halving makes up for the coarse centres being twice as far apart. The way
// out to open air is as long as the cell is full, so a thin layer of water in
// a big cell still feels the air right next to it.
@compute @workgroup_size(4, 4, 4)
fn coarsen(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > L.n)) { return; }
  let c = vec3i(id);
  let i = here(c);
  let f = 2 * c;
  let low = links_to(f);
  if (any(id >= L.n)) {
    links[i] = vec4f(low, 0.0);
    open[i] = vec2f(0.0);
    return;
  }
  var air = vec2f(0.0);
  for (var k = 0; k < 8; k++) { air += open[fine(f + vec3i(k & 1, (k >> 1) & 1, k >> 2))]; }
  air.y *= 0.125;
  open[i] = air;
  if (air.y <= 0.0) { links[i] = vec4f(low, 0.0); return; }
  let hx = links_to(f + vec3i(2, 0, 0)).x;
  let hy = links_to(f + vec3i(0, 2, 0)).y;
  let hz = links_to(f + vec3i(0, 0, 2)).z;
  let deep = max(air.y * L.size, 1.0);
  links[i] = vec4f(low, low.x + low.y + low.z + hx + hy + hz + air.x / deep);
}
fn links_to(f: vec3i) -> vec3f {
  var low = vec3f(0.0);
  for (var k = 0; k < 4; k++) {
    let p = k & 1;
    let q = k >> 1;
    low += vec3f(joint(f + vec3i(0, p, q), 0u), joint(f + vec3i(p, 0, q), 1u), joint(f + vec3i(p, q, 0), 2u));
  }
  return 0.5 * low;
}
// A fine link counts only when both of its cells are in the equation.
fn joint(c: vec3i, a: u32) -> f32 {
  var o = vec3i(0);
  o[a] = 1;
  if (any(c > vec3i(L.up))) { return 0.0; }
  if (links[fine(c)].w <= 0.0 || links[fine(c - o)].w <= 0.0) { return 0.0; }
  return links[fine(c)][a];
}

fn around(c: vec3i) -> f32 {
  let l = links[here(c)];
  let ex = here(c + vec3i(1, 0, 0));
  let ey = here(c + vec3i(0, 1, 0));
  let ez = here(c + vec3i(0, 0, 1));
  return l.x * x[here(c - vec3i(1, 0, 0))] + l.y * x[here(c - vec3i(0, 1, 0))] + l.z * x[here(c - vec3i(0, 0, 1))]
       + links[ex].x * x[ex] + links[ey].y * x[ey] + links[ez].z * x[ez];
}

// Half the cells at a time, like a chessboard.
@compute @workgroup_size(4, 4, 4)
fn sweep(@builtin(global_invocation_id) id: vec3u) {
  var c = vec3i(id);
  c.x = 2 * c.x + ((c.y + c.z + i32(L.odd)) & 1);
  if (any(c >= vec3i(L.n))) { return; }
  let i = here(c);
  let d = links[i].w;
  if (d <= 0.0) { return; }
  let v = (rhs[i] + around(c)) / d;
  // Pressure can push but never pull: things are free to come apart.
  x[i] = select(v, max(v, 0.0), L.clamp_ == 1u);
}

// What the finer level has not explained yet becomes this level's problem.
@compute @workgroup_size(4, 4, 4)
fn restrict_(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= L.n)) { return; }
  let c = vec3i(id);
  let i = here(c);
  x[i] = 0.0;
  var sum = 0.0;
  for (var k = 0; k < 8; k++) {
    let q = 2 * c + vec3i(k & 1, (k >> 1) & 1, k >> 2);
    let j = fine(q);
    let l = links[j];
    if (l.w <= 0.0) { continue; }
    let ex = fine(q + vec3i(1, 0, 0));
    let ey = fine(q + vec3i(0, 1, 0));
    let ez = fine(q + vec3i(0, 0, 1));
    let near = l.x * x[fine(q - vec3i(1, 0, 0))] + l.y * x[fine(q - vec3i(0, 1, 0))] + l.z * x[fine(q - vec3i(0, 0, 1))]
             + links[ex].x * x[ex] + links[ey].y * x[ey] + links[ez].z * x[ez];
    let left = rhs[j] + near - l.w * x[j];
    // Resting contact: a cell held at zero that wants to pull is satisfied.
    if (x[j] <= 0.0 && left < 0.0 && L.clamp_ == 1u) { continue; }
    sum += left;
  }
  rhs[i] = sum;
}

@compute @workgroup_size(4, 4, 4)
fn prolong(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= L.up)) { return; }
  let c = vec3i(id);
  let j = fine(c);
  if (links[j].w <= 0.0) { return; }
  // Blend the eight nearest coarse values. Beyond a wall counts as the cell
  // beside it; open air counts as zero.
  let base = c / 2;
  let side = (c & vec3i(1)) * 2 - 1;
  var add = 0.0;
  for (var k = 0u; k < 8u; k++) {
    let o = vec3i(i32(k & 1u), i32((k >> 1u) & 1u), i32(k >> 2u));
    let q = clamp(base + o * side, vec3i(0), vec3i(L.n) - 1);
    let w = select(vec3f(0.75), vec3f(0.25), o == vec3i(1));
    add += w.x * w.y * w.z * x[here(q)];
  }
  let v = x[j] + add;
  x[j] = select(v, max(v, 0.0), L.clamp_ == 1u);
}

@compute @workgroup_size(4, 4, 4)
fn publish(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  grid[slot(PUSH, at(c))].w = x[here(c)];
}

// ---- the same solver for the air above -------------------------------------

fn airy(c: vec3i) -> bool { return grid[slot(CELL, at(c))].w <= 0.5; }
fn wind_face(c: vec3i, a: u32) -> f32 {
  var o = vec3i(0);
  o[a] = 1;
  if (c[a] <= 0) { return 0.0; }
  if (c[a] >= i32(P.n[a])) { return select(0.0, grid[slot(WIND2, at(c - o))][a], a == 1u); }
  let u = grid[slot(WIND2, at(c))][a];
  let v = grid[slot(WIND2, at(c - o))][a];
  let here_ = airy(c);
  let there = airy(c - o);
  if (here_ && !there) { return v; }
  if (there && !here_) { return u; }
  return 0.5 * (u + v);
}
// The tank is open at the top; everything else is a wall.
fn air_link(c: vec3i, a: u32) -> vec2f {
  if (c[a] <= 0) { return vec2f(0.0); }
  if (c[a] >= i32(P.n[a])) { return select(vec2f(0.0), vec2f(2.0), a == 1u); }
  var o = vec3i(0);
  o[a] = 1;
  return select(vec2f(0.0), vec2f(1.0, 0.0), airy(c) && airy(c - o));
}

@compute @workgroup_size(4, 4, 4)
fn air_set_up(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let i = here(c);
  x[i] = 0.0;
  rhs[i] = 0.0;
  open[i] = vec2f(0.0);
  links[i] = vec4f(0.0);
  if (any(id >= P.n) || !airy(c)) { return; }
  let lx = air_link(c, 0u);
  let ly = air_link(c, 1u);
  let lz = air_link(c, 2u);
  let all = lx + ly + lz + air_link(c + vec3i(1, 0, 0), 0u) + air_link(c + vec3i(0, 1, 0), 1u) + air_link(c + vec3i(0, 0, 1), 2u);
  links[i] = vec4f(lx.x, ly.x, lz.x, all.x);
  open[i] = vec2f(all.y, 1.0);
  rhs[i] = -(wind_face(c + vec3i(1, 0, 0), 0u) - wind_face(c, 0u)
    + wind_face(c + vec3i(0, 1, 0), 1u) - wind_face(c, 1u)
    + wind_face(c + vec3i(0, 0, 1), 2u) - wind_face(c, 2u));
}

@compute @workgroup_size(4, 4, 4)
fn air_settle(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  var v = grid[slot(WIND2, i)].xyz;
  if (airy(c)) {
    let q = x[here(c)];
    for (var a = 0u; a < 3u; a++) {
      var o = vec3i(0);
      o[a] = 1;
      let up = air_link(c + o, a);
      let dn = air_link(c, a);
      let hi = select(q, select(x[here(c + o)], 0.0, up.y > 0.0), up.x > 0.0);
      let lo = select(q, x[here(c - o)], dn.x > 0.0);
      v[a] -= 0.5 * (hi - lo);
    }
  }
  grid[slot(WIND, i)] = vec4f(v, grid[slot(WIND2, i)].w);
  grid[slot(MIST, i)] = grid[slot(MIST2, i)];
}
