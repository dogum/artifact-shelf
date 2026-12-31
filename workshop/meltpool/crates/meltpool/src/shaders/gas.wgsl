// Air, steam and foam, once per frame.
//
// Hot air and steam rise and drag the rest along; the air is kept from piling
// up by the same pressure solver as the water. Vapour from hot wood and oil
// burns as it mixes with the air, and what is left is smoke. Foam rides on the
// water and fades.
//
// MIST holds steam, foam, how much warmer than the room the air is in hundreds
// of degrees, and smoke. WIND.w holds unburnt vapour, as the hundreds of
// degrees it has in it.

fn mixed(block: u32, q: vec3f) -> vec4f {
  let x = clamp(q - 0.5, vec3f(0.0), vec3f(P.n) - 1.0);
  let b = vec3i(floor(x));
  let f = x - floor(x);
  let hi = vec3i(P.n) - 1;
  let c = min(b + 1, hi);
  let k = slot(block, 0u);
  let a0 = mix(grid[k + at(b)], grid[k + at(vec3i(c.x, b.y, b.z))], f.x);
  let a1 = mix(grid[k + at(vec3i(b.x, c.y, b.z))], grid[k + at(vec3i(c.x, c.y, b.z))], f.x);
  let a2 = mix(grid[k + at(vec3i(b.x, b.y, c.z))], grid[k + at(vec3i(c.x, b.y, c.z))], f.x);
  let a3 = mix(grid[k + at(vec3i(b.x, c.y, c.z))], grid[k + at(c)], f.x);
  return mix(mix(a0, a1, f.y), mix(a2, a3, f.y), f.z);
}
// The same, going only by cells of air. What is next to a wall must not be
// thinned out by the nothing inside the wall.
fn mixed_air(block: u32, q: vec3f, mine: vec4f) -> vec4f {
  let x = clamp(q - 0.5, vec3f(0.0), vec3f(P.n) - 1.0);
  let b = vec3i(floor(x));
  let f = x - floor(x);
  let hi = vec3i(P.n) - 1;
  var sum = vec4f(0.0);
  var all_ = 0.0;
  for (var k = 0u; k < 8u; k++) {
    let o = vec3u(k & 1u, (k >> 1u) & 1u, k >> 2u);
    let i = at(min(b + vec3i(o), hi));
    let w = mix(1.0 - f, f, vec3f(o));
    let s = w.x * w.y * w.z * step(grid[slot(CELL, i)].w, 0.5);
    sum += s * grid[slot(block, i)];
    all_ += s;
  }
  return select(mine, sum / max(all_, 1e-6), all_ > 0.02);
}
fn hash(p: vec3f) -> vec3f {
  let q = vec3f(dot(p, vec3f(127.1, 311.7, 74.7)), dot(p, vec3f(269.5, 183.3, 246.1)), dot(p, vec3f(113.5, 271.9, 124.6)));
  return fract(sin(q) * 43758.5453) * 2.0 - 1.0;
}
// Smooth random push that changes with time.
fn gust(x: vec3f) -> vec3f {
  let i = floor(x);
  let f = fract(x);
  let u = f * f * (3.0 - 2.0 * f);
  var s = vec3f(0.0);
  for (var k = 0u; k < 8u; k++) {
    let o = vec3f(vec3u(k & 1u, (k >> 1u) & 1u, k >> 2u));
    let w = mix(1.0 - u, u, o);
    s += w.x * w.y * w.z * hash(i + o);
  }
  return s;
}

fn chance(n: u32) -> f32 {
  var x = (n * 0x9E3779B9u) ^ (P.frame * 0x85EBCA6Bu);
  x ^= x >> 15u;
  x *= 0xC2B2AE35u;
  x ^= x >> 13u;
  return f32(x & 0xffffffu) / 16777216.0;
}
// Steam bubbles and puffs mark the cell they are in. Hot oil at the surface
// gives off vapour, and is used up.
@compute @workgroup_size(64)
fn puffs(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= P.count) { return; }
  let p = particles[id.x];
  let kind = kind_of(p.tag);
  if (kind != STEAM && (kind != OIL || P.burns == 0u)) { return; }
  let c = vec3i(clamp(p.x / P.h, vec3f(0.0), vec3f(P.n) - 1.0));
  if (kind == STEAM) {
    atomicAdd(&acc[FLOW_SUMS * at(c)], i32(mass_of(p) * FP));
    return;
  }
  // The first cell of air above, if it is right there.
  var up = c;
  if (grid[slot(CELL, at(up))].w > 0.5) { up.y += 1; }
  if (up.y >= i32(P.n.y) || grid[slot(CELL, at(up))].w > 0.5) { return; }
  let i = at(up);
  let gas = P.air_temp + 100.0 * grid[slot(MIST, i)].z;
  let t = temperature(OIL, p.h);
  let ready = smoothstep(200.0, 260.0, t) * max(smoothstep(250.0, 400.0, gas), smoothstep(350.0, 380.0, t));
  let fill = max(grid[slot(CELL, at(c))].x, 0.05);
  // Burning oil is heated by its own flames, soaks up what it can, and gives
  // off 0.04 kg a second from each square metre.
  let rate = 0.04 * ready;
  let share = rest_volume(OIL, mass_of(p), p.h) / fill;
  let each = rate * share * P.h * P.h;
  atomicAdd(&acc[FLOW_SUMS * i + 1u], i32(each * 38.0e6 * P.frame_dt / (1206.0 * P.h * P.h * P.h) * 0.01 * FP));
  atomicAdd(&acc[FLOW_SUMS * i + 3u], i32(each * P.frame_dt / (P.h * P.h * P.h) * 0.5 * FP));
  let mine = mass_of(p) * 1000.0 * P.h * P.h * P.h;
  if (chance(id.x) < each * P.heat_dt / mine) { particles[id.x].tag = now_is(p.tag, GONE); }
}

@compute @workgroup_size(4, 4, 4)
fn carry(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let puff = f32(atomicLoad(&acc[FLOW_SUMS * i])) / FP;
  let vapour = f32(atomicLoad(&acc[FLOW_SUMS * i + 1u])) / FP;
  let warmed = f32(atomicLoad(&acc[FLOW_SUMS * i + 2u])) / FP;
  let smoked = f32(atomicLoad(&acc[FLOW_SUMS * i + 3u])) / FP;
  let cell = grid[slot(CELL, i)];
  let x = vec3f(c) + 0.5;
  let dt = P.frame_dt;
  // Bubbles bursting just below give their steam to the air here.
  var burst = 0.0;
  if (c.y > 0 && cell.w <= 0.5) {
    let under = at(c - vec3i(0, 1, 0));
    if (grid[slot(CELL, under)].w > 0.5) { burst = f32(atomicLoad(&acc[FLOW_SUMS * under])) / FP; }
  }
  let water = 0.5 * (grid[i].xyz + vec3f(grid[at(c + vec3i(1, 0, 0))].x, grid[at(c + vec3i(0, 1, 0))].y, grid[at(c + vec3i(0, 0, 1))].z));
  if (cell.w > 0.5) {
    // Water, or something in it.
    var m = mixed(MIST, x - water * dt / P.h);
    // Broken water is white: where it shears hard with air close by.
    var shear = 0.0;
    var air = 0.0;
    for (var a = 0u; a < 3u; a++) {
      var o = vec3i(0);
      o[a] = 1;
      let hi = grid[at(min(c + o, vec3i(P.n) - 1))].xyz;
      let lo = grid[at(max(c - o, vec3i(0)))].xyz;
      let d = hi - lo;
      shear += dot(d, d);
      air = max(air, 1.0 - min(grid[slot(CELL, at(min(c + o, vec3i(P.n) - 1)))].w, grid[slot(CELL, at(max(c - o, vec3i(0))))].w));
    }
    let churn = smoothstep(0.55, 2.6, sqrt(shear)) * smoothstep(0.25, 0.8, air);
    m.y = m.y * exp(-dt * 0.9) + churn * dt * 3.2 + puff * 0.10;
    m.y = clamp(m.y, 0.0, 1.0);
    m.x *= exp(-dt * 20.0);
    m.z *= exp(-dt * 20.0);
    m.w *= exp(-dt * 20.0);
    grid[slot(MIST2, i)] = m;
    grid[slot(WIND2, i)] = vec4f(water, 0.0);
    return;
  }
  // Air. Follow it back one step and bring along what was there.
  let v0 = grid[slot(WIND, i)].xyz;
  let half = mixed(WIND, x - 0.5 * v0 * dt / P.h).xyz;
  let from_ = x - half * dt / P.h;
  let came = mixed_air(WIND, from_, grid[slot(WIND, i)]);
  var v = came.xyz;
  // Following the air back like this loses a little in thin flames. Measure how
  // much and make up for it on the next step, so that all of it burns.
  let had = grid[slot(WIND, i)].w + vapour;
  let mend = f32(atomicLoad(&sums[VAPOUR_AT + 2u])) / FPB;
  var fuel = max(came.w, 0.0) * select(1.0, mend, mend > 0.0) + vapour;
  if (had > 0.0) { atomicAdd(&sums[VAPOUR_AT], i32(round(had * 4096.0))); }
  if (fuel > 0.0) { atomicAdd(&sums[VAPOUR_AT + 1u], i32(round(fuel * 4096.0))); }
  var m = mixed_air(MIST, from_, grid[slot(MIST, i)]);
  let born = (puff + burst) * P.h * P.h * P.h * 8000.0;   // per volume, the same at any size
  m.x = m.x * exp(-dt * 0.40) + born * 26.0 * dt;
  m.y *= exp(-dt * 6.0);
  // The vapour burns as fast as it finds air, and heats what is there.
  let burnt = fuel * (1.0 - exp(-dt / 0.16));
  fuel = min(fuel - burnt, 40.0);
  // Steam brings warmth of its own, up to that of steam.
  m.z = max(m.z, min(m.z + born * 50.0 * dt, 0.8)) + burnt + warmed;
  m.w = m.w * exp(-dt * 0.30) + smoked + burnt * 0.010;
  // Hot air shines its heat away, the more the hotter, and soot all the more.
  let hot = m.z / 9.0;
  m.z = m.z / (1.0 + dt * (0.45 + 4.0 * hot * hot * hot));
  // What it touches warms or cools it.
  for (var k = 0; k < 6; k++) {
    var o = vec3i(0);
    o[k / 2] = 1 - 2 * (k % 2);
    let q = c + o;
    if (any(q < vec3i(0)) || any(q >= vec3i(P.n))) { continue; }
    let j = at(q);
    let near = grid[slot(CELL, j)];
    if (near.w - (near.y - near.z) < 0.5) { continue; }
    let there = (grid[slot(WARM, j)].x - P.air_temp) * 0.01;
    m.z += (there - m.z) * min(dt * 0.0125 / P.h, 0.15);
    if (there < 0.9 && near.x > 0.3) { fuel *= 1.0 - min(dt * 1.0, 0.2); }
  }
  m = clamp(m, vec4f(0.0), vec4f(4.0, 1.0, 14.0, 4.0));
  let t = P.time;
  let push = gust(vec3f(x.x, x.y - t * 9.0, x.z) * P.h * 7.0) + 0.6 * gust(vec3f(x.x, x.y - t * 14.0, x.z) * P.h * 16.0 + 31.0);
  // Warm air is thin air. Steam is lighter than air by itself.
  v.y += (9.81 * m.z / (2.93 + 0.5 * m.z) + 3.6 * min(m.x, 1.5)) * dt;
  v += push * min(m.z * 1.6 + m.x, 2.2) * 5.0 * dt;
  v *= exp(-dt * 0.35);
  if (P.breeze == 1u) {
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].wind == 0.0 || S.b[b].shape == 0u) { continue; }
      let q = unturn(S.b[b].rot, x * P.h - S.b[b].pos);
      let d = S.b[b].dims;
      if (abs(q.y) < max(d.y, P.h) && length(q.xz) < d.x) { v = mix(v, turn(S.b[b].rot, vec3f(0.0, S.b[b].wind, 0.0)), 0.8); }
    }
  }
  grid[slot(WIND2, i)] = vec4f(clamp(v, vec3f(-14.0), vec3f(14.0)), fuel);
  grid[slot(MIST2, i)] = m;
}

@compute @workgroup_size(4, 4, 4)
fn puffs_clear(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let i = FLOW_SUMS * at(vec3i(id));
  for (var k = 0u; k < 4u; k++) { atomicStore(&acc[i + k], 0); }
}
