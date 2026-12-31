// Now and then, put the particles themselves in block order too, so that
// neighbours in the tank are neighbours in memory.
@group(0) @binding(1) var<storage, read_write> particles: array<Particle>;
@group(0) @binding(10) var<storage, read_write> order: array<u32>;
@group(0) @binding(11) var<storage, read_write> spare: array<Particle>;

@compute @workgroup_size(64)
fn tidy(@builtin(global_invocation_id) id: vec3u) {
  if (id.x < P.count) { spare[id.x] = particles[order[id.x]]; }
}
@compute @workgroup_size(64)
fn tidy_back(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= P.count) { return; }
  particles[id.x] = spare[id.x];
  order[id.x] = id.x;
}
