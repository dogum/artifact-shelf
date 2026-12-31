// Once per frame: heat moves between particles, bodies and air, ice melts,
// water freezes or boils.
//
// Borrows the grid between steps: BLEND holds temperature before and after,
// heat capacity and fill; GIVE.x holds conductivity.

const CONDUCT_SCALE: f32 = 1e3;

fn body_distance(b: u32, x: vec3f) -> f32 {
  let q = unturn(S.b[b].rot, x - S.b[b].pos);
  return shape_far(S.b[b].shape, S.b[b].dims, q);
}

var<workgroup> pile: array<atomic<i32>, 1372>;   // PATCH * 4

@compute @workgroup_size(64)
fn heat_p2g(@builtin(workgroup_id) block: vec3u, @builtin(local_invocation_index) me: u32) {
  let corner = vec3i(block * 4u);
  if (me == 0u) {
    let b = block_index(block);
    span = vec2u(bin_start(b), bin_start(b + 1u));
  }
  let mine = workgroupUniformLoad(&span);
  if (mine.x >= mine.y) { return; }
  for (var k = mine.x + me; k < mine.y; k += 64u) { spread(particles[order[k]], vec3f(corner)); }
  workgroupBarrier();
  for (var k = me; k < PATCH; k += 64u) {
    let i = FLOW_SUMS * at(fold(corner + patch_cell(k), 3u));
    for (var j = 0u; j < 4u; j++) {
      let v = atomicLoad(&pile[4u * k + j]);
      if (v != 0) { atomicAdd(&acc[i + j], v); }
    }
  }
}

fn spread(p: Particle, corner: vec3f) {
  let kind = kind_of(p.tag);
  if (kind >= STEAM) { return; }
  let q = p.x / P.h - 0.5 - corner;
  let b = vec3i(floor(q));
  let f = q - floor(q);
  let m = mass_of(p);
  let cap = m * P.materials[kind].heat_cap;
  // Hundreds of degrees at a time, so that lava fits in 32 bits.
  let heat = cap * temperature(kind, p.h) * 0.0625;
  let vol = rest_volume(kind, m, p.h);
  let con = vol * P.materials[kind].conduct * CONDUCT_SCALE;
  for (var k = 0u; k < 8u; k++) {
    let w = tri(f, unit(k)) * FP;
    let i = 4u * patch_at(b + unit(k));
    atomicAdd(&pile[i], i32(round(w * cap)));
    atomicAdd(&pile[i + 1u], i32(round(w * heat)));
    atomicAdd(&pile[i + 2u], i32(round(w * vol)));
    atomicAdd(&pile[i + 3u], i32(round(w * con)));
  }
}

// Watts per square metre per degree between a surface at T and water,
// divided by water density * specific heat. The dip above 200 C is the
// Leidenfrost effect: a vapour film insulates very hot metal, then collapses.
fn boiling_curve(t: f32) -> f32 {
  var h = 900.0;
  h = mix(h, 9000.0, smoothstep(100.0, 130.0, t));
  h = mix(h, 320.0, smoothstep(150.0, 260.0, t));
  return h / 4.186e6;
}

// Share of a cell's own heat capacity that a body can reach this frame.
fn reach_heat(b: u32, x: vec3f, cap: f32) -> f32 {
  let r = x - S.b[b].pos;
  let far = S.b[b].radius + 1.6 * P.h;
  if (dot(r, r) > far * far) { return 0.0; }
  let d = body_distance(b, x) / P.h - 0.75;
  if (abs(d) >= 0.75) { return 0.0; }
  let shell = (1.0 + cos(PI * d / 0.75)) / (1.5 * P.h);
  let g = S.b[b].exchange * boiling_curve(S.b[b].temp) * shell * P.heat_dt;
  return cap * (1.0 - exp(-g / max(cap, 1e-6) * min(cap, 1.0)));
}

@compute @workgroup_size(4, 4, 4)
fn heat_cells(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let cap = take(FLOW_SUMS * i);
  let heat = take(FLOW_SUMS * i + 1u) * 16.0;
  let fill = take(FLOW_SUMS * i + 2u);
  let con = take(FLOW_SUMS * i + 3u);
  let t = select(P.air_temp, heat / max(cap, 1e-9), cap > 1e-4);
  grid[slot(WARM, i)] = vec4f(t, 0.0, 0.0, 0.0);
  grid[slot(BLEND, i)] = vec4f(t, t, cap, fill);
  grid[slot(GIVE, i)].x = con / max(fill, 1e-6) / CONDUCT_SCALE;
  if (cap <= 1e-4) { return; }
  let x = (vec3f(c) + 0.5) * P.h;
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let g = reach_heat(b, x, cap);
    if (g > 0.0) {
      atomicAdd(&sums[BODY_SLOTS * b + 8u], i32(round(g * FPB)));
      atomicAdd(&sums[BODY_SLOTS * b + 9u], i32(round(g * t * 0.1 * FPB)));
    }
  }
}

// Body and touching cells settle on a temperature together. Some of the heat
// is set aside for making steam.
@compute @workgroup_size(1)
fn heat_bodies() {
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let i = BODY_SLOTS * b + 8u;
    let g = f32(atomicExchange(&sums[i], 0)) / FPB;
    let gt = f32(atomicExchange(&sums[i + 1u], 0)) / FPB * 10.0;
    let old = S.b[b].temp;
    let new_t = (S.b[b].heat_cap * old + gt) / (S.b[b].heat_cap + g);
    let share = P.steam_share * smoothstep(105.0, 130.0, old);
    let given = S.b[b].heat_cap * (old - new_t);
    S.b[b].temp = new_t;
    S.b[b].purse += share * max(given, 0.0);
    // slot 10: what the cells may use; slot 11: steam budget for this frame
    atomicStore(&sums[i + 2u], i32(round(select(1.0, 1.0 - share, given > 0.0) * FPB)));
    atomicStore(&sums[i + 3u], i32(floor(min(S.b[b].purse, 30000.0) * FPB)));
  }
}

@compute @workgroup_size(4, 4, 4)
fn heat_spread(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let me = grid[slot(BLEND, i)];
  if (me.z <= 1e-4) { return; }
  let ki = grid[slot(GIVE, i)].x;
  var heat = 0.0;
  var licked = 0.0;   // W/m^2
  for (var ax = 0u; ax < 3u; ax++) {
    for (var s = -1; s <= 1; s += 2) {
      var q = c;
      q[ax] += s;
      if (q[ax] < 0 || q[ax] >= i32(P.n[ax])) { continue; }
      let n = at(q);
      let you = grid[slot(BLEND, n)];
      if (P.burns == 1u && you.w < 0.3 && P.air_rate > 0.0) {
        // Flames and hot air over it.
        let gas = P.air_temp + 100.0 * grid[slot(MIST, n)].z;
        if (gas > me.x + 5.0) {
          let k = gas + 273.0;
          licked += min(me.w, 1.0) * (25.0 * (gas - me.x) + 1.7e-8 * k * k * k * k + 1.2e4 * min(grid[slot(WIND, n)].w, 2.0));
        }
      }
      if (you.z <= 1e-4) { continue; }
      let kj = grid[slot(GIVE, n)].x;
      var k = 2.0 * ki * kj / max(ki + kj, 1e-12);
      // Next to something very hot, boiling carries the heat away, far faster
      // than anything a grid this coarse can see. The same curve as for steel.
      let hot = max(me.x, you.x);
      if (hot > 130.0 && min(me.x, you.x) < 101.0) { k = max(k, boiling_curve(hot) * P.h); }
      heat += k * min(min(me.w, you.w), 1.0) * (you.x - me.x);
    }
  }
  heat *= P.heat_dt / (P.h * P.h);
  heat += licked / 4.186e6 * P.heat_dt / P.h;
  let x = (vec3f(c) + 0.5) * P.h;
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let g = reach_heat(b, x, me.z);
    if (g > 0.0) {
      let part = f32(atomicLoad(&sums[BODY_SLOTS * b + 10u])) / FPB;
      heat += g * (S.b[b].temp - me.x) * part;
    }
  }
  // Open surface loses a little to the air.
  let surface = smoothstep(0.05, 0.3, me.w) * (1.0 - smoothstep(0.55, 0.9, me.w));
  heat += surface * P.air_rate * P.heat_dt / P.h * (P.air_temp - me.x);
  // Red-hot things shine their heat away.
  if (P.air_rate > 0.0 && me.x > 200.0) {
    let k4 = pow((me.x + 273.0) * 1e-3, 4.0) - 0.0075;
    heat -= surface * 0.0122 * k4 * P.heat_dt / P.h;   // 0.9 * 5.67e4 / 4.186e6
  }
  if (P.tool_mode >= 2u && S.pick.hit == 1u) {
    let off = x - S.pick.pos;
    let near = exp(-dot(off, off) / (P.tool_radius * P.tool_radius));
    // The cursor can only cool as far as a cold freezer, and only heat as far
    // as a hot oven. Without an end to it, ice went on far below absolute zero
    // and froze the pool around it long after the cursor had left.
    let room = select(me.x + 22.0, 400.0 - me.x, P.tool_mode == 2u);
    let most = min(near * P.tool_power * P.frame_dt, max(room, 0.0));
    heat += select(-most, most, P.tool_mode == 2u) * me.z;
  }
  grid[slot(BLEND, i)].y = me.x + clamp(heat / me.z, -60.0, 60.0);
}

var<workgroup> near: array<vec2f, 343>;

@compute @workgroup_size(64)
fn heat_g2p(@builtin(workgroup_id) block: vec3u, @builtin(local_invocation_index) me: u32) {
  let corner = vec3i(block * 4u);
  if (me == 0u) {
    let b = block_index(block);
    span = vec2u(bin_start(b), bin_start(b + 1u));
  }
  let mine = workgroupUniformLoad(&span);
  if (mine.x >= mine.y) { return; }
  for (var k = me; k < PATCH; k += 64u) {
    near[k] = grid[slot(BLEND, at(fold(corner + patch_cell(k), 3u)))].xy;
  }
  workgroupBarrier();
  for (var k = mine.x + me; k < mine.y; k += 64u) { gather(order[k], vec3f(corner)); }
}

fn luck(n: u32) -> f32 {
  var x = (n * 0x9E3779B9u) ^ (P.frame * 0x85EBCA6Bu);
  x ^= x >> 15u;
  x *= 0xC2B2AE35u;
  x ^= x >> 13u;
  return f32(x & 0xffffffu) / 16777216.0;
}

// Which solid piece does something that has just gone solid belong to? The one
// it touches, if it is of the same stuff and not yet full grown. Else it starts
// a new one that belongs to this part of the tank, so that far-off bits never
// end up in one piece. Neighbours then weld together (rigid.wgsl). 0: not yet.
const WILD: u32 = 400u;       // GRAIN_LIMIT
fn full_grown() -> f32 { return max(0.13, 1.7 * P.h); }
fn settle_on(x: vec3f, rock: bool) -> u32 {
  let c = vec3i(clamp(x / P.h, vec3f(0.0), vec3f(P.n) - 1.0));
  let grown = full_grown();
  var best = vec2f(1e9);
  var home = vec2u(0u);   // the nearest that may still grow, the nearest at all
  for (var k = 0; k < 27; k++) {
    let o = vec3i(k % 3, (k / 3) % 3, k / 9) - 1;
    let q = c + o;
    if (any(q < vec3i(0)) || any(q >= vec3i(P.n))) { continue; }
    let i = at(q);
    let g = u32(grid[slot(SOLID, i)].w);
    if (g == 0u || g >= MAX_GRAINS || grid[slot(CELL, i)].z < 0.05) { continue; }
    if (grains[g].mass < 0.05 || (grains[g].rock > 0.5) != rock) { continue; }
    if (distance(x, grains[g].pos) > 2.2 * grown) { continue; }
    let r = x - (vec3f(q) + 0.5) * P.h;
    if (dot(r, r) < best.x && grains[g].size < grown) { best.x = dot(r, r); home.x = g; }
    if (dot(r, r) < best.y) { best.y = dot(r, r); home.y = g; }
  }
  if (home.x > 0u) { return home.x; }
  // The first free number out of a few that go with this part of the tank.
  // Should two parts take the same one at once, they fall out next frame.
  let z = vec3u(max(x, vec3f(0.0)) / (1.6 * grown));
  for (var k = 0u; k < 8u; k++) {
    var n = (z.x * 73856093u) ^ (z.y * 19349663u) ^ (z.z * 83492791u) ^ (k * 2654435761u);
    n ^= n >> 15u;
    n *= 0x85EBCA6Bu;
    n ^= n >> 13u;
    let g = WILD + n % (MAX_GRAINS - WILD);
    if (grains[g].mass <= 0.0) { return g; }
    if ((grains[g].rock > 0.5) == rock && distance(x, grains[g].pos) < grains[g].size + 1.5 * P.h && grains[g].size < 1.3 * grown) { return g; }
  }
  return home.y;
}

// Down a drain, or under the eraser or the knife?
fn taken_out(p: Particle, kind: u32) -> bool {
  for (var k = 0u; k < P.port_count; k++) {
    let r = p.x - P.ports[k].xyz;
    if (dot(r, r) < P.ports[k].w * P.ports[k].w) { return true; }
  }
  if (P.tool_mode < 4u || S.pick.hit == 0u) { return false; }
  if (P.tool_mode == 4u) { return distance(p.x, S.pick.pos) < P.tool_radius; }
  // The knife goes all the way through, along the line of sight, and sweeps
  // from where it was a frame ago.
  if (kind != ICE && kind != ROCK && kind != JELLY && kind != SAND) { return false; }
  let t = dot(p.x - P.tool_ro, P.tool_rd);
  let to = P.tool_ro + P.tool_rd * t;
  let back = -P.tool_turn * P.frame_dt * t;
  let r = p.x - to;
  let s = clamp(dot(r, back) / max(dot(back, back), 1e-9), 0.0, 1.0);
  let off = length(r - back * s);
  if (is_hard(kind) && off < 1.6 * P.h) { atomicStore(&sums[GRAIN_AT + GRAIN_SLOTS * grain_of(p.tag) + CUT], 1); }
  return off < 0.62 * P.h;
}

fn gather(n: u32, corner: vec3f) {
  var p = particles[n];
  var kind = kind_of(p.tag);
  if (kind == GONE) { return; }
  if (taken_out(p, kind)) {
    p.tag = now_is(p.tag, GONE);
    particles[n] = p;
    return;
  }
  if (kind == STEAM) {
    // Steam gives its latent heat to the air and falls back as warm drops.
    let high = p.x.y > tank().y - 1.5 * P.h;
    let c = vec3i(clamp(p.x / P.h, vec3f(0.0), vec3f(P.n) - 1.0));
    let wet = grid[slot(CELL, at(c))].x > 0.4;
    p.h -= P.frame_dt * select(select(300.0, 90.0, wet), 1500.0, high);
    if (p.h < BOIL_START + 0.35 * (BOIL_END - BOIL_START)) {
      p.h = BOIL_START - 40.0;
      p.tag = now_is(p.tag, WATER);
      p.c = vec4u(0u);
      p.d.x = halves(vec2f(0.0, mass_of(p)));
    }
    particles[n] = p;
    return;
  }
  let q = p.x / P.h - 0.5 - corner;
  let b0 = vec3i(floor(q));
  let f = q - floor(q);
  var before = 0.0;
  var change = 0.0;
  for (var k = 0u; k < 8u; k++) {
    let node = near[patch_at(b0 + unit(k))];
    let w = tri(f, unit(k));
    before += w * node.x;
    change += w * (node.y - node.x);
  }
  let t = temperature(kind, p.h);
  // The tools have their limits for every bit, not just on average.
  if ((P.tool_mode == 3u && t < -22.0) || (P.tool_mode == 2u && t > 400.0 && t < 900.0)) { change = select(min(change, 0.0), max(change, 0.0), P.tool_mode == 3u); }
  p.h += P.materials[kind].heat_cap * (change + P.blend * (before - t));

  // Water at 100 C goes on taking up heat until there is enough to make steam.
  // Left alone, a whole layer would fill up evenly and then go off at once.
  // Instead each bit takes its chance: all of the heat it needs, as often as
  // it has a share of it, or none. On average no heat is made or lost.
  if (kind == WATER && P.steam_share > 0.0 && p.h > BOIL_START + 8.0 && p.h < BOIL_END) {
    let odds = (p.h - BOIL_START) / (BOIL_END - BOIL_START);
    p.h = select(BOIL_START, BOIL_END, luck(n) < odds);
  }
  // The same for ice against something colder than itself. The cold of a steel
  // ball used to turn all the water round it into slush, none of which froze.
  if (kind == WATER && p.h > 0.0 && p.h < FUSION - 8.0) {
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u || S.b[b].exchange <= 0.0 || S.b[b].temp >= 0.0) { continue; }
      let r = p.x - S.b[b].pos;
      let far = S.b[b].radius + 1.2 * P.h;
      if (dot(r, r) > far * far || body_distance(b, p.x) > 1.2 * P.h) { continue; }
      p.h = select(0.0, FUSION, luck(n) < p.h / FUSION);
      break;
    }
  }

  // Leftover heat in a body's purse turns a nearby drop to steam all at once.
  if (kind == WATER && P.steam_share > 0.0) {
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u || S.b[b].purse <= 0.0) { continue; }
      let r = p.x - S.b[b].pos;
      let far = S.b[b].radius + 1.2 * P.h;
      if (dot(r, r) > far * far || body_distance(b, p.x) > 1.2 * P.h) { continue; }
      let cost = i32(ceil(mass_of(p) * (BOIL_END - p.h) * FPB));
      let i = BODY_SLOTS * b + 11u;
      let had = atomicSub(&sums[i], cost);
      if (had >= cost) {
        p.h = BOIL_END;
        break;
      }
      atomicAdd(&sums[i], cost);
    }
  }

  // Changes of state. Mass and heat carry over untouched; only the volume
  // differs, so floating ice melts without moving the waterline.
  if (is_hard(kind) && grain_of(p.tag) >= WILD && distance(p.x, grains[grain_of(p.tag)].pos) > 3.0 * full_grown()) {
    // Took the same number as another piece far away: melt back, try again.
    p.tag = (p.tag & 0xff000000u) | select(WATER, LAVA, kind == ROCK);
    p.c = vec4u(0u);
  } else if (kind == ICE && p.h >= FUSION) {
    p.tag = p.tag & 0xff000000u;
    p.c = vec4u(0u);
    p.d.x = halves(vec2f(0.0, mass_of(p)));
  } else if (kind == WATER && p.h <= 0.0) {
    let home = settle_on(p.x, false);
    if (home > 0u) { p.tag = (p.tag & 0xff000000u) | (home << 8u) | ICE; }
  } else if (kind == LAVA && p.h <= ROCK_SOFT) {
    let home = settle_on(p.x, true);
    if (home > 0u) { p.tag = (p.tag & 0xff000000u) | (home << 8u) | ROCK; }
    else { p.h = max(p.h, ROCK_SOFT - 5.0); }
  } else if (kind == ROCK && p.h >= ROCK_LIQUID) {
    p.tag = (p.tag & 0xff000000u) | LAVA;
    p.c = vec4u(0u);
    p.d.x = halves(vec2f(0.0, mass_of(p)));
  } else if (kind == WATER && p.h >= BOIL_END) {
    p.tag = now_is(p.tag, STEAM);
  }
  particles[n] = p;
}

// Whatever steam budget was not spent goes back in the purse.
@compute @workgroup_size(1)
fn heat_settle() {
  for (var b = 0u; b < P.body_count; b++) {
    let i = BODY_SLOTS * b + 10u;
    let left = f32(atomicExchange(&sums[i + 1u], 0)) / FPB;
    atomicStore(&sums[i], 0);
    if (S.b[b].shape == 0u) { continue; }
    let budget = f32(i32(floor(min(S.b[b].purse, 30000.0) * FPB))) / FPB;
    S.b[b].purse += left - budget;
  }
}
