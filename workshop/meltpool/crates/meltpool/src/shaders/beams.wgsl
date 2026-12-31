// Draws the net of light: on the floor, one colour at a time, and then as it
// passes four heights above the floor, in white. See knit.wgsl.

const NET: vec2u = vec2u(336u, 192u);
@group(0) @binding(26) var<storage, read> knots: array<vec4f>;

struct Beam {
  @builtin(position) at_: vec4f,
  @location(0) from_: vec2f,
  @location(1) power: f32,
  @location(2) @interpolate(flat) part: u32,
}

@vertex
fn beam_vs(@builtin(vertex_index) i: u32, @builtin(instance_index) part: u32) -> Beam {
  let size = tank();
  let uv = vec2f(f32(i % (NET.x + 1u)), f32(i / (NET.x + 1u))) / vec2f(NET);
  let plane = (uv * 1.7 - 0.35) * size.xz;
  let knot = knots[2u * i];
  var to = knot.xy;
  var y = 0.0;
  if (part < 3u) {
    // Colours part in proportion to how far the ray was bent.
    let calm = plane - LIGHT.xz / LIGHT.y * 0.74 * 1.1;
    to += (knot.xy - calm) * (f32(part) - 1.0) * 0.022;
  } else {
    let entry = knots[2u * i + 1u].xyz;
    y = f32(part - 2u) * SLICE;
    to = mix(knot.xy, entry.xy, clamp(y / max(entry.z, 0.05), 0.0, 1.0));
  }
  let p = floor_uv(to) * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0);
  return Beam(vec4f(p, 0.5, 1.0), plane, knot.z * step(knot.w, y), part);
}

@fragment
fn beam_fs(v: Beam) -> @location(0) vec4f {
  let a = dpdx(v.from_);
  let b = dpdy(v.from_);
  let dots = select(vec2f(512.0, 288.0), vec2f(1024.0, 576.0), v.part < 3u);
  let px = tank().xz * FLOOR_SPAN / dots;
  let bunch = min(abs(a.x * b.y - a.y * b.x) / (px.x * px.y), 14.0) * v.power;
  if (v.part >= 3u) { return vec4f(vec3f(bunch), 1.0); }
  return vec4f(select(0.0, bunch, v.part == 0u), select(0.0, bunch, v.part == 1u), select(0.0, bunch, v.part == 2u), 1.0);
}
