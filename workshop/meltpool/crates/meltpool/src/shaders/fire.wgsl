// What happens on the surface of rigid bodies: they warm up, dry, char, burn,
// and cool, a small patch at a time.
//
// Each body has a skin of 8 x 8 x 8 patches laid over the box around it. Only
// the ones at its surface count. A wooden patch that gets past about 300 C
// gives off vapour, and it is the vapour that burns, up in the air (gas.wgsl).
// The body's side of it runs on the clock for heat, the air's side in real
// time.

@group(0) @binding(13) var<storage, read_write> skin: array<vec4f>;  // T, fuel left, water kg/m^2, how hard it burns (-1: not at the surface)

const SIGMA: f32 = 5.67e-8;
const AIR_CP: f32 = 1206.0;      // J per m^3 per degree
const CHAR_RATE: f32 = 0.011;    // kg of vapour per m^2 per second from burning wood
const WOOD_HEAT: f32 = 13.0e6;   // J per kg of it

fn pow4(t: f32) -> f32 { let k = t + 273.0; return k * k * k * k; }
fn patch_skin(b: u32, g: vec3i) -> vec4f {
  if (any(g < vec3i(0)) || any(g > vec3i(7))) { return vec4f(0.0, 0.0, 0.0, -1.0); }
  return skin[512u * b + u32(g.x + 8 * (g.y + 8 * g.z))];
}
fn give(cell: u32, what: u32, v: f32) { atomicAdd(&acc[FLOW_SUMS * cell + what], i32(round(clamp(v, -1000.0, 1000.0) * FP))); }

@compute @workgroup_size(64)
fn fire_skin(@builtin(global_invocation_id) id: vec3u) {
  let b = id.x / 512u;
  if (b >= P.body_count || S.b[b].shape == 0u) { return; }
  let n0 = id.x % 512u;
  let g = vec3i(vec3u(n0 % 8u, (n0 / 8u) % 8u, n0 / 64u));
  let shape = S.b[b].shape;
  let e = shape_box(shape, S.b[b].dims) * 0.25;   // a patch
  let q = (vec3f(g) - 3.5) * e;
  let s = shape_distance(shape, S.b[b].dims, q);
  var me = skin[id.x];
  if (abs(s.w) > 0.53 * dot(abs(s.xyz), e)) { skin[id.x].w = -1.0; return; }
  let wood = S.b[b].fuel >= 0.0;
  let steel = S.b[b].exchange > 0.0;
  // Patches come in odd shapes, at edges above all. Give each the same share of
  // the whole surface, going by how many there were last time.
  let many = S.b[b].patches;
  let whole = select(S.b[b].depth, S.b[b].mass / (0.25 + 0.75 * S.b[b].fuel) * 1000.0 * P.h * P.h * P.h / S.b[b].depth, wood);
  let area = whole / max(many, 1.0) * step(0.5, many);
  let n = turn(S.b[b].rot, s.xyz);
  let at_skin = S.b[b].pos + turn(S.b[b].rot, q - s.xyz * s.w);
  let x = at_skin + n * 0.8 * P.h;
  let c = vec3i(floor(x / P.h));
  let inside = all(c >= vec3i(0)) && all(c < vec3i(P.n));
  let i = at(clamp(c, vec3i(0), vec3i(P.n) - 1));
  var cell = grid[slot(CELL, i)];
  if (!inside) { cell = vec4f(0.0); }
  var gas = P.air_temp;
  var flame = 0.0;
  if (inside) { gas += 100.0 * grid[slot(MIST, i)].z; flame = grid[slot(WIND, i)].w; }
  let stuff = grid[slot(WARM, i)].x;
  let rho = grid[slot(FLOW, i)].w;
  let T = select(S.b[b].temp, me.x, wood);
  let vol = P.h * P.h * P.h;

  // Watts per square metre, inwards.
  var flux = 0.0;
  let open = 1.0 - smoothstep(0.2, 0.7, cell.w);
  if (P.air_rate > 0.0) {
    flux += open * (25.0 * (gas - T) + 0.35 * SIGMA * (pow4(gas) - pow4(T)) * step(T, gas));
    flux -= open * 0.85 * SIGMA * (pow4(T) - pow4(P.air_temp));
  }
  if (P.tool_mode == 2u && S.pick.hit == 1u) {
    let r = at_skin - S.pick.pos;
    flux += 1.1e5 * exp(-2.0 * dot(r, r) / (P.tool_radius * P.tool_radius)) * (1.0 - smoothstep(600.0, 1100.0, T));
  }
  // Other bodies: red-hot ones shine on it, and burn it where they touch.
  for (var o = 0u; o < P.body_count; o++) {
    if (o == b || S.b[o].shape == 0u || S.b[o].temp < 150.0 || S.b[o].exchange <= 0.0) { continue; }
    let r = S.b[o].pos - at_skin;
    let d = max(length(r), S.b[o].radius);
    let sees = max(dot(n, r) / d, 0.0) * pow(S.b[o].radius / d, 2.0);
    flux += 0.8 * SIGMA * pow4(S.b[o].temp) * sees * open;
    if (body_distance_(o, at_skin) < 0.3 * P.h) { flux += 500.0 * (S.b[o].temp - T); }
  }

  atomicAdd(&sums[BODY_SLOTS * b + 13u], 1);
  if (!wood) {
    if (steel) {
      atomicAdd(&sums[BODY_SLOTS * b + 15u], i32(round(clamp(flux * area * P.heat_dt / (4.186e6 * vol) / S.b[b].heat_cap, -20.0, 20.0) * FP)));
      if (inside && T > gas + 5.0) { give(i, 2u, 15.0 * open * (T - gas) * area * P.frame_dt / (AIR_CP * vol) * 0.01); }
    }
    return;
  }

  // Water wets it, lava sets it alight, and a dry neighbour in flames helps.
  let liquid = cell.x * step(0.5, cell.w) + cell.x * (1.0 - step(0.5, cell.w)) * smoothstep(0.08, 0.3, cell.x);
  var drowned = 0.0;
  if (inside && liquid > 0.05) {
    if (stuff < 105.0 && rho > 0.95 && rho < 1.38) {
      drowned = smoothstep(0.05, 0.4, liquid);
      me.z = min(me.z + 3.0 * liquid * P.frame_dt, 0.8);
      flux += 2500.0 * drowned * (stuff - T);
    } else {
      flux += 600.0 * min(liquid, 1.0) * (stuff - T);
      drowned = smoothstep(0.4, 0.8, liquid);
    }
  }
  var beside = 0.0;
  var lateral = 0.0;
  for (var k = 0; k < 6; k++) {
    var o = vec3i(0);
    o[k / 2] = 1 - 2 * (k % 2);
    let y = patch_skin(b, g + o);
    if (y.w < 0.0) { continue; }
    beside = max(beside, y.w);
    lateral += y.x - T;
  }
  flux += 1.3e4 * beside * open + 1.5 * lateral;
  let going = max(me.w, 0.0);
  flux += going * 3.4e4 * open;            // its own flames shine back on it
  flux -= 8.0 * (T - P.air_temp);          // into the wood behind

  // Heat dries it first; nothing gets past 100 C while it is wet.
  let gain = flux * P.heat_dt;
  me.x = clamp(T + clamp(gain / 1500.0, -250.0, 250.0), min(P.air_temp, stuff), 1000.0);
  if (me.z > 0.0 && me.x > 100.0) {
    let boiled = min((me.x - 100.0) * 1500.0 / 2.257e6, me.z);
    me.z -= boiled;
    me.x -= boiled * 2.257e6 / 1500.0;
    if (inside) { give(i, 0u, min(boiled / max(P.heat_dt / P.frame_dt, 1.0), 0.02) * area / (1000.0 * vol)); }
  }
  let ready = smoothstep(270.0, 380.0, me.x) * step(me.z, 0.001) * (1.0 - drowned);
  let left = smoothstep(0.0, 0.10, me.y);
  me.w = going + (ready * left - going) * min(5.0 * P.frame_dt, 1.0);
  if (drowned > 0.5) { me.w = 0.0; }
  let rate = CHAR_RATE * me.w * (0.35 + 0.65 * smoothstep(0.0, 0.5, me.y));
  me.y = max(me.y - rate * P.heat_dt / (0.75 * S.b[b].depth), 0.0);
  skin[id.x] = me;

  let j = BODY_SLOTS * b;
  atomicAdd(&sums[j + 12u], i32(round(me.y * FPB)));
  atomicAdd(&sums[j + 14u], i32(round(me.w * FPB)));
  atomicAdd(&sums[j + 15u], i32(round(me.x)));
  if (inside) {
    give(i, 1u, rate * WOOD_HEAT * area * P.frame_dt / (AIR_CP * vol) * 0.01);
    give(i, 2u, 15.0 * open * max(T - gas, 0.0) * area * P.frame_dt / (AIR_CP * vol) * 0.01);
    // Wood that is only just too cool to flame, or has just been doused, smokes.
    let smoulder = smoothstep(180.0, 300.0, me.x) * (1.0 - me.w) * left * 0.35 + me.w * 0.12;
    give(i, 3u, smoulder * area * P.frame_dt / vol * 0.35);
  }
}

fn body_distance_(b: u32, x: vec3f) -> f32 {
  return shape_far(S.b[b].shape, S.b[b].dims, unturn(S.b[b].rot, x - S.b[b].pos));
}

// What is left of each: burnt wood is lighter wood. A quarter stays, as charcoal.
@compute @workgroup_size(1)
fn fire_bodies() {
  let had = f32(atomicExchange(&sums[VAPOUR_AT], 0));
  let got = f32(atomicExchange(&sums[VAPOUR_AT + 1u], 0));
  let mend = f32(atomicLoad(&sums[VAPOUR_AT + 2u])) / FPB;
  let next = select(1.0, clamp(select(1.0, mend, mend > 0.0) * had / max(got, 1.0), 0.8, 1.3), got > 40.0);
  atomicStore(&sums[VAPOUR_AT + 2u], i32(round(next * FPB)));
  for (var b = 0u; b < P.body_count; b++) {
    let i = BODY_SLOTS * b + 12u;
    var s: array<f32, 4>;
    for (var k = 0u; k < 4u; k++) { s[k] = f32(atomicExchange(&sums[i + k], 0)); }
    if (S.b[b].shape == 0u) { continue; }
    if (S.b[b].fuel < 0.0) {
      if (S.b[b].exchange > 0.0) { S.b[b].temp += s[3] / FP; }
      S.b[b].patches = s[1];
      continue;
    }
    let n = max(s[1], 1.0);
    S.b[b].patches = n;
    let fuel = clamp(s[0] / FPB / n, 0.0, 1.0);
    let k = (0.25 + 0.75 * fuel) / (0.25 + 0.75 * S.b[b].fuel);
    S.b[b].fuel = fuel;
    S.b[b].burn = s[2] / FPB / n;
    S.b[b].temp = s[3] / n;
    S.b[b].mass *= k;
    S.b[b].density *= k;
    S.b[b].inertia *= k;
  }
}
