// Particles to grid: momentum, mass and volume, and the sideways push of
// sand and jelly.

struct Affine { x: vec3f, y: vec3f, z: vec3f, m: f32 }
fn affine_of(p: Particle) -> Affine {
  let a = unpack2x16float(p.c.x);
  let b = unpack2x16float(p.c.y);
  let c = unpack2x16float(p.c.z);
  let d = unpack2x16float(p.c.w);
  let e = unpack2x16float(p.d.x);
  return Affine(vec3f(a, b.x), vec3f(b.y, c), vec3f(d, e.x), e.y);
}

var<workgroup> pile: array<atomic<i32>, 3087>;   // PATCH * FLOW_SUMS
fn put(c: vec3i, k: u32, x: f32) { atomicAdd(&pile[FLOW_SUMS * patch_at(c) + k], i32(round(x * FP))); }

@compute @workgroup_size(64)
fn p2g(@builtin(workgroup_id) block: vec3u, @builtin(local_invocation_index) me: u32) {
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
    let c = corner + patch_cell(k);
    for (var j = 0u; j < FLOW_SUMS; j++) {
      let v = atomicLoad(&pile[FLOW_SUMS * k + j]);
      if (v != 0) { atomicAdd(&acc[FLOW_SUMS * at(fold(c, j / 2u)) + j], v); }
    }
  }
}

fn spread(p: Particle, corner: vec3f) {
  let kind = kind_of(p.tag);
  if (is_hard(kind) || kind >= STEAM) { return; }
  let c = affine_of(p);
  let g = p.x / P.h - corner;
  let vol = rest_volume(kind, c.m, p.h);

  // Volume, mass and thickness at cell centres.
  var syrup = 0.0;
  if (P.syrup == 1u) { syrup = vol * thickness(kind, p.h); }
  {
    let q = g - 0.5;
    let b = vec3i(floor(q));
    let f = q - floor(q);
    for (var k = 0u; k < 8u; k++) {
      let o = unit(k);
      let w = tri(f, o);
      put(b + o, 6u, w * vol);
      put(b + o, 7u, w * c.m);
      if (syrup > 0.0) { put(b + o, 8u, w * syrup); }
    }
  }
  if (kind != SAND && kind != JELLY) {
    for (var a = 0u; a < 3u; a++) {
      let q = g - face_offset(a);
      let b = vec3i(floor(q));
      let f = q - floor(q);
      var row = c.x;
      if (a == 1u) { row = c.y; } else if (a == 2u) { row = c.z; }
      for (var k = 0u; k < 8u; k++) {
        let o = unit(k);
        let w = tri(f, o) * c.m;
        put(b + o, 2u * a, w * (p.v[a] + dot(row, vec3f(o) - f) * P.h));
        put(b + o, 2u * a + 1u, w);
      }
    }
    return;
  }

  // Sand and jelly also push sideways. They use wider, smoother weights, so
  // that a grain crossing into the next cell feels no jolt.
  let mat = P.materials[kind];
  let s0 = unpack2x16float(p.d.y);
  let s1 = unpack2x16float(p.d.z);
  let s2 = unpack2x16float(p.d.w);
  let mean = (s0.x + s0.y + s1.x) / 3.0;
  var stiff = mat.shear;
  // Jelly also pulls back when it is stretched apart. (Pressure keeps it, and
  // everything else, from being squeezed.)
  var pull = 0.0;
  if (kind == JELLY) {
    let d = vec3f(1.0 + s0.x, 1.0 + s0.y, 1.0 + s1.x);
    let o = vec3f(s1.y, s2.x, s2.y);
    let det = d.x * (d.y * d.z - o.z * o.z) - o.x * (o.x * d.z - o.z * o.y) + o.y * (o.x * o.z - d.y * o.y);
    let j = sqrt(max(det, 0.05));
    stiff *= pow(j, -2.0 / 3.0);
    pull = mat.pull * clamp(j - 1.0, 0.0, 0.6) * j;
  }
  let k0 = -P.dt * vol / P.h;
  let force = array<vec3f, 3>(
    k0 * vec3f(stiff * (s0.x - mean) + pull, stiff * s1.y, stiff * s2.x),
    k0 * vec3f(stiff * s1.y, stiff * (s0.y - mean) + pull, stiff * s2.y),
    k0 * vec3f(stiff * s2.x, stiff * s2.y, stiff * (s1.x - mean) + pull));
  for (var a = 0u; a < 3u; a++) {
    let q = g - face_offset(a);
    let b = vec3i(floor(q - 0.5));
    let f = q - vec3f(b);
    var w = quad(f);
    var dw = quad_slope(f);
    var row = c.x;
    var push = force[0];
    if (a == 1u) { row = c.y; push = force[1]; } else if (a == 2u) { row = c.z; push = force[2]; }
    // A face that holds next to nothing must not be flung by a force that
    // belongs to its neighbours, so each kick is limited by the mass there.
    // Whatever that clips is given back evenly, or a scrap could push itself.
    var kick: array<f32, 27>;
    var left = 0.0;
    for (var m = 0; m < 27; m++) {
      let i = m % 3;
      let j = (m / 3) % 3;
      let k = m / 9;
      let slope = vec3f(dw[i].x * w[j].y * w[k].z, w[i].x * dw[j].y * w[k].z, w[i].x * w[j].y * dw[k].z);
      let most = w[i].x * w[j].y * w[k].z * c.m * 3.0;
      kick[m] = clamp(dot(push, slope), -most, most);
      left += kick[m];
    }
    for (var k = 0; k < 3; k++) {
      for (var j = 0; j < 3; j++) {
        for (var i = 0; i < 3; i++) {
          let wt = w[i].x * w[j].y * w[k].z;
          let o = vec3f(f32(i), f32(j), f32(k)) - f;
          let n = b + vec3i(i, j, k);
          put(n, 2u * a, wt * (c.m * (p.v[a] + dot(row, o) * P.h) - left) + kick[i + 3 * (j + 3 * k)]);
          put(n, 2u * a + 1u, wt * c.m);
        }
      }
    }
  }
}
