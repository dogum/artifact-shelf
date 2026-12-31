// Bits too small for the smooth surfaces to hold: spray, crumbs, bubbles.
// They are picked out here and drawn one by one.
@group(0) @binding(1) var<storage, read> particles: array<Particle>;
@group(0) @binding(2) var shapes: texture_3d<f32>;
@group(0) @binding(4) var smp: sampler;
@group(0) @binding(20) var<storage, read> crest: array<vec4f>;
@group(0) @binding(21) var<storage, read_write> taps: array<atomic<i32>>;
struct Bit { x: vec3f, size: f32, v: vec3f, kind: f32 }
@group(0) @binding(24) var<storage, read_write> bits: array<Bit>;
@group(0) @binding(25) var<storage, read_write> todo: array<atomic<u32>, 8>;  // draw call, then count

const MOST: u32 = 24000u;

@compute @workgroup_size(1)
fn loose_clear() {
  atomicStore(&todo[0], 4u);
  atomicStore(&todo[1], 0u);
  atomicStore(&todo[2], 0u);
  atomicStore(&todo[3], 0u);
}
@compute @workgroup_size(64)
fn loose(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= P.count) { return; }
  let p = particles[id.x];
  let kind = kind_of(p.tag);
  if (kind == GONE) { return; }
  let s = textureSampleLevel(shapes, smp, p.x / tank(), 0.0);
  var size = 0.0;
  if (kind == STEAM) {
    if (s.x > -0.2) { return; }
    size = 0.004 + 0.006 * seed_of(p.tag);
  } else {
    // How far outside the drawn surface it is.
    var out = s.x;
    if (kind == ICE) { out = min(s.x, s.y); }
    if (out < 0.35) { return; }
    size = mix(0.0012, 0.0036, smoothstep(0.35, 1.6, out)) * (0.6 + 0.8 * seed_of(p.tag));
    // About to land? Tap the ripple sheet there.
    if (kind == WATER && p.v.y < -0.5) {
      let c = min(vec2u(p.x.xz / P.h), P.n.xz - 1u);
      let top = crest[c.x + P.n.x * c.y];
      let drop = p.x.y / P.h - top.x;
      if (top.w > 0.5 && drop > 0.0 && drop < 1.0) {
        let q = min(vec2u(p.x.xz / tank().xz * vec2f(512.0, 288.0)), vec2u(511u, 287u));
        let a = i32(clamp(p.v.y, -3.0, 0.0) * 0.05 * 4096.0);
        for (var k = 0u; k < 9u; k++) {
          let o = min(q + vec2u(k % 3u, k / 3u), vec2u(511u, 287u));
          atomicAdd(&taps[o.x + 512u * o.y], a);
        }
      }
    }
  }
  let n = atomicAdd(&todo[1], 1u);
  if (n >= MOST) { return; }
  bits[n] = Bit(p.x, size, p.v, f32(kind));
}
@compute @workgroup_size(1)
fn loose_close() {
  // Each bit is drawn as several smaller ones.
  atomicStore(&todo[1], 6u * min(atomicLoad(&todo[1]), MOST));
}
