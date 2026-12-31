// Light on the pool floor. A fine net of rays from the main lamp is bent by
// the water; where the net bunches up on the floor it is bright, where it
// spreads out it is dim. The rays are followed once, then the net is drawn
// once for each colour, since water bends blue a little more than red, and
// again as it looks at a few heights above the floor, for walls and crates.

const NET: vec2u = vec2u(336u, 192u);
@group(0) @binding(26) var<storage, read_write> knots: array<vec4f>;   // two for each ray, see the end

@compute @workgroup_size(8, 8)
fn knit(@builtin(global_invocation_id) id: vec3u) {
  if (any(id.xy > NET)) { return; }
  let size = tank();
  // The net reaches past the walls, so that light slanting in from there is
  // right too. Out there the pool is taken to go on as its own mirror image:
  // the ray is folded back inside, and what it does is unfolded at the end.
  let plane = (vec2f(id.xy) / vec2f(NET) * 1.7 - 0.35) * size.xz;
  let top = min(size.y - 0.01, E.rim + 0.5);
  let start = plane + LIGHT.xz * ((top - E.rim) / LIGHT.y);
  let low = start < vec2f(0.0);
  let high = start > size.xz;
  var way = select(vec2f(1.0), vec2f(-1.0), low | high);
  var off = select(vec2f(0.0), 2.0 * size.xz, high);
  let inside = clamp((start - off) * way, vec2f(0.001), size.xz - 0.001);
  var x = vec3f(inside.x, top, inside.y);
  var d = vec3f(-LIGHT.x * way.x, -LIGHT.y, -LIGHT.z * way.y);
  var power = 1.0;
  var m = AIR;
  var entry = vec3f(off + way * x.xz, x.y);   // where it was last bent
  var stopped = 0.0;                          // height at which something blocked it
  for (var k = 0; k < 10; k++) {
    let fall = max(x.y / max(-d.y, 0.05), 0.0);
    let gx = select(-x.x, size.x - x.x, d.x > 0.0) / select(d.x, 1e-6, abs(d.x) < 1e-6);
    let gz = select(-x.z, size.z - x.z, d.z > 0.0) / select(d.z, 1e-6, abs(d.z) < 1e-6);
    let far = min(fall, max(min(gx, gz), 0.0));
    let solid = body_hit(x, d, far);
    let s = follow(x, d, m, solid.t, select(0.0, 0.06 * P.h, k > 0));
    x += d * s.t;
    if (!s.hit) {
      if (solid.body >= 0) { stopped = max(x.y, 0.001); x += d * max(fall - s.t, 0.0); break; }
      if (far >= fall - 1e-5) { break; }
      // A wall: carry on in the mirror image.
      if (gx < gz) {
        if (d.x > 0.0) { off.x += 2.0 * way.x * size.x; }
        way.x = -way.x;
        d.x = -d.x;
      } else {
        if (d.z > 0.0) { off.y += 2.0 * way.y * size.z; }
        way.y = -way.y;
        d.z = -d.z;
      }
      continue;
    }
    let now = medium_of(s.s);
    if (now == m) { x += d * 0.1 * P.h; continue; }
    if (now == LAVA || now == ROCK) { stopped = max(x.y, 0.001); x += d * max(fall - s.t, 0.0); break; }
    if (now == SAND) {
      // Sand on the floor is lit as if it were the floor. Sand higher up
      // throws a shadow.
      if (x.y > 0.45) { stopped = x.y; }
      x += d * max(fall - s.t, 0.0);
      break;
    }
    let by = channel(m, now);
    var n = normal_at(x, by, 1.0);
    if (by == 0u) { n = rippled(n, x); }
    if (dot(n, d) > 0.0) { n = -n; }
    var a = 1.0;
    var b = 1.0;
    if (m != AIR) { a = select(1.333, 1.31, m == ICE); }
    if (now != AIR) { b = select(1.333, 1.31, now == ICE); }
    if (m == OIL || m == HONEY) { a = 1.48; }
    if (now == OIL || now == HONEY) { b = 1.48; }
    let r = refract(d, n, a / b);
    if (dot(r, r) < 0.5) { d = reflect(d, n); } else { d = normalize(r); }
    if (now == ICE) { power *= 0.72; }
    if (now == JELLY) { power *= 0.3; }
    if (now == HONEY) { power *= 0.25; }
    if (now == OIL && m != HONEY) { power *= 0.7; }
    m = now;
    entry = vec3f(off + way * x.xz, x.y);
    x += d * 0.02 * P.h;
    if (d.y > -0.05) { power = 0.0; break; }
  }
  let k = 2u * (id.x + (NET.x + 1u) * id.y);
  knots[k] = vec4f(off + way * x.xz, power, stopped);
  knots[k + 1u] = vec4f(entry, 0.0);
}
