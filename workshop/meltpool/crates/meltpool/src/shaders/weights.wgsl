// How much of a particle each nearby point gets.

fn unit(k: u32) -> vec3i { return vec3i(i32(k & 1u), i32((k >> 1u) & 1u), i32(k >> 2u)); }
fn tri(f: vec3f, o: vec3i) -> f32 {
  let w = select(1.0 - f, f, o == vec3i(1));
  return w.x * w.y * w.z;
}

fn quad(f: vec3f) -> array<vec3f, 3> {
  let a = 1.5 - f;
  let b = f - 1.0;
  let c = f - 0.5;
  return array<vec3f, 3>(0.5 * a * a, 0.75 - b * b, 0.5 * c * c);
}
fn quad_slope(f: vec3f) -> array<vec3f, 3> {
  return array<vec3f, 3>(f - 1.5, 2.0 - 2.0 * f, f - 0.5);
}

