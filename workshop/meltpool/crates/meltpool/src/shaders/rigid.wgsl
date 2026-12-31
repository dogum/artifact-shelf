// Rigid things: steel, wood, and ice.
//
// Ice is a pile of rigid grains held together by bonds. Grains that are still
// joined move as one. The force each bond carries is worked out every step,
// and a bond that carries too much lets go, which loads its neighbours more:
// that is how a crack runs.

// How many workgroups the ice list needs.
@group(0) @binding(12) var<storage, read_write> ice_size: vec4u;

const FPP: f32 = 2048.0;        // whole pieces: big sums, coarser step

fn add(i: u32, v: f32) { atomicAdd(&sums[i], i32(round(v * FPB))); }
fn pull_out(i: u32) -> f32 { return f32(atomicExchange(&sums[i], 0)) / FPB; }

// Sums over a grain are kept in whole numbers, and a big piece of ice can run
// past what 32 bits hold: the total wraps round, and the ice comes out with
// nonsense for weight or balance. So big grains add up in smaller units.
fn unit_of(g: u32) -> f32 { return 1.0 / (1.0 + grains[g].mass / 2048.0); }
fn turn_unit(g: u32) -> f32 {
  let across = grains[g].size / P.h;
  return 1024.0 / (1.0 + grains[g].mass * across * across / 1e5);
}

fn body_distance(b: u32, x: vec3f) -> f32 {
  let q = unturn(S.b[b].rot, x - S.b[b].pos);
  return shape_far(S.b[b].shape, S.b[b].dims, q);
}

// Wind on a body, felt at seven places. Air weighs 0.0012 of what water does.
fn blow_on(b: u32) {
  let e = shape_box(S.b[b].shape, S.b[b].dims);
  // Broadside areas of the box around it.
  let broad = 4.0 * vec3f(e.y * e.z, e.x * e.z, e.x * e.y);
  for (var k = 0u; k < 7u; k++) {
    var o = vec3f(0.0);
    if (k > 0u) { o[(k - 1u) / 2u] = select(-0.6, 0.6, k % 2u == 0u) * e[(k - 1u) / 2u]; }
    let r = turn(S.b[b].rot, o);
    let c = vec3i((S.b[b].pos + r) / P.h);
    if (any(c < vec3i(0)) || any(c >= vec3i(P.n))) { continue; }
    let i = at(c);
    if (grid[slot(CELL, i)].x > 0.3) { continue; }
    // Inside it the air stands still; look just upwind of it.
    var wind = vec3f(0.0);
    for (var a = 0; a < 6; a++) {
      var n = vec3f(0.0);
      n[a / 2] = select(-1.0, 1.0, a % 2 == 0);
      let q = c + vec3i(round(n * (abs(dot(turn(S.b[b].rot, e), n)) / P.h + 1.5)));
      if (any(q < vec3i(0)) || any(q >= vec3i(P.n))) { continue; }
      let w = grid[slot(WIND, at(q))].xyz;
      if (dot(w, w) > dot(wind, wind)) { wind = w; }
    }
    let rel = wind - S.b[b].vel - cross(S.b[b].spin, r);
    let speed = length(rel);
    if (speed < 0.05) { continue; }
    // A plate is pushed along its own normal, so each side counts by itself.
    let l = unturn(S.b[b].rot, rel);
    let push = turn(S.b[b].rot, broad * l * abs(l)) * 0.5 * 0.0012 * 1.2 / 7.0;
    let j = push * P.dt / (P.h * P.h * P.h);
    S.b[b].vel += j / S.b[b].mass;
    S.b[b].spin += spin_response(b, cross(r, j));
  }
}

// Gravity and the cursor, before anything has had its say.
@compute @workgroup_size(1)
fn begin_bodies() {
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    if (S.b[b].hold == 1u) { S.b[b].vel = vec3f(0.0); S.b[b].spin = vec3f(0.0); continue; }
    if (P.breeze == 1u) { blow_on(b); }
    var vel = S.b[b].vel;
    vel.y -= P.gravity * P.dt;
    if (P.tool_mode == 1u && S.pick.body == i32(b)) {
      let depth = S.pick.depth;
      let goal = P.tool_ro + P.tool_rd * depth;
      let pull = (goal - S.b[b].pos) * 170.0 - vel * 20.0 + vec3f(0.0, P.gravity, 0.0);
      vel += P.dt * pull * min(1.0, 150.0 / max(length(pull), 1e-3));
      S.b[b].spin *= 1.0 - 3.0 * P.dt;
    }
    S.b[b].vel = vel;
  }
}

@compute @workgroup_size(64)
fn begin_grains(@builtin(global_invocation_id) id: vec3u) {
  if (id.x == 0u || id.x >= MAX_GRAINS || grains[id.x].mass < 1e-3) { return; }
  var v = grains[id.x].vel;
  v.y -= P.gravity * P.dt;
  if (P.tool_mode == 1u && S.pick.hit == 1u && S.pick.body < 0) {
    let r = grains[id.x].pos - S.pick.pos;
    let near = exp(-dot(r, r) / (P.tool_radius * P.tool_radius)) * min(1.0, 14.0 * P.dt);
    v += (P.tool_turn * S.pick.depth + P.tool_rd * P.tool_power - v) * near;
  }
  grains[id.x].vel = v;
}

fn moved(g: u32, x: vec3f) -> vec3f {
  return grains[g].pos + turn(grains[g].dq, x - grains[g].prev);
}

// Ice onto the grid: how much room it takes and how fast it is moving there.
@compute @workgroup_size(64)
fn ice_splat(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= atomicLoad(&ice_list[3])) { return; }
  let n = atomicLoad(&ice_list[4u + id.x]);
  let g = grain_of(particles[n].tag);
  let x = clamp(moved(g, particles[n].x), vec3f(0.001 * P.h), tank() - 0.001 * P.h);
  particles[n].x = x;
  let vol = mass_of(particles[n]) / P.materials[kind_of(particles[n].tag)].rho;
  let q = x / P.h;
  let start = FLOW_SUMS * slots();
  let v = grains[g].vel;
  let w = grains[g].spin;
  let o = grains[g].pos;
  for (var a = 0u; a < 4u; a++) {
    let s = q - face_offset(a);
    let b = vec3i(floor(s));
    let f = s - floor(s);
    for (var k = 0u; k < 8u; k++) {
      let c = fold(b + unit(k), a);
      let i = start + ICE_SUMS * at(c);
      let wt = tri(f, unit(k)) * vol * FP;
      if (a == 3u) {
        atomicAdd(&acc[i + 6u], i32(round(wt)));
        atomicMax(&acc[i + 7u], i32(g));
      } else {
        let u = v + cross(w, (vec3f(c) + face_offset(a)) * P.h - o);
        atomicAdd(&acc[i + 2u * a], i32(round(wt)));
        atomicAdd(&acc[i + 2u * a + 1u], i32(round(wt * u[a])));
      }
    }
  }
}

// Pressure on each bit of ice, summed into its grain, and where the piece it
// belongs to touches the tank.
@compute @workgroup_size(64)
fn ice_feel(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= atomicLoad(&ice_list[3])) { return; }
  let n = atomicLoad(&ice_list[4u + id.x]);
  let p = particles[n];
  let g = grain_of(p.tag);
  let vol = mass_of(p) / P.materials[kind_of(p.tag)].rho;
  let q = p.x / P.h;
  var j = vec3f(0.0);
  for (var a = 0u; a < 3u; a++) {
    let s = q - face_offset(a);
    let b = vec3i(floor(s));
    let f = s - floor(s);
    for (var k = 0u; k < 8u; k++) {
      let c = fold(b + unit(k), a);
      let push = grid[slot(PUSH, at(c))];
      j[a] -= tri(f, unit(k)) * push[a];
      // Water gets in under ice that lies on the floor and lifts that part of
      // it too. The grid has no face there to say so.
      if (a == 1u && c.y == 0) {
        let g = P.gravity * P.dt;
        j.y += tri(f, unit(k)) * g * smoothstep(1.0, 3.0, push.w / max(g, 1e-6));
      }
    }
  }
  j *= vol;
  let r = p.x - 0.5 * tank();
  let inset = 0.25 * P.h;
  let s = PIECE_AT + PIECE_SLOTS * label(g) + 16u;
  for (var a = 0u; a < 3u; a++) {
    let deep = inset - min(p.x[a], tank()[a] - p.x[a]);
    if (deep <= 0.0) { continue; }
    piece(s + 5u * a, sign(r[a]));
    piece(s + 5u * a + 1u, r.x);
    piece(s + 5u * a + 2u, r.y);
    piece(s + 5u * a + 3u, r.z);
    // Only what is really in the wall is pushed out. Whatever froze flat on
    // the floor belongs there: lifting it let more run in below and freeze, and
    // the whole crust was jacked up into the air.
    piece(s + 5u * a + 4u, max(deep / P.h - 0.2, 0.0));
  }
  let t = cross(p.x - grains[g].pos, j);
  let i = GRAIN_AT + GRAIN_SLOTS * g + 12u;
  let unit = unit_of(g);
  for (var a = 0u; a < 3u; a++) {
    add(i + a, j[a] * unit);
    add(i + 3u + a, t[a] * unit);
  }
}

@compute @workgroup_size(4, 4, 4)
fn body_feel(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let push = grid[slot(PUSH, at(c))].xyz;
  if (all(push == vec3f(0.0))) { return; }
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u) { continue; }
    // Summed as change of speed, so heavy things do not overflow.
    let per = FP / S.b[b].mass;
    let far = S.b[b].radius + P.h;
    let m = (vec3f(c) + 0.5) * P.h - S.b[b].pos;
    if (dot(m, m) > far * far * 1.3) { continue; }
    for (var a = 0u; a < 3u; a++) {
      if (push[a] == 0.0) { continue; }
      let x = (vec3f(c) + face_offset(a)) * P.h;
      let s = clamp(0.5 - body_distance(b, x) / P.h, 0.0, 1.0);
      if (s <= 0.0) { continue; }
      var j = vec3f(0.0);
      j[a] = -s * push[a];
      let t = cross(x - S.b[b].pos, j);
      atomicAdd(&sums[BODY_SLOTS * b + a], i32(round(per * j[a])));
      for (var k = 0u; k < 3u; k++) { atomicAdd(&sums[BODY_SLOTS * b + 3u + k], i32(round(per * t[k] / S.b[b].radius))); }
    }
  }
}

fn lightness(b: u32) -> f32 { return select(1.0 / S.b[b].mass, 0.0, S.b[b].hold == 1u); }
fn spin_response(b: u32, t: vec3f) -> vec3f {
  if (S.b[b].hold == 1u) { return vec3f(0.0); }
  let q = S.b[b].rot;
  return turn(q, unturn(q, t) / S.b[b].inertia);
}
// How much a push at r, along n, changes the speed there.
fn yields(b: u32, r: vec3f, n: vec3f) -> f32 { return lightness(b) + dot(cross(spin_response(b, cross(r, n)), r), n); }

fn kick_body(b: u32, r: vec3f, j: vec3f) {
  S.b[b].vel += j * lightness(b);
  S.b[b].spin += spin_response(b, cross(r, j));
}

// Each body is felt out with points, some with a radius: (centre, radius).
// First its corners. Only if those miss, points all along its edges: that is
// how two crossed planks touch.
fn corner_count(shape: u32) -> u32 {
  switch shape {
    case 1u: { return 1u; }
    case 3u: { return 10u; }
    case 4u, 8u, 9u: { return 20u; }
    case 5u: { return 16u; }
    default: { return 8u; }
  }
}
fn edge_grid(d: vec3f) -> vec3u {
  let s = max(1.8 * min(d.x, min(d.y, d.z)), 0.25 * max(d.x, max(d.y, d.z)));
  return vec3u(clamp(ceil(2.0 * d / s) + 1.0, vec3f(2.0), vec3f(9.0)));
}
fn edge_count(b: u32) -> u32 {
  if (S.b[b].shape != 2u && S.b[b].shape != 7u) { return 0u; }
  let g = edge_grid(S.b[b].dims);
  return g.x * g.y * g.z;
}
fn placed(b: u32, q: vec3f, r: f32) -> vec4f { return vec4f(S.b[b].pos + turn(S.b[b].rot, q), r); }
fn edge_point(b: u32, k: u32) -> vec4f {
  let d = S.b[b].dims;
  let n = edge_grid(d);
  let c = vec3u(k % n.x, (k / n.x) % n.y, k / (n.x * n.y));
  // Corners are done, the inside does not matter.
  let ends = (c == vec3u(0u)) | (c == n - 1u);
  if (all(ends) || !any(ends) || (S.b[b].shape == 7u && c.y == n.y - 1u && !(ends.x || ends.z))) { return vec4f(0.0, 0.0, 0.0, -1.0); }
  return placed(b, (2.0 * vec3f(c) / vec3f(n - 1u) - 1.0) * d, 0.0);
}
fn corner(b: u32, k: u32) -> vec4f {
  let d = S.b[b].dims;
  let shape = S.b[b].shape;
  if (shape == 1u) { return vec4f(S.b[b].pos, d.x); }
  if (shape == 3u) {
    let a = f32(k) * 0.2 * PI;
    return placed(b, vec3f(cos(a), 0.0, sin(a)) * d.x, d.y);
  }
  if (shape == 2u || shape == 7u) {
    return placed(b, select(-d, d, vec3<bool>((k & 1u) == 1u, (k & 2u) == 2u, (k & 4u) == 4u)), 0.0);
  }
  if (shape == 6u) {
    let a = f32(k % 3u) * 2.0 * PI / 3.0;
    var q = vec3f(cos(a) * d.x, 0.0, sin(a) * d.x);
    if (k >= 6u) { q = vec3f(0.0, select(-0.37, 0.37, k == 7u) * d.x, 0.0); }
    else if (k >= 3u) { q *= 0.6; }
    return placed(b, q, 0.0);
  }
  let n = select(10u, 8u, shape == 5u);
  let a = f32(k % n) * 2.0 * PI / f32(n);
  return placed(b, vec3f(cos(a) * d.x, select(-d.y, d.y, k >= n), sin(a) * d.x), 0.0);
}

// Everything that touches, found once per step, then worked out together over
// several rounds. Each contact remembers what it has given so far, so it can
// take some back: that is what lets a stack stand still.
struct Contact {
  x: vec3f, a: u32,
  n: vec3f, b: i32,        // out of b, towards a; -1 for the room
  slid: vec3f, given: f32,
  goal: f32, pad0: f32, pad1: f32, pad2: f32,
}
const MOST_CONTACTS: u32 = 250u;
var<workgroup> touch: array<Contact, 250>;
var<private> touches: u32;

fn speed_at(b: u32, x: vec3f) -> vec3f { return S.b[b].vel + cross(S.b[b].spin, x - S.b[b].pos); }
fn note(a: u32, b: i32, x: vec3f, n: vec3f, depth: f32, bounce: f32) {
  if (touches >= MOST_CONTACTS) { return; }
  var rel = speed_at(a, x);
  if (b >= 0) { rel -= speed_at(u32(b), x); }
  let vn = dot(rel, n);
  let push = min(0.2 * max(depth - 0.05 * P.h, 0.0) / P.dt, 0.6);
  touch[touches] = Contact(x, a, n, b, vec3f(0.0), 0.0, max(select(0.0, -bounce * vn, vn < -0.5), push), 0.0, 0.0, 0.0);
  touches++;
}
fn press_on(i: u32) {
  let c = touch[i];
  let ra = c.x - S.b[c.a].pos;
  var rel = speed_at(c.a, c.x);
  var ease = yields(c.a, ra, c.n);
  var rb = vec3f(0.0);
  if (c.b >= 0) {
    rb = c.x - S.b[c.b].pos;
    rel -= speed_at(u32(c.b), c.x);
    ease += yields(u32(c.b), rb, c.n);
  }
  if (ease <= 0.0) { return; }
  let given = max(c.given + (c.goal - dot(rel, c.n)) / ease, 0.0);
  var j = (given - c.given) * c.n;
  // Rubbing: against whatever sliding is left, up to a share of the push.
  let slide = rel - dot(rel, c.n) * c.n;
  let sl = length(slide);
  var slid = c.slid;
  if (sl > 1e-5) {
    let t = slide / sl;
    var give_ = yields(c.a, ra, t);
    if (c.b >= 0) { give_ += yields(u32(c.b), rb, t); }
    slid -= t * sl / give_;
  }
  let most = 0.45 * given;
  let much = length(slid);
  if (much > most) { slid *= most / max(much, 1e-9); }
  j += slid - c.slid;
  touch[i].given = given;
  touch[i].slid = slid;
  kick_body(c.a, ra, j);
  if (c.b >= 0) { kick_body(u32(c.b), rb, -j); }
}
// A body on a hinge, or locked in place, to the room or to another body. Hold
// the two points together, keep the two axes in line, and let the motor turn
// what is left.
fn hang(b: u32, rounds: f32) {
  let hold = S.b[b].hold;
  if (hold < 2u) { return; }
  let mate = S.b[b].mate;
  var far = S.b[b].pivot;
  var axis = S.b[b].axis;
  var rb = vec3f(0.0);
  var speed = vec3f(0.0);
  var whirl = vec3f(0.0);
  var o = 0u;
  if (mate >= 0) {
    o = u32(mate);
    if (S.b[o].shape == 0u) { S.b[b].hold = 0u; return; }
    rb = turn(S.b[o].rot, far);
    far = S.b[o].pos + rb;
    axis = turn(S.b[o].rot, axis);
    speed = S.b[o].vel + cross(S.b[o].spin, rb);
    whirl = S.b[o].spin;
  }
  let ra = turn(S.b[b].rot, S.b[b].arm);
  // The point.
  var K = mat3x3f();
  for (var k = 0u; k < 3u; k++) {
    var e = vec3f(0.0);
    e[k] = 1.0;
    K[k] = e * lightness(b) + cross(spin_response(b, cross(ra, e)), ra);
    if (mate >= 0) { K[k] += e * lightness(o) + cross(spin_response(o, cross(rb, e)), rb); }
  }
  let gap = S.b[b].pos + ra - far;
  let dv = S.b[b].vel + cross(S.b[b].spin, ra) - speed + gap * (0.2 / P.dt);
  let j = -(inverse3(K) * dv);
  kick_body(b, ra, j);
  if (mate >= 0) { kick_body(o, rb, -j); whirl = S.b[o].spin; }
  // The axis: no turning but about it.
  let mine = turn(S.b[b].rot, S.b[b].axle);
  let lean = cross(mine, axis);
  let t1 = normalize(select(cross(axis, vec3f(1.0, 0.0, 0.0)), cross(axis, vec3f(0.0, 1.0, 0.0)), abs(axis.x) > 0.7));
  let t2 = cross(axis, t1);
  for (var k = 0; k < 3; k++) {
    var t = axis;
    var want = 0.0;
    var most = 1e9;
    if (k == 0) { t = t1; } else if (k == 1) { t = t2; }
    if (k < 2) { want = dot(lean, t) * 0.2 / P.dt; }
    else if (hold == 3u) { want = -clamp(S.b[b].twist * 0.2 / P.dt, -2.0, 2.0); }
    else if (S.b[b].torque > 0.0) { want = S.b[b].motor; most = S.b[b].torque * P.dt / rounds; }
    else { continue; }
    var ease = dot(spin_response(b, t), t);
    if (mate >= 0) { ease += dot(spin_response(o, t), t); }
    if (ease <= 0.0) { continue; }
    let l = clamp((want - dot(S.b[b].spin - whirl, t)) / ease, -most, most) * t;
    S.b[b].spin += spin_response(b, l);
    if (mate >= 0) { S.b[o].spin -= spin_response(o, l); whirl = S.b[o].spin; }
  }
}
// Hung from the room only turning about the axis is left. Keep exactly that
// part of the motion, so a pendulum neither gains nor loses by rounding.
fn hang_true(b: u32) {
  if (S.b[b].hold != 2u || S.b[b].mate >= 0) { return; }
  let n = S.b[b].axis;
  let r = -turn(S.b[b].rot, S.b[b].arm);
  let I = turn(S.b[b].rot, S.b[b].inertia * unturn(S.b[b].rot, n));
  let out = cross(n, r);
  let whole = dot(I, n) + S.b[b].mass * dot(out, out);
  let l = dot(turn(S.b[b].rot, S.b[b].inertia * unturn(S.b[b].rot, S.b[b].spin)), n) + S.b[b].mass * dot(cross(r, S.b[b].vel), n);
  S.b[b].spin = n * l / whole;
  S.b[b].vel = cross(S.b[b].spin, r);
}

// Take in the pressure, sort out contacts, move.
@compute @workgroup_size(1)
fn move_bodies() {
  var hung = false;
  for (var b = 0u; b < P.body_count; b++) {
    var s: array<f32, 6>;
    for (var k = 0u; k < 6u; k++) { s[k] = f32(atomicExchange(&sums[BODY_SLOTS * b + k], 0)) / FP; }
    if (S.b[b].shape == 0u || S.b[b].hold == 1u) { continue; }
    S.b[b].vel += vec3f(s[0], s[1], s[2]);
    S.b[b].spin += spin_response(b, vec3f(s[3], s[4], s[5]) * S.b[b].mass * S.b[b].radius);
    hung = hung || S.b[b].hold >= 2u;
    hang_true(b);
  }
  let hi = tank();
  touches = 0u;
  for (var a = 0u; a < P.body_count; a++) {
    if (S.b[a].shape == 0u) { continue; }
    let still = S.b[a].hold == 1u;
    let ra = S.b[a].radius;
    if (!still && (any(S.b[a].pos - ra < vec3f(0.0)) || any(S.b[a].pos + ra > hi))) {
      let count = corner_count(S.b[a].shape);
      for (var k = 0u; k < count; k++) {
        let s = corner(a, k);
        for (var ax = 0u; ax < 3u; ax++) {
          var n = vec3f(0.0);
          n[ax] = 1.0;
          let below = s.w - s[ax];
          if (below > 0.0) { note(a, -1, s.xyz - n * s.w, n, below, 0.15); }
          let above = s[ax] + s.w - hi[ax];
          if (above > 0.0) { note(a, -1, s.xyz + n * s.w, -n, above, 0.15); }
        }
      }
    }
    for (var o = a + 1u; o < P.body_count; o++) {
      if (S.b[o].shape == 0u || (still && S.b[o].hold == 1u)) { continue; }
      if ((S.b[a].hold >= 2u && S.b[a].mate == i32(o)) || (S.b[o].hold >= 2u && S.b[o].mate == i32(a))) { continue; }
      let d = S.b[o].pos - S.b[a].pos;
      let reach = ra + S.b[o].radius;
      if (dot(d, d) >= reach * reach) { continue; }
      // Corners of one in the other and the other way round, then the same for
      // points along the edges if that was too little.
      var found = 0;
      let round_ = S.b[a].shape == 1u || S.b[o].shape == 1u;
      for (var part = 0; part < 4; part++) {
        if (part == 2 && (found >= 3 || round_)) { break; }
        let me = select(o, a, part % 2 == 0);
        let you = select(a, o, part % 2 == 0);
        let count = select(edge_count(me), corner_count(S.b[me].shape), part < 2);
        for (var k = 0u; k < count; k++) {
          if (part >= 2 && found >= 4 * part) { break; }
          var s: vec4f;
          if (part < 2) { s = corner(me, k); } else { s = edge_point(me, k); }
          let l = unturn(S.b[you].rot, s.xyz - S.b[you].pos);
          let far = S.b[you].radius + s.w;
          if (s.w < 0.0 || dot(l, l) > far * far) { continue; }
          let q = shape_distance(S.b[you].shape, S.b[you].dims, l);
          if (q.w >= s.w) { continue; }
          let n = turn(S.b[you].rot, q.xyz);
          note(me, i32(you), s.xyz - n * s.w, n, s.w - q.w, 0.2);
          found++;
        }
      }
    }
  }
  const ROUNDS = 10;
  for (var round_ = 0; round_ < ROUNDS; round_++) {
    if (hung) { for (var b = 0u; b < P.body_count; b++) { if (S.b[b].shape != 0u) { hang(b, f32(ROUNDS)); } } }
    for (var i = 0u; i < touches; i++) { press_on(i); }
  }
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u || S.b[b].hold == 1u) { continue; }
    hang_true(b);
    if (S.b[b].hold >= 2u) {
      var whirl = vec3f(0.0);
      var axis = S.b[b].axis;
      if (S.b[b].mate >= 0) { whirl = S.b[u32(S.b[b].mate)].spin; axis = turn(S.b[u32(S.b[b].mate)].rot, axis); }
      S.b[b].twist += dot(S.b[b].spin - whirl, axis) * P.dt;
    }
    S.b[b].rot = spun(S.b[b].rot, S.b[b].spin, P.dt);
    if (S.b[b].hold == 2u && S.b[b].mate < 0) {
      S.b[b].pos = S.b[b].pivot - turn(S.b[b].rot, S.b[b].arm);
    } else {
      S.b[b].pos += P.dt * S.b[b].vel;
      S.b[b].spin *= 1.0 - 0.05 * P.dt;
    }
  }
}

// Water caught where a face is mostly solid goes along with the solid. What
// that costs is handed to the solid on its next step.
@compute @workgroup_size(4, 4, 4)
fn drag_faces(@builtin(global_invocation_id) id: vec3u) {
  if (any(id > P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let part = grid[slot(SOLID, i)];
  if (all(part.xyz < vec3f(0.4))) { return; }
  var u = grid[slot(FLOW, i)];
  var g = u32(part.w);
  // A grain must outweigh the water it leads, or the two fling each other
  // about; and it can only lead water that is right beside it.
  var lead = 0.0;
  if (g > 0u) {
    let r = length((vec3f(c) + 0.5) * P.h - grains[g].pos);
    lead = smoothstep(2.0, 14.0, grains[g].mass) * (1.0 - smoothstep(1.0, 1.4, r / (grains[g].size + 0.75 * P.h)));
  }
  let xy = u32(grid[slot(BLEND, i)].w);
  let room = vec3f(f32(xy % 1024u), f32(xy / 1024u), grid[slot(GIVE, i)].w) / 512.0;
  for (var a = 0u; a < 3u; a++) {
    var k = smoothstep(0.4, 0.9, part[a]);
    if (k <= 0.0) { continue; }
    let x = (vec3f(c) + face_offset(a)) * P.h;
    var v = u[a];
    var owner = 0;
    if (lead > 0.0) {
      v = (grains[g].vel + cross(grains[g].spin, x - grains[g].pos))[a];
      owner = i32(g);
    }
    for (var b = 0u; b < P.body_count; b++) {
      if (S.b[b].shape == 0u) { continue; }
      let r = x - S.b[b].pos;
      let far = S.b[b].radius + P.h;
      if (dot(r, r) > far * far) { continue; }
      if (body_distance(b, x) < 0.3 * P.h) {
        v = (S.b[b].vel + cross(S.b[b].spin, r))[a];
        owner = -1 - i32(b);
      }
    }
    var o = vec3i(0);
    o[a] = 1;
    let rho = 0.5 * (u.w + grid[slot(FLOW, at(c - o))].w);
    if (owner >= 0) { k *= lead; }
    let change = (v - u[a]) * k;
    u[a] += change;
    var j = vec3f(0.0);
    j[a] = -change * room[a] * (1.0 - part[a]) * rho;
    if (owner > 0) {
      let t = cross(x - grains[g].pos, j);
      let s = GRAIN_AT + GRAIN_SLOTS * g + 12u;
      let unit = unit_of(g);
      for (var m = 0u; m < 3u; m++) { add(s + m, j[m] * unit); add(s + 3u + m, t[m] * unit); }
    } else if (owner < 0) {
      let b = u32(-1 - owner);
      let per = FP / S.b[b].mass;
      let t = cross(x - S.b[b].pos, j) / S.b[b].radius;
      for (var m = 0u; m < 3u; m++) {
        atomicAdd(&sums[BODY_SLOTS * b + m], i32(round(per * j[m])));
        atomicAdd(&sums[BODY_SLOTS * b + 3u + m], i32(round(per * t[m])));
      }
    }
  }
  grid[slot(FLOW, i)] = u;
}

fn inverse_inertia(g: u32, t: vec3f) -> vec3f {
  let a = grains[g].i0;
  let b = grains[g].i1;
  return vec3f(a.x * t.x + a.w * t.y + b.x * t.z, a.w * t.x + a.y * t.y + b.y * t.z, b.x * t.x + b.y * t.y + a.z * t.z);
}
fn label(g: u32) -> u32 { return u32(atomicLoad(&sums[LABEL_AT + g])); }
fn piece(i: u32, v: f32) { atomicAdd(&sums[i], i32(round(v * FPP))); }

// Each grain takes its own share of the pressure, then reports to its piece.
@compute @workgroup_size(64)
fn grain_free(@builtin(global_invocation_id) id: vec3u) {
  let g = id.x;
  if (g == 0u || g >= MAX_GRAINS) { return; }
  let i = GRAIN_AT + GRAIN_SLOTS * g + 12u;
  let j = vec3f(pull_out(i), pull_out(i + 1u), pull_out(i + 2u)) / unit_of(g);
  let t = vec3f(pull_out(i + 3u), pull_out(i + 4u), pull_out(i + 5u)) / unit_of(g);
  let m = grains[g].mass;
  if (m < 1e-3) { return; }
  let v = grains[g].vel + j / m;
  var w = grains[g].spin + inverse_inertia(g, t);
  // Water slows whatever spins in it. Pressure alone does not, and splinters
  // were left whirling.
  let c = clamp(vec3i(grains[g].pos / P.h), vec3i(0), vec3i(P.n) - 1);
  if (grid[slot(CELL, at(c))].x > 0.3) { w *= 1.0 - min(0.4 * length(w) * P.dt, 0.5); }
  grains[g].vel = v;
  grains[g].spin = w;
  let r = grains[g].pos - 0.5 * tank();
  let s = PIECE_AT + PIECE_SLOTS * label(g);
  // The grain's own inertia, near enough a ball's, plus its place in the piece.
  let own = 0.4 * m * grains[g].size * grains[g].size;
  let l = m * cross(r, v) + own * w;
  piece(s, m);
  for (var a = 0u; a < 3u; a++) {
    piece(s + 1u + a, m * r[a]);
    piece(s + 4u + a, m * v[a]);
    piece(s + 7u + a, l[a]);
    piece(s + 10u + a, m * r[a] * r[a] + 0.5 * own);
  }
  piece(s + 13u, m * r.x * r.y);
  piece(s + 14u, m * r.x * r.z);
  piece(s + 15u, m * r.y * r.z);
}

// A body frozen into a piece counts as part of it.
@compute @workgroup_size(1)
fn grip_free() {
  for (var b = 0u; b < P.body_count; b++) {
    let g = u32(S.b[b].grip);
    if (g == 0u || S.b[b].shape == 0u || grains[g].mass < 1e-3) { S.b[b].grip = 0.0; continue; }
    let m = S.b[b].mass;
    let v = S.b[b].vel;
    let r = S.b[b].pos - 0.5 * tank();
    let q = S.b[b].rot;
    var I = mat3x3f();
    for (var a = 0u; a < 3u; a++) {
      var e = vec3f(0.0);
      e[a] = 1.0;
      I[a] = turn(q, unturn(q, e) * S.b[b].inertia);
    }
    let half = 0.5 * (I[0].x + I[1].y + I[2].z);
    let l = m * cross(r, v) + I * S.b[b].spin;
    let s = PIECE_AT + PIECE_SLOTS * label(g);
    piece(s, m);
    for (var a = 0u; a < 3u; a++) {
      piece(s + 1u + a, m * r[a]);
      piece(s + 4u + a, m * v[a]);
      piece(s + 7u + a, l[a]);
      piece(s + 10u + a, m * r[a] * r[a] + half - I[a][a]);
    }
    piece(s + 13u, m * r.x * r.y - I[0].y);
    piece(s + 14u, m * r.x * r.z - I[0].z);
    piece(s + 15u, m * r.y * r.z - I[1].z);
  }
}
// It then moves with the piece. What that takes goes through the grain it is
// frozen to, and if it takes too much, it comes loose.
@compute @workgroup_size(1)
fn grip_take() {
  for (var b = 0u; b < P.body_count; b++) {
    let g = u32(S.b[b].grip);
    if (g == 0u) { continue; }
    let r = label(g);
    if (grains[r].cmass <= 0.0) { continue; }
    let arm = S.b[b].pos - grains[r].cpos;
    let w = grains[r].cspin + grains[r].twist;
    let v = grains[r].cvel + grains[r].kick + cross(w, arm);
    let j = S.b[b].mass * (grains[r].cvel + cross(grains[r].cspin, arm) - S.b[b].vel);
    grains[g].need += j;
    S.b[b].pos += P.dt * (v - S.b[b].vel);
    S.b[b].rot = spun(S.b[b].rot, w - S.b[b].spin, P.dt);
    S.b[b].vel = v;
    S.b[b].spin = w;
    let load = length(j) / max(S.b[b].grip_area, 1.0) * P.h / P.dt;
    if (load > P.glue * select(1.0, 6.0, grains[g].rock > 0.5) * grains[g].held) { S.b[b].grip = 0.0; }
  }
}

fn inverse3(m: mat3x3f) -> mat3x3f {
  let a = cross(m[1], m[2]);
  let b = cross(m[2], m[0]);
  let c = cross(m[0], m[1]);
  return transpose(mat3x3f(a, b, c)) * (1.0 / max(dot(m[0], a), 1e-9));
}

@compute @workgroup_size(64)
fn piece_solve(@builtin(global_invocation_id) id: vec3u) {
  let g = id.x;
  if (g == 0u || g >= MAX_GRAINS) { return; }
  var s: array<f32, 16>;
  for (var k = 0u; k < 16u; k++) { s[k] = take_piece(g, k); }
  let m = s[0];
  if (m < 1e-2) { grains[g].cmass = 0.0; return; }
  let x = vec3f(s[1], s[2], s[3]) / m;
  let v = vec3f(s[4], s[5], s[6]) / m;
  let l = vec3f(s[7], s[8], s[9]) - m * cross(x, v);
  let xx = s[10] - m * x.x * x.x;
  let yy = s[11] - m * x.y * x.y;
  let zz = s[12] - m * x.z * x.z;
  let xy = s[13] - m * x.x * x.y;
  let xz = s[14] - m * x.x * x.z;
  let yz = s[15] - m * x.y * x.z;
  let J = inverse3(mat3x3f(yy + zz, -xy, -xz, -xy, xx + zz, -yz, -xz, -yz, xx + yy));
  let w = J * l;
  grains[g].cpos = x + 0.5 * tank();
  grains[g].cmass = m;
  grains[g].cvel = v;
  grains[g].cspin = w;

  // Walls push back at the middle of wherever they are touched.
  var at_: array<vec3f, 3>;
  var deep = vec3f(0.0);
  var side = vec3f(0.0);
  for (var a = 0u; a < 3u; a++) {
    let n = take_piece(g, 16u + 5u * a);
    let sum = vec3f(take_piece(g, 17u + 5u * a), take_piece(g, 18u + 5u * a), take_piece(g, 19u + 5u * a));
    let d = take_piece(g, 20u + 5u * a);
    if (abs(n) < 0.5) { continue; }
    side[a] = -sign(n);
    at_[a] = sum / abs(n) - x;
    deep[a] = d / abs(n) * P.h;
  }
  var v1 = v;
  var w1 = w;
  for (var round_ = 0; round_ < 3; round_++) {
    for (var a = 0u; a < 3u; a++) {
      if (side[a] == 0.0) { continue; }
      var n = vec3f(0.0);
      n[a] = side[a];
      let r = at_[a];
      let u = v1 + cross(w1, r);
      let want = min(0.2 * deep[a] / P.dt, 0.1);
      let un = dot(u, n);
      if (un >= want) { continue; }
      let jn = (want - un * select(1.0, 1.15, un < -0.5)) / (1.0 / m + dot(cross(J * cross(r, n), r), n));
      var j = jn * n;
      let slide = u - un * n;
      let sl = length(slide);
      if (sl > 1e-4) {
        let t = slide / sl;
        j -= t * min(select(0.08, 0.6, grains[g].rock > 0.5) * jn, sl / (1.0 / m + dot(cross(J * cross(r, t), r), t)));
      }
      v1 += j / m;
      w1 += J * cross(r, j);
    }
  }
  grains[g].kick = v1 - v;
  grains[g].twist = w1 - w;
}
fn take_piece(g: u32, k: u32) -> f32 { return f32(atomicExchange(&sums[PIECE_AT + PIECE_SLOTS * g + k], 0)) / FPP; }

// The bonds a scene starts with, then the welds made since. Each grain has a
// few places for welds to grains with a lower number.
const NO_BOND: u32 = 0xffffffffu;
fn bond_slot(i: u32) -> u32 {
  if (i < P.bond_count) { return i; }
  let k = i - P.bond_count;
  return select(NO_BOND, MAX_BONDS + k, k < WELDS);
}
// Ice and rock hold on to what they set around. Counted here: how many cells of
// the piece that has hold of a body touch it, and the heaviest grain that does.
fn hold_on(g: u32, x: vec3f) {
  for (var b = 0u; b < P.body_count; b++) {
    if (S.b[b].shape == 0u || S.b[b].hold != 0u) { continue; }
    let far = S.b[b].radius + P.h;
    let r = x - S.b[b].pos;
    if (dot(r, r) > far * far || body_distance(b, x) > 0.7 * P.h) { continue; }
    let old = u32(S.b[b].grip);
    let mine = old > 0u && label(old) == label(g);
    // What was solid before does not stick, or a crate would freeze to any floe.
    if (!mine && (old > 0u || grains[g].rested > 0.3)) { continue; }
    atomicAdd(&sums[BODY_SLOTS * b + 6u], 1);
    atomicMax(&sums[BODY_SLOTS * b + 7u], i32((u32(clamp(grains[g].mass, 0.0, 1000.0) * 1000.0) << 10u) | g));
  }
}
@compute @workgroup_size(1)
fn grip_bodies() {
  for (var b = 0u; b < P.body_count; b++) {
    let cells = atomicExchange(&sums[BODY_SLOTS * b + 6u], 0);
    let best = u32(atomicExchange(&sums[BODY_SLOTS * b + 7u], 0));
    let g = best & 1023u;
    // Warm steel melts its way out. A few degrees only melt a film too thin to
    // matter, a millimetre or so.
    let warm = S.b[b].exchange > 0.0 && S.b[b].temp > select(3.0, 0.8 * ROCK_MELTS, grains[g].rock > 0.5);
    let on = cells > 0 && !warm && S.b[b].hold == 0u;
    S.b[b].grip = select(0.0, f32(g), on);
    S.b[b].grip_area = f32(cells);
  }
}

// Things that go solid side by side grow together. Things that were solid
// already do not, or broken ice would mend itself.
@compute @workgroup_size(4, 4, 4)
fn weld(@builtin(global_invocation_id) id: vec3u) {
  if (any(id >= P.n)) { return; }
  let c = vec3i(id);
  let i = at(c);
  let g = u32(grid[slot(SOLID, i)].w);
  if (g == 0u || grid[slot(CELL, i)].z < 0.3 || grains[g].mass < 0.05) { return; }
  hold_on(g, (vec3f(c) + 0.5) * P.h);
  for (var a = 0u; a < 3u; a++) {
    var o = vec3i(0);
    o[a] = 1;
    if (c[a] + 1 >= i32(P.n[a])) { continue; }
    let j = at(c + o);
    let q = u32(grid[slot(SOLID, j)].w);
    if (q == 0u || q == g || grid[slot(CELL, j)].z < 0.3 || grains[q].mass < 0.05) { continue; }
    if ((grains[q].rock > 0.5) != (grains[g].rock > 0.5)) { continue; }
    if (min(grains[g].rested, grains[q].rested) > 0.3) { continue; }
    // Really side by side, and not a number left behind by another?
    let far = distance(grains[g].pos, grains[q].pos);
    if (far > 1.3 * (grains[g].size + grains[q].size) + P.h) { continue; }
    let lo = min(g, q);
    let hi_ = max(g, q);
    let n = MAX_BONDS + WELDS_EACH * hi_ + lo % WELDS_EACH;
    let had = bonds[n];
    if (had.strength > 0.0 && (had.a != lo || had.b != hi_)) { continue; }
    let across = min(grains[g].size, grains[q].size) / P.h;
    bonds[n] = Bond(lo, hi_, max(1.6 * across * across, 1.0), select(1.0, 6.0, grains[g].rock > 0.5));
  }
}

// To move with its piece, a grain needs momentum it did not get from the
// water. Only its bonds can supply that.
@compute @workgroup_size(64)
fn grain_need(@builtin(global_invocation_id) id: vec3u) {
  let g = id.x;
  if (g == 0u || g >= MAX_GRAINS || grains[g].mass < 1e-3) { return; }
  let r = label(g);
  let v = grains[r].cvel + cross(grains[r].cspin, grains[g].pos - grains[r].cpos);
  grains[g].need = grains[g].mass * (v - grains[g].vel);
}

@compute @workgroup_size(64)
fn bond_pull(@builtin(global_invocation_id) id: vec3u) {
  let n = bond_slot(id.x);
  if (n == NO_BOND) { return; }
  let b = bonds[n];
  if (b.strength <= 0.0) { return; }
  let i = GRAIN_AT + GRAIN_SLOTS * b.a + 12u;
  let j = GRAIN_AT + GRAIN_SLOTS * b.b + 12u;
  for (var a = 0u; a < 3u; a++) {
    add(i + a, b.area * grains[b.b].phi[a]);
    add(j + a, b.area * grains[b.a].phi[a]);
  }
  add(i + 3u, b.area);
  add(j + 3u, b.area);
}

@compute @workgroup_size(64)
fn grain_relax(@builtin(global_invocation_id) id: vec3u) {
  let g = id.x;
  if (g == 0u || g >= MAX_GRAINS) { return; }
  let i = GRAIN_AT + GRAIN_SLOTS * g + 12u;
  let near = vec3f(pull_out(i), pull_out(i + 1u), pull_out(i + 2u));
  let k = pull_out(i + 3u);
  if (k < 1e-4) { grains[g].phi = vec3f(0.0); return; }
  grains[g].phi = (near + grains[g].need) / k * 0.98;
}

@compute @workgroup_size(64)
fn bond_break(@builtin(global_invocation_id) id: vec3u) {
  let n = bond_slot(id.x);
  if (n == NO_BOND) { return; }
  let b = bonds[n];
  if (b.strength <= 0.0) { return; }
  // Momentum per step through the bond, as a stress over water density.
  let load = length(grains[b.a].phi - grains[b.b].phi) * P.h / P.dt;
  let melted = min(grains[b.a].held, grains[b.b].held);
  if (load > P.glue * b.strength * melted) {
    bonds[n].strength = 0.0;
    atomicAdd(&sums[SNAPS_AT], 1);
  }
}

@compute @workgroup_size(64)
fn grain_move(@builtin(global_invocation_id) id: vec3u) {
  let g = id.x;
  if (g == 0u || g >= MAX_GRAINS) { return; }
  if (grains[g].mass < 1e-3) {
    grains[g].prev = grains[g].pos;
    grains[g].dq = vec4f(0.0, 0.0, 0.0, 1.0);
    return;
  }
  let r = label(g);
  if (grains[r].cmass > 0.0) {
    let spin = grains[r].cspin + grains[r].twist;
    grains[g].vel = grains[r].cvel + grains[r].kick + cross(spin, grains[g].pos - grains[r].cpos);
    grains[g].spin = spin;
  }
  // Splinters can be flicked, but not shot.
  let fast = length(grains[g].vel);
  if (fast > 9.0) { grains[g].vel *= 9.0 / fast; }
  let whirl = length(grains[g].spin);
  if (whirl > 25.0) { grains[g].spin *= 25.0 / whirl; }
  let w = grains[g].spin;
  grains[g].prev = grains[g].pos;
  grains[g].dq = spun(vec4f(0.0, 0.0, 0.0, 1.0), w, P.dt);
  grains[g].rot = normalize(spun(grains[g].rot, w, P.dt));
  // Turn about the piece's middle, so joined grains never drift apart.
  let away = grains[g].anchor - grains[g].pos;
  if (grains[r].cmass > 0.0) {
    let c = grains[r].cpos;
    let v = grains[r].cvel + grains[r].kick;
    let s = max(length(v) / 9.0, 1.0);
    grains[g].pos = c + P.dt * v / s + turn(grains[g].dq, grains[g].pos - c);
  } else {
    grains[g].pos += P.dt * grains[g].vel;
  }
  grains[g].anchor = grains[g].pos + turn(grains[g].dq, away);
}

@compute @workgroup_size(64)
fn ice_move(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= atomicLoad(&ice_list[3])) { return; }
  let n = atomicLoad(&ice_list[4u + id.x]);
  let g = grain_of(particles[n].tag);
  let x = clamp(moved(g, particles[n].x), vec3f(0.001 * P.h), tank() - 0.001 * P.h);
  particles[n].x = x;
  particles[n].v = grains[g].vel + cross(grains[g].spin, x - grains[g].pos);
}

@compute @workgroup_size(64)
fn grain_settle(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= MAX_GRAINS) { return; }
  grains[id.x].prev = grains[id.x].pos;
  grains[id.x].dq = vec4f(0.0, 0.0, 0.0, 1.0);
}

// ---- once per frame, after melting and freezing ---------------------------

@compute @workgroup_size(1)
fn list_clear() {
  atomicStore(&ice_list[3], 0u);
}
@compute @workgroup_size(64)
fn list_ice(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= P.count) { return; }
  let p = particles[id.x];
  if (!is_hard(kind_of(p.tag))) { return; }
  let n = atomicAdd(&ice_list[3], 1u);
  atomicStore(&ice_list[4u + n], id.x);
  // What the grain weighs and where its weight sits, from what is left of it.
  let g = grain_of(p.tag);
  let m = mass_of(p) * unit_of(g);
  let r = (p.x - grains[g].pos) / P.h;
  let w = mass_of(p) * turn_unit(g);
  let i = GRAIN_AT + GRAIN_SLOTS * g;
  add(i, m);
  for (var a = 0u; a < 3u; a++) {
    add(i + 1u + a, m * r[a]);
    atomicAdd(&sums[i + 4u + a], i32(round(w * r[a] * r[a])));
  }
  atomicAdd(&sums[i + 7u], i32(round(w * r.x * r.y)));
  atomicAdd(&sums[i + 8u], i32(round(w * r.x * r.z)));
  atomicAdd(&sums[i + 9u], i32(round(w * r.y * r.z)));
  if (kind_of(p.tag) == ROCK) {
    add(i + 10u, m * clamp((p.h - ROCK_SOFT) / (ROCK_LIQUID - ROCK_SOFT), 0.0, 1.0));
    add(i + 11u, m);
  } else {
    add(i + 10u, m * clamp(p.h / FUSION, 0.0, 1.0));
  }
}
@compute @workgroup_size(1)
fn list_close() {
  ice_size = vec4u((atomicLoad(&ice_list[3]) + 63u) / 64u, 1u, 1u, 0u);
}

@compute @workgroup_size(64)
fn grain_weigh(@builtin(global_invocation_id) id: vec3u) {
  let g = id.x;
  if (g >= MAX_GRAINS) { return; }
  let i = GRAIN_AT + GRAIN_SLOTS * g;
  var s: array<f32, 12>;
  // The same units as list_ice used: mass and size are still last frame's.
  let units = vec2f(FPB * unit_of(g), turn_unit(g));
  for (var k = 0u; k < 12u; k++) { s[k] = f32(atomicExchange(&sums[i + k], 0)) / select(units.x, units.y, k >= 4u && k < 10u); }
  atomicStore(&sums[LABEL_AT + g], i32(g));
  let m = s[0];
  // Has it grown since last time?
  grains[g].rested = select(grains[g].rested + P.frame_dt, 0.0, m > 1.0002 * grains[g].mass);
  grains[g].mass = m;
  if (m < 1e-3) {
    grains[g].pos = 0.5 * tank();
    grains[g].vel = vec3f(0.0);
    grains[g].spin = vec3f(0.0);
    grains[g].held = 0.0;
    grains[g].size = 0.0;
    return;
  }
  let h2 = P.h * P.h;
  let d = vec3f(s[1], s[2], s[3]) / m;
  let own = m * h2 / 24.0;
  let xx = max(s[4] - m * d.x * d.x, 0.0) * h2 + own;
  let yy = max(s[5] - m * d.y * d.y, 0.0) * h2 + own;
  let zz = max(s[6] - m * d.z * d.z, 0.0) * h2 + own;
  let xy = (s[7] - m * d.x * d.y) * h2;
  let xz = (s[8] - m * d.x * d.z) * h2;
  let yz = (s[9] - m * d.y * d.z) * h2;
  let I = mat3x3f(yy + zz, -xy, -xz, -xy, xx + zz, -yz, -xz, -yz, xx + yy);
  let J = inverse3(I);
  grains[g].i0 = vec4f(J[0].x, J[1].y, J[2].z, J[0].y);
  grains[g].i1 = vec4f(J[0].z, J[1].z, 0.0, 0.0);
  let shift = d * P.h;
  grains[g].vel += cross(grains[g].spin, shift);
  grains[g].pos += shift;
  grains[g].prev = grains[g].pos;
  grains[g].size = sqrt(5.0 / 3.0 * (xx + yy + zz) / m);
  grains[g].rock = select(0.0, 1.0, s[11] > 0.5 * m);
  // Bonds weaken as the ice around them turns to slush.
  grains[g].held = 1.0 - 0.8 * s[10] / m;
  if (atomicExchange(&sums[i + CUT], 0) != 0) { grains[g].held = 0.0; }
}

// Which grains are still joined? Pass the lowest number along every bond, and
// skip ahead, until nothing changes.
@compute @workgroup_size(64)
fn join_bonds(@builtin(global_invocation_id) id: vec3u) {
  let n = bond_slot(id.x);
  if (n == NO_BOND) { return; }
  let b = bonds[n];
  if (b.strength <= 0.0) { return; }
  if (grains[b.a].mass < 1e-3 || grains[b.b].mass < 1e-3) { bonds[n].strength = 0.0; return; }
  let la = atomicLoad(&sums[LABEL_AT + b.a]);
  let lb = atomicLoad(&sums[LABEL_AT + b.b]);
  let l = min(la, lb);
  atomicMin(&sums[LABEL_AT + b.a], l);
  atomicMin(&sums[LABEL_AT + b.b], l);
  atomicMin(&sums[LABEL_AT + u32(la)], l);
  atomicMin(&sums[LABEL_AT + u32(lb)], l);
}
@compute @workgroup_size(64)
fn join_skip(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= MAX_GRAINS) { return; }
  let l = atomicLoad(&sums[LABEL_AT + id.x]);
  atomicMin(&sums[LABEL_AT + id.x], atomicLoad(&sums[LABEL_AT + u32(l)]));
}
