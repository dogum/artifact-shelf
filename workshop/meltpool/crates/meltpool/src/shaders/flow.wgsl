// What the grid does with what the particles brought, and what the particles
// take back from it.

fn body_distance(b: u32, x: vec3f) -> f32 {
  let q = unturn(S.b[b].rot, x - S.b[b].pos);
  return shape_far(S.b[b].shape, S.b[b].dims, q);
}

// How full each cell is, and of what.
@compute @workgroup_size(4, 4, 4)
fn fill_cells(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let vol = take(FLOW_SUMS * i + 6u);
  let mass = take(FLOW_SUMS * i + 7u);
  let syrup = take(FLOW_SUMS * i + 8u);
  let ice = take(FLOW_SUMS * slots() + ICE_SUMS * i + 6u);
  var solid = ice;
  let x = (vec3f(c) + 0.5) * P.h;
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    let r = x - S.b[b].pos;
    let far = S.b[b].radius + P.h;
    if (dot(r, r) > far * far) { continue; }
    solid += clamp(0.5 - body_distance(b, x) / P.h, 0.0, 1.0);
  }
  grid[slot(CELL, i)] = vec4f(vol, solid, ice, vol + solid);
  let rho = select(1.0, mass / max(vol, 1e-6), vol > 1e-3);
  grid[slot(FLOW, i)].w = rho;
  // Stress per unit of shear. A cell that is mostly air passes little on.
  if (P.syrup == 1u) { grid[slot(SLOW2, i)].w = rho * syrup / max(vol, 1e-3) * min(vol + solid, 1.0); }
}

// Particles never sit perfectly evenly, so a full cell reads anything from 0.9
// to 1.1. That must not make it weigh less or more than its neighbours: the
// fuller ones would sink and the emptier ones rise, for ever. Gravity takes a
// cell that is about full to be exactly full; everything else goes by what is
// really there, or collisions would not keep their momentum.
fn weigh(fill: f32) -> f32 {
  let full = smoothstep(0.70, 0.88, fill) * (1.0 - smoothstep(1.12, 1.40, fill));
  return mix(1.0, 1.0 / fill, full);
}

// Velocities on faces before pressure, for the flow alone and for flow and
// solids blended by how much of the face each takes up.
@compute @workgroup_size(4, 4, 4)
fn fill_faces(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let e = FLOW_SUMS * slots() + ICE_SUMS * i;
  let grain = atomicExchange(&acc[e + 7u], 0);
  let light = select(1.0 / P.materials[ICE].rho, 1.0 / P.materials[ROCK].rho, grains[grain].rock > 0.5);
  var flow = vec3f(0.0);
  var both = vec3f(0.0);
  var give = vec3f(0.0);
  var part = vec3f(0.0);
  var room = vec3f(512.0);
  for (var a = 0u; a < 3u; a++) {
    let mom = take(FLOW_SUMS * i + 2u * a);
    let mass = take(FLOW_SUMS * i + 2u * a + 1u);
    let ice = take(e + 2u * a);
    let ice_mom = take(e + 2u * a + 1u);
    if (c[(a + 1u) % 3u] >= i32(P.n[(a + 1u) % 3u]) || c[(a + 2u) % 3u] >= i32(P.n[(a + 2u) % 3u])) { continue; }
    if (c[a] == 0 || c[a] == i32(P.n[a])) { continue; }  // a wall
    var o = vec3i(0);
    o[a] = 1;
    let rho = 0.5 * (grid[slot(FLOW, i)].w + grid[slot(FLOW, at(c - o))].w);
    let x = (vec3f(c) + face_offset(a)) * P.h;
    var u = 0.0;
    if (mass > 1e-6) {
      u = mom / mass;
      if (P.tool_mode == 1u && S.pick.hit == 1u && S.pick.body < 0) {
        let r = x - S.pick.pos;
        let near = exp(-dot(r, r) / (P.tool_radius * P.tool_radius)) * min(1.0, 14.0 * P.dt);
        u += (P.tool_turn[a] * S.pick.depth + P.tool_rd[a] * P.tool_power - u) * near;
      }
    }
    var solid = ice;
    var solid_mom = ice_mom;
    var solid_give = ice * light;
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u) { continue; }
      let r = x - S.b[b].pos;
      let far = S.b[b].radius + P.h;
      if (dot(r, r) > far * far) { continue; }
      let s = clamp(0.5 - body_distance(b, x) / P.h, 0.0, 1.0);
      solid += s;
      solid_mom += s * (S.b[b].vel + cross(S.b[b].spin, r))[a];
      solid_give += s * select(1.0 / S.b[b].density, 0.02, S.b[b].hold == 1u);
    }
    let wet = mass / rho;
    let all = max(wet + solid, 1e-6);
    if (a == 1u && mass > 1e-6) { u -= P.gravity * P.dt * weigh(clamp(all, 0.2, 1.9)); }
    let share = solid / all;
    flow[a] = u;
    part[a] = share;
    both[a] = (wet * u + solid_mom) / all;
    // Pressure works on whatever is on the face, so a face half full moves
    // twice as easily. Sharing it out by volume like this is also what keeps
    // momentum exactly.
    room[a] = floor(clamp(all, 0.2, 1.9) * 512.0);
    give[a] = select((wet / rho + solid_give) / all, 1.0, wet + solid < 1e-5) * 512.0 / room[a];
  }
  let rho = grid[slot(FLOW, i)].w;
  grid[slot(FLOW, i)] = vec4f(flow, rho);
  // The three volumes ride along in the spare components.
  grid[slot(BLEND, i)] = vec4f(both, room.x + 1024.0 * room.y);
  grid[slot(GIVE, i)] = vec4f(give, room.z);
  grid[slot(SOLID, i)] = vec4f(part, f32(grain));
}

// ---- thick liquids ---------------------------------------------------------
//
// Honey and lava resist being sheared. The full stress is used, turning and
// all, so a blob may spin freely but not stretch freely. Solved for the end of
// the step by sweeping over everything a few times, which stays calm however
// thick it gets. Solids take part with the weight they have near the face, so
// lava drags stones along and honey holds a crate back.

// Fluid and solid together at a face: how much there is of it.
fn heft(i: u32, c: vec3i, a: u32) -> f32 {
  var o = vec3i(0);
  o[a] = 1;
  let xy = u32(grid[slot(BLEND, i)].w);
  let room = vec3f(f32(xy % 1024u), f32(xy / 1024u), grid[slot(GIVE, i)].w) / 512.0;
  let part = grid[slot(SOLID, i)][a];
  let rho = 0.5 * (grid[slot(FLOW, i)].w + grid[slot(FLOW, at(c - o))].w);
  return room[a] * ((1.0 - part) * rho + hard(i, a, part, rho, room[a]));
}
// The solid's share. Never more than there is of it: a thin crust on the floor
// would be thrown up harder than it weighs.
fn hard(i: u32, a: u32, part: f32, rho: f32, room: f32) -> f32 {
  let give = max(grid[slot(GIVE, i)][a] * room - (1.0 - part) / rho, part * 0.02);
  return part * part / max(give, 1e-6);
}

@compute @workgroup_size(4, 4, 4)
fn slow_start(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let i = at(vec3i(id));
  let w = select(0.0, grid[slot(SLOW2, i)].w, all(id < P.n));
  grid[slot(SLOW, i)] = vec4f(grid[slot(BLEND, i)].xyz, w);
  grid[slot(SLOW2, i)] = vec4f(grid[slot(BLEND, i)].xyz, w);
}

fn mu(c: vec3i) -> f32 {
  if (any(c < vec3i(0)) || any(c >= vec3i(P.n))) { return 0.0; }
  return grid[slot(SLOW, at(c))].w;
}
// Along the edge where four cells meet. On a wall only two of them exist.
fn edge_mu(c: vec3i, o: vec3i, q: vec3i) -> f32 {
  let k = vec4f(mu(c), mu(c - o), mu(c - q), mu(c - o - q));
  let wall = any((c == vec3i(0)) & (q == vec3i(1))) || any((c == vec3i(P.n)) & (q == vec3i(1)));
  return (k.x + k.y + k.z + k.w) * select(0.25, 0.5, wall);
}

fn slow_sweep(id: vec3u, from_: u32, to_: u32) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let old = grid[slot(from_, i)];
  var new_ = old.xyz;
  let hi = vec3i(P.n);
  let k = P.dt / (P.h * P.h);
  for (var a = 0u; a < 3u; a++) {
    let b1 = (a + 1u) % 3u;
    let b2 = (a + 2u) % 3u;
    if (c[a] == 0 || c[a] == hi[a] || c[b1] >= hi[b1] || c[b2] >= hi[b2]) { continue; }
    var o = vec3i(0);
    o[a] = 1;
    let m1 = 2.0 * mu(c);
    let m0 = 2.0 * mu(c - o);
    var stress = m1 * grid[slot(from_, at(c + o))][a] + m0 * grid[slot(from_, at(c - o))][a];
    var sum = m1 + m0;
    for (var j = 0u; j < 2u; j++) {
      let b = select(b1, b2, j == 1u);
      var q = vec3i(0);
      q[b] = 1;
      let e1 = edge_mu(c + q, o, q);
      let e0 = edge_mu(c, o, q);
      // A liquid this thick sticks to walls: there the velocity is zero, half
      // a cell away.
      if (c[b] + 1 < hi[b]) {
        stress += e1 * (grid[slot(from_, at(c + q))][a] + grid[slot(from_, at(c + q))][b] - grid[slot(from_, at(c + q - o))][b]);
        sum += e1;
      } else { sum += 2.0 * e1; }
      if (c[b] > 0) {
        stress += e0 * (grid[slot(from_, at(c - q))][a] - grid[slot(from_, i)][b] + grid[slot(from_, at(c - o))][b]);
        sum += e0;
      } else { sum += 2.0 * e0; }
    }
    if (sum <= 0.0) { continue; }
    let m = heft(i, c, a);
    let want = (m * grid[slot(BLEND, i)][a] + k * stress) / (m + k * sum);
    new_[a] = mix(old[a], want, 0.8);
  }
  grid[slot(to_, i)] = vec4f(new_, old.w);
}
@compute @workgroup_size(4, 4, 4)
fn slow_there(@builtin(global_invocation_id) id: vec3u) { slow_sweep(id, SLOW, SLOW2); }
@compute @workgroup_size(4, 4, 4)
fn slow_back(@builtin(global_invocation_id) id: vec3u) { slow_sweep(id, SLOW2, SLOW); }

// Everything on the face takes the change; what the solid got is kept for it.
@compute @workgroup_size(4, 4, 4)
fn slow_done(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let change = grid[slot(SLOW, i)].xyz - grid[slot(BLEND, i)].xyz;
  let xy = u32(grid[slot(BLEND, i)].w);
  let room = vec3f(f32(xy % 1024u), f32(xy / 1024u), grid[slot(GIVE, i)].w) / 512.0;
  var pull = vec3f(0.0);
  for (var a = 0u; a < 3u; a++) {
    let part = grid[slot(SOLID, i)][a];
    if (part <= 1e-3 || change[a] == 0.0) { continue; }
    var o = vec3i(0);
    o[a] = 1;
    let rho = 0.5 * (grid[slot(FLOW, i)].w + grid[slot(FLOW, at(c - o))].w);
    pull[a] = hard(i, a, part, rho, room[a]) / part * change[a];
  }
  grid[slot(SLOW2, i)] = vec4f(pull, 0.0);
  let f = grid[slot(FLOW, i)];
  grid[slot(FLOW, i)] = vec4f(f.xyz + change, f.w);
  let b = grid[slot(BLEND, i)];
  grid[slot(BLEND, i)] = vec4f(b.xyz + change, b.w);
}

// Turn pressure into a push on every face, and give the flow its share.
@compute @workgroup_size(4, 4, 4)
fn push_faces(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let q = grid[slot(PUSH, i)].w;
  let xy = u32(grid[slot(BLEND, i)].w);
  let room = vec3f(f32(xy % 1024u), f32(xy / 1024u), grid[slot(GIVE, i)].w) / 512.0;
  var push = vec3f(0.0);
  for (var a = 0u; a < 3u; a++) {
    if (c[(a + 1u) % 3u] >= i32(P.n[(a + 1u) % 3u]) || c[(a + 2u) % 3u] >= i32(P.n[(a + 2u) % 3u])) { continue; }
    if (c[a] == 0 || c[a] == i32(P.n[a])) { continue; }
    var o = vec3i(0);
    o[a] = 1;
    push[a] = (q - grid[slot(PUSH, at(c - o))].w) / room[a];
  }
  // What solids feel is the pressure and the drag of anything thick.
  var felt = push;
  if (P.syrup == 1u) { felt -= grid[slot(SLOW2, i)].xyz; }
  // Written one by one: neighbours are reading the pressure in .w right now.
  grid[slot(PUSH, i)].x = felt.x;
  grid[slot(PUSH, i)].y = felt.y;
  grid[slot(PUSH, i)].z = felt.z;
  let rho = grid[slot(FLOW, i)].w;
  var u = grid[slot(FLOW, i)].xyz;
  for (var a = 0u; a < 3u; a++) {
    var o = vec3i(0);
    o[a] = 1;
    let r = 0.5 * (rho + grid[slot(FLOW, at(c - o))].w);
    u[a] -= push[a] / max(r, 0.2);
  }
  grid[slot(FLOW, i)] = vec4f(u, rho);
}

// Height of the water over each column of cells, in cells; 0 where the top is
// dry. Kept in the unused layer under the floor.
@compute @workgroup_size(8, 8)
fn water_table(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= P.n.x || id.y >= P.n.z) { return; }
  var table = 0.0;
  for (var y = i32(P.n.y) - 1; y >= 0; y--) {
    let i = at(vec3i(i32(id.x), y, i32(id.y)));
    let cell = grid[slot(CELL, i)];
    if (cell.w < 0.5) { continue; }
    if (cell.x > 0.25 && grid[slot(FLOW, i)].w < 1.25) { table = f32(y) + min(cell.w, 1.0); }
    break;
  }
  grid[slot(MIST, at(vec3i(i32(id.x), -1, i32(id.y))))] = vec4f(table, 0.0, 0.0, 0.0);
}

var<workgroup> near: array<vec3f, 343>;

@compute @workgroup_size(64)
fn g2p(@builtin(workgroup_id) block: vec3u, @builtin(local_invocation_index) me: u32) {
  let corner = vec3i(block * 4u);
  if (me == 0u) {
    let b = block_index(block);
    span = vec2u(bin_start(b), bin_start(b + 1u));
  }
  let mine = workgroupUniformLoad(&span);
  if (mine.x >= mine.y) { return; }
  for (var k = me; k < PATCH; k += 64u) {
    let c = corner + patch_cell(k);
    near[k] = vec3f(grid[at(fold(c, 0u))].x, grid[at(fold(c, 1u))].y, grid[at(fold(c, 2u))].z);
  }
  workgroupBarrier();
  for (var k = mine.x + me; k < mine.y; k += 64u) { gather(order[k], vec3f(corner)); }
}

fn gather(n: u32, corner: vec3f) {
  var p = particles[n];
  let kind = kind_of(p.tag);
  if (is_hard(kind) || kind == GONE) { return; }
  let g = p.x / P.h;
  let local = g - corner;
  let edge = 0.01 * P.h;
  let hi = tank() - edge;
  var v = vec3f(0.0);
  var C = mat3x3f();  // rows of the velocity gradient, stored as columns
  if (kind != SAND && kind != JELLY) {
    for (var a = 0u; a < 3u; a++) {
      let q = local - face_offset(a);
      let b = vec3i(floor(q));
      let f = q - floor(q);
      var s: array<f32, 8>;
      for (var k = 0u; k < 8u; k++) { s[k] = near[patch_at(b + unit(k))][a]; }
      let x0 = mix(vec4f(s[0], s[2], s[4], s[6]), vec4f(s[1], s[3], s[5], s[7]), f.x);
      let dx = vec4f(s[1] - s[0], s[3] - s[2], s[5] - s[4], s[7] - s[6]);
      let y0 = mix(x0.xz, x0.yw, f.y);
      let dy = x0.yw - x0.xz;
      let dxy = mix(dx.xz, dx.yw, f.y);
      v[a] = mix(y0.x, y0.y, f.z);
      C[a] = vec3f(mix(dxy.x, dxy.y, f.z), mix(dy.x, dy.y, f.z), y0.y - y0.x) / P.h;
    }
  } else {
    for (var a = 0u; a < 3u; a++) {
      let q = local - face_offset(a);
      let b = vec3i(floor(q - 0.5));
      let f = q - vec3f(b);
      var w = quad(f);
      var u = 0.0;
      var r = vec3f(0.0);
      for (var k = 0; k < 3; k++) {
        for (var j = 0; j < 3; j++) {
          for (var i = 0; i < 3; i++) {
            let s = w[i].x * w[j].y * w[k].z * near[patch_at(b + vec3i(i, j, k))][a];
            u += s;
            r += s * (vec3f(f32(i), f32(j), f32(k)) - f);
          }
        }
      }
      v[a] = u;
      C[a] = r * 4.0 / P.h;
    }
  }

  if (kind == STEAM) {
    // A parcel of steam: a bubble while under water, then a puff that goes
    // where the air goes.
    let i = at(vec3i(clamp(g, vec3f(0.0), vec3f(P.n) - 1.0)));
    let wet = smoothstep(0.2, 0.6, grid[slot(CELL, i)].x);
    let wobble = vec3f(sin(P.time * 23.0 + seed_of(p.tag) * 40.0), 0.0, cos(P.time * 19.0 + seed_of(p.tag) * 90.0)) * 0.22;
    let want = mix(grid[slot(WIND, i)].xyz + vec3f(0.0, 0.25, 0.0), v + vec3f(0.0, 0.95, 0.0) + wobble, wet);
    p.v += (want - p.v) * min(1.0, 14.0 * P.dt);
    p.x = clamp(p.x + P.dt * p.v, vec3f(edge), hi);
    particles[n] = p;
    return;
  }

  // The tank has no lid: a drop thrown that high just falls back.
  if (p.x.y > tank().y - 1.5 * P.h) { v.y = min(p.v.y, 0.0) - P.gravity * P.dt; }
  // Nothing may cross more than three cells in a step.
  let speed = length(v);
  let limit = 3.0 * P.h / P.dt;
  if (speed > limit) { v *= limit / speed; }
  // A gradient steeper than this turns a drop's own motion back on itself: a
  // lone one could hang in the air while gravity winds it up like a spring.
  let steep = 0.5 / P.dt;
  for (var a = 0u; a < 3u; a++) { C[a] = clamp(C[a], vec3f(-steep), vec3f(steep)); }
  // Second-order step along the curve the gradient describes.
  let bend = 0.5 * P.dt * vec3f(dot(C[0], v), dot(C[1], v), dot(C[2], v));
  p.x += P.dt * (v + bend);
  if (P.breeze == 1u) {
    // Wind catches drops, and drops only: water in a cell of its own size.
    let c = at(vec3i(clamp(g, vec3f(0.0), vec3f(P.n) - 1.0)));
    let lone = 1.0 - smoothstep(0.2, 0.5, grid[slot(CELL, c)].w);
    v += (grid[slot(WIND, c)].xyz - v) * lone * min(1.4 * P.dt, 0.5);
  }
  p.v = v;
  let home = at(vec3i(clamp(g, vec3f(0.0), vec3f(P.n) - 1.0)));
  if (P.syrup == 1u && kind != SAND && kind != JELLY) {
    // Oil and water in one cell are drops of one in the other, too small to
    // see here, and the lighter drops rise through the heavier liquid. By how
    // much each differs from the mix: that way no volume goes anywhere.
    let mix_ = grid[slot(FLOW, home)].w;
    let mine = P.materials[kind].rho;
    let full = smoothstep(0.5, 0.9, grid[slot(CELL, home)].w);
    p.x.y += P.dt * clamp((mix_ - mine) * 1.0, -0.5, 0.5) * full;
  }

  if (kind == SAND || kind == JELLY) {
    // Elastic shape change, volume left out: pressure looks after that.
    let mat = P.materials[kind];
    let F = transpose(C) * P.dt + mat3x3f(1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0);
    let s0 = unpack2x16float(p.d.y);
    let s1 = unpack2x16float(p.d.z);
    let s2 = unpack2x16float(p.d.w);
    let B0 = mat3x3f(1.0 + s0.x, s1.y, s2.x, s1.y, 1.0 + s0.y, s2.y, s2.x, s2.y, 1.0 + s1.x);
    let B = F * B0 * transpose(F);
    var d = vec3f(B[0].x, B[1].y, B[2].z);
    var o = vec3f(B[0].y, B[0].z, B[1].z);
    let det = d.x * (d.y * d.z - o.z * o.z) - o.x * (o.x * d.z - o.z * o.y) + o.y * (o.x * o.z - d.y * o.y);
    // Sand forgets changes of volume; jelly remembers being stretched.
    let keep_ = select(1.0, clamp(det, 1.0, 2.5), kind == JELLY);
    let unitv = pow(max(det, 1e-6) / keep_, -1.0 / 3.0);
    d *= unitv;
    o *= unitv;
    let squeeze = max(grid[slot(PUSH, home)].w * P.h / P.dt, 0.0);
    // Sand grips by how hard its grains press on each other. Water between
    // them carries its own share of the load and gives no grip.
    var grip = squeeze;
    if (kind == SAND) {
      let c = vec3i(clamp(g, vec3f(0.0), vec3f(P.n) - 1.0));
      let table = grid[slot(MIST, at(vec3i(c.x, -1, c.z)))].x;
      let deep = max(table * P.h - p.x.y, 0.0);
      // The top layer is lighter than a cell can show; count its own weight.
      let top = 0.4 * P.gravity * P.h * select(1.0, 0.375, deep > 0.0);
      grip = max(squeeze - P.gravity * deep, 0.0) + top;
    }
    let mean = (d.x + d.y + d.z) / 3.0;
    let dev = d - mean;
    let bent = sqrt(dot(dev, dev) + 2.0 * dot(o, o));
    // Jelly gives way beyond about half as long again. That also keeps the
    // stored shape one that can exist: any more than 1.22 and one of its three
    // stretches could turn negative, which no real thing can do.
    var most = 1.05 * mean;
    if (kind == SAND) { most = min(most, mat.friction * grip / mat.shear); }
    if (bent > most) {
      let keep = most / bent;
      d = mean + dev * keep;
      o *= keep;
    }
    if (!(det > 1e-3 && det < 1e3)) { d = vec3f(1.0); o = vec3f(0.0); }
    d = clamp(d, vec3f(0.05), vec3f(8.0));
    p.d.y = halves(d.xy - 1.0);
    p.d.z = halves(vec2f(d.z - 1.0, o.x));
    p.d.w = halves(o.yz);
    // Tiles are slippery for water and ice, not for sand or jelly.
    if (p.x.y < 0.75 * P.h) {
      let along = vec3f(p.v.x, 0.0, p.v.z);
      p.v -= along * min(1.0, 0.8 * grip / P.h * P.dt / max(length(along), 1e-4));
    }
  } else if (kind == WATER || kind == OIL) {
    let slow = 1.0 - smoothstep(0.02, 0.12, length(v));
    p.v *= 1.0 - P.rest * P.dt * slow;
  }

  let m = unpack2x16float(p.d.x).y;
  p.c = vec4u(halves(C[0].xy), halves(vec2f(C[0].z, C[1].x)),
              halves(C[1].yz), halves(C[2].xy));
  p.d.x = halves(vec2f(C[2].z, m));

  // Out of anything solid it slipped into.
  let cell = at(vec3i(clamp(p.x / P.h, vec3f(0.0), vec3f(P.n) - 1.0)));
  if (grid[slot(CELL, cell)].y - grid[slot(CELL, cell)].z > 0.02) {
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u) { continue; }
      let r = p.x - S.b[b].pos;
      if (dot(r, r) > S.b[b].radius * S.b[b].radius) { continue; }
      let s = shape_distance(S.b[b].shape, S.b[b].dims, unturn(S.b[b].rot, r));
      if (s.w < 0.0) {
        let out = turn(S.b[b].rot, s.xyz);
        p.x -= out * max(s.w, -0.5 * P.h);
        let rel = dot(p.v - S.b[b].vel - cross(S.b[b].spin, r), out);
        if (rel < 0.0) {
          p.v -= out * rel;
          // What the particle gains, the body pays. (Things much lighter than
          // water pay less, or every splash would send them flying.)
          let j = out * rel * mass_of(p) / S.b[b].mass * S.b[b].density / (S.b[b].density + 0.25);
          let t = cross(r, j) / S.b[b].radius;
          for (var a = 0u; a < 3u; a++) {
            atomicAdd(&sums[BODY_SLOTS * b + a], i32(round(j[a] * FP)));
            atomicAdd(&sums[BODY_SLOTS * b + 3u + a], i32(round(t[a] * FP)));
          }
        }
      }
    }
  }
  p.x = clamp(p.x, vec3f(edge), hi);
  particles[n] = p;
}

// What is under the cursor? Walks the ray through the tank once per frame.
@compute @workgroup_size(1)
fn find_pick() {
  if (P.tool_mode == 0u) { S.pick = Pick(vec3f(0.0), -1, 0.0, 0u, 0u, 0u); return; }
  if (P.tool_mode == 1u && P.tool_start == 0u && S.pick.body >= 0) { return; }
  let inv = 1.0 / P.tool_rd;
  let a = -P.tool_ro * inv;
  let b = (tank() - P.tool_ro) * inv;
  let t0 = max(max(min(a.x, b.x), min(a.y, b.y)), max(min(a.z, b.z), 0.0));
  let t1 = min(max(a.x, b.x), min(max(a.y, b.y), max(a.z, b.z)));
  S.pick.hit = 0u;
  S.pick.body = -1;
  if (t0 >= t1) { return; }
  // Bodies, by distance.
  var near = t1;
  var who = -1;
  for (var o = 0u; o < P.body_count; o++) {
    if (S.b[o].shape == 0u) { continue; }
    let r = S.b[o].pos - P.tool_ro;
    let along = dot(r, P.tool_rd);
    let big = S.b[o].radius;
    let miss = dot(r, r) - along * along;
    if (miss > big * big) { continue; }
    let half = sqrt(big * big - miss);
    var t = max(along - half, t0);
    for (var k = 0; k < 90 && t < min(along + half, near); k++) {
      let d = body_distance(o, P.tool_ro + P.tool_rd * t);
      if (d < 0.002) { near = t; who = i32(o); break; }
      t += max(d, 0.001);
    }
  }
  // Grabbing, heating and freezing reach a body through water. Everything else
  // stops at what is in front.
  let reach = who >= 0 && (P.tool_mode == 2u || P.tool_mode == 3u);
  if (P.tool_mode == 1u && who >= 0) {
    let x = P.tool_ro + P.tool_rd * near;
    S.pick = Pick(x, who, near + dot(S.b[who].pos - x, P.tool_rd), 1u, 0u, 0u);
    return;
  }
  for (var t = t0 + 1e-3; t < near; t += 0.4 * P.h) {
    let x = P.tool_ro + P.tool_rd * t;
    let c = clamp(vec3i(x / P.h), vec3i(0), vec3i(P.n) - 1);
    if (grid[slot(CELL, at(c))].w > 0.45) {
      if (select(grid[slot(CELL, at(c))].x, 0.0, reach) + grid[slot(CELL, at(c))].z < 0.2) { continue; }
      S.pick = Pick(x, -1, t, 1u, 0u, 0u);
      return;
    }
  }
  if (who >= 0) { S.pick = Pick(P.tool_ro + P.tool_rd * near, who, near, 1u, 0u, 0u); return; }
  // Nothing in the way: the floor or a wall.
  S.pick = Pick(P.tool_ro + P.tool_rd * t1, -1, t1, 2u, 0u, 0u);
}
