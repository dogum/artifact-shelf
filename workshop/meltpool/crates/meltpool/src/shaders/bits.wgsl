// Draws the loose bits as little shaded balls, stretched along their path.
struct Bit { x: vec3f, size: f32, v: vec3f, kind: f32 }
@group(0) @binding(24) var<storage, read> bits: array<Bit>;
@group(0) @binding(6) var picture: texture_2d<f32>;

struct Dot {
  @builtin(position) at_: vec4f,
  @location(0) uv: vec2f,
  @location(1) world: vec3f,
  @location(2) @interpolate(flat) kind: u32,
  @location(3) @interpolate(flat) z: f32,
  @location(4) @interpolate(flat) fade: f32,
  @location(5) @interpolate(flat) plain: f32,
}

// Where a straight look has to cross a flat surface to reach a point beyond
// it, when light bends there.
fn crossing(near: f32, far: f32, side: f32) -> f32 {
  var l = side * near / max(near + far * 0.75, 1e-4);
  for (var k = 0; k < 4; k++) {
    let a = l / sqrt(l * l + near * near);
    let b = (side - l) / sqrt((side - l) * (side - l) + far * far);
    let da = near * near / pow(l * l + near * near, 1.5);
    let db = far * far / pow((side - l) * (side - l) + far * far, 1.5);
    l -= (a - 1.333 * b) / (da + 1.333 * db);
    l = clamp(l, 0.0, side);
  }
  return l;
}

@vertex
fn bit_vs(@builtin(vertex_index) i: u32, @builtin(instance_index) n: u32) -> Dot {
  // One particle stands for a pinch of spray: one or two real drops and a
  // haze of tiny ones, scattered over the room it takes up.
  var b = bits[n / 6u];
  let which = n % 6u;
  let wet = u32(b.kind) != STEAM;
  let pick = vec3f(f32(which) * 7.7 + 1.0, fract(b.size * 7919.0) * 53.0, 4.0);
  if (wet || which > 0u) {
    let o = vec3f(hash3(pick), hash3(pick + 11.0), hash3(pick + 23.0)) - 0.5;
    b.x += o * P.h * 1.1;
    let s = hash3(pick + 37.0);
    b.size *= select(0.4 + 0.5 * s, 0.25 + 1.05 * s * s * s, wet);
  }
  var o: Dot;
  o.at_ = vec4f(0.0, 0.0, 2.0, 1.0);
  if (!wet && which > 2u) { return o; }
  var x = b.x;
  var size = b.size;
  o.fade = 1.0;
  o.plain = 0.0;
  if (u32(b.kind) == STEAM) {
    // A bubble, seen through the side of the pool or through its surface.
    let size3 = tank();
    let d = b.x - E.pos;
    let inv = 1.0 / d;
    let mn = min(-E.pos * inv, (size3 - E.pos) * inv);
    let t = max(mn.x, max(mn.y, mn.z));
    var axis = 1u;
    var plane = 1.12;
    if (mn.x == t) { axis = 0u; plane = select(size3.x, 0.0, d.x > 0.0); }
    else if (mn.z == t) { axis = 2u; plane = select(size3.z, 0.0, d.z > 0.0); }
    let near = abs(plane - E.pos[axis]);
    let far = abs(b.x[axis] - plane);
    var flat_ = d;
    flat_[axis] = 0.0;
    let side = length(flat_);
    let l = crossing(near, far, side);
    var s = E.pos + flat_ / max(side, 1e-5) * l;
    s[axis] = plane;
    // Is anything in the way inside the water?
    let back = normalize(s - b.x);
    let dist = length(s - b.x);
    let hit = body_hit(b.x, back, dist);
    if (hit.body >= 0) { return o; }
    let f = follow(b.x, back, WATER, dist, 0.02);
    if (f.hit && f.t < dist - 0.12) { return o; }
    let reach = length(d);
    x = E.pos + normalize(s - E.pos) * reach;
    o.fade = exp(-dist * 0.35);
  }
  let r = x - E.pos;
  let z = dot(r, E.ahead);
  if (z < 0.05) { return o; }
  let p = vec2f(dot(r, E.right), dot(r, E.up));
  let v = vec2f(dot(b.v, E.right), dot(b.v, E.up)) * 0.0016;
  let long = min(length(v), 3.0 * b.size + 0.002);
  let along = select(vec2f(1.0, 0.0), v / max(length(v), 1e-6), long > 1e-4);
  let uv = vec2f(f32(i & 1u), f32(i >> 1u)) * 2.0 - 1.0;
  // Too small for a pixel: draw it as one pixel, but fainter.
  let least = z * E.sharp * 0.8;
  if (size < least) { o.fade *= max(size * size / (least * least), 0.08); size = least; }
  // How many pixels across: a drop too small to show its shading gets none.
  o.plain = 1.0 - smoothstep(2.0, 5.0, size / (z * E.sharp));
  let q = p + along * uv.x * (size + long) + vec2f(-along.y, along.x) * uv.y * size;
  o.at_ = vec4f(q.x / (E.zoom * E.aspect), q.y / E.zoom + E.lift * z, 0.5 * z, z);
  o.uv = uv;
  o.world = b.x;
  o.kind = u32(b.kind);
  o.z = z - size;
  return o;
}

fn film(c: vec3f) -> vec3f {
  // Bright colours give way to white a little, as on film.
  let l = dot(c, vec3f(0.3, 0.55, 0.15));
  let x = mix(c, vec3f(l), 0.03 * smoothstep(0.5, 6.0, l)) * 0.95;
  let y = (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
  return pow(clamp(y, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.12));
}

@fragment
fn bit_fs(v: Dot) -> @location(0) vec4f {
  let r2 = dot(v.uv, v.uv);
  if (r2 > 1.0) { discard; }
  let soft = smoothstep(1.0, 0.75, r2);
  if (v.kind != STEAM) {
    let q = vec2i(v.at_.xy / E.full * E.small);
    if (textureLoad(picture, clamp(q, vec2i(0), vec2i(E.small) - 1), 0).a < v.z - 0.02) { discard; }
  }
  let n = normalize(E.right * v.uv.x + E.up * v.uv.y - E.ahead * sqrt(1.0 - r2));
  let rd = normalize(v.world - E.pos);
  let up = 0.5 + 0.5 * n.y;
  let rim = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
  let shine = smoothstep(0.93, 0.985, dot(reflect(rd, n), LIGHT));
  if (v.kind == STEAM) {
    let c = vec3f(0.55, 0.85, 0.92) * (0.25 + 0.75 * up) + shine * 2.0;
    return vec4f(film(c), clamp(0.16 + 0.85 * rim + shine, 0.0, 1.0) * soft * v.fade);
  }
  if (v.kind == ICE) { return vec4f(film(vec3f(0.62, 0.72, 0.78) * (0.35 + 0.65 * up) + shine), 0.9 * soft * v.fade); }
  if (v.kind == SAND) { return vec4f(film(vec3f(0.62, 0.46, 0.27) * (0.3 + 0.7 * up)), soft * v.fade); }
  if (v.kind == JELLY) { return vec4f(film(vec3f(0.80, 0.10, 0.22) * (0.35 + 0.65 * up) + shine), 0.95 * soft * v.fade); }
  if (v.kind == LAVA) { return vec4f(film(glow(1120.0) * (0.7 + 0.3 * up)), soft * v.fade); }
  if (v.kind == ROCK) { return vec4f(film(vec3f(0.10, 0.09, 0.085) * (0.3 + 0.7 * up)), soft * v.fade); }
  if (v.kind == HONEY) { return vec4f(film(vec3f(0.95, 0.42, 0.04) * (0.35 + 0.65 * up) + shine), 0.95 * soft * v.fade); }
  if (v.kind == OIL) { return vec4f(film(vec3f(0.92, 0.72, 0.16) * (0.35 + 0.65 * up) + shine), 0.7 * soft * v.fade); }
  // A drop: dark at the top, bright at the bottom, because it is a lens.
  let c = mix(vec3f(0.55, 0.80, 0.86), vec3f(0.06, 0.12, 0.15), smoothstep(0.2, 0.9, up)) + shine * 4.0 + rim * vec3f(0.35, 0.5, 0.55);
  let small = 1.0 - r2;
  let shown = vec4f(film(c), clamp(0.40 + 0.6 * rim + shine, 0.0, 1.0) * soft);
  let speck = vec4f(0.70, 0.84, 0.88, 0.62 * small);
  return mix(shown, speck, v.plain) * vec4f(1.0, 1.0, 1.0, v.fade);
}
