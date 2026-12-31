// Lists the particles block by block: count, add up, write down.
//
// Particles that are close in memory are nearly always in the same block, so
// each group of 64 first counts itself, and only one of them goes to the
// shared counter. Having all of them queue there was the slowest thing in the
// whole engine.

@group(0) @binding(1) var<storage, read_write> particles: array<Particle>;
@group(0) @binding(11) var<storage, read_write> home: array<u32>;   // block of each particle

const NOBODY: u32 = 0xffffffffu;
var<workgroup> seen: array<u32, 64>;
var<workgroup> claimed: array<u32, 64>;
var<workgroup> row: array<u32, 256>;

@compute @workgroup_size(64)
fn bin_clear(@builtin(global_invocation_id) id: vec3u) {
  let n = block_total();
  if (id.x < n) {
    atomicStore(&bins[id.x], 0u);
    atomicStore(&bins[n + id.x], 0u);
  }
}

@compute @workgroup_size(64)
fn bin_count(@builtin(global_invocation_id) id: vec3u, @builtin(local_invocation_index) me: u32) {
  var b = NOBODY;
  if (id.x < P.count) {
    let p = particles[id.x];
    b = select(block_of(p.x), block_total() - 1u, kind_of(p.tag) == GONE);
    home[id.x] = b;
  }
  seen[me] = b;
  workgroupBarrier();
  if (b == NOBODY) { return; }
  var n = 0u;
  for (var k = 0u; k < 64u; k++) {
    if (seen[k] != b) { continue; }
    if (k < me) { return; }   // someone before me speaks for this block
    n++;
  }
  atomicAdd(&bins[b], n);
}

// Running totals within each row of blocks, then across rows.
@compute @workgroup_size(256)
fn bin_rows(@builtin(workgroup_id) id: vec3u, @builtin(local_invocation_index) me: u32) {
  let n = block_total();
  let i = id.x * ROW + me;
  var had = 0u;
  if (i < n) { had = atomicLoad(&bins[i]); }
  row[me] = had;
  workgroupBarrier();
  var sum = 0u;
  for (var k = 0u; k < me; k++) { sum += row[k]; }
  if (i < n) { atomicStore(&bins[i], sum); }
  if (me == ROW - 1u) { atomicStore(&bins[2u * n + id.x], sum + had); }
}
@compute @workgroup_size(256)
fn bin_sum(@builtin(local_invocation_index) me: u32) {
  let n = block_total();
  let rows = (n + ROW - 1u) / ROW;
  var had = 0u;
  if (me < rows) { had = atomicLoad(&bins[2u * n + me]); }
  row[me] = had;
  workgroupBarrier();
  if (me >= rows) { return; }
  var sum = 0u;
  for (var k = 0u; k < me; k++) { sum += row[k]; }
  atomicStore(&bins[2u * n + me], sum);
}

@compute @workgroup_size(64)
fn bin_fill(@builtin(global_invocation_id) id: vec3u, @builtin(local_invocation_index) me: u32) {
  var b = NOBODY;
  if (id.x < P.count) { b = home[id.x]; }
  seen[me] = b;
  workgroupBarrier();
  var first = me;
  var rank = 0u;
  var n = 0u;
  for (var k = 0u; k < 64u; k++) {
    if (seen[k] != b) { continue; }
    if (k < me) { first = min(first, k); rank++; }
    n++;
  }
  if (first == me && b != NOBODY) { claimed[me] = atomicAdd(&bins[block_total() + b], n); }
  workgroupBarrier();
  if (b != NOBODY) { order[bin_start(b) + claimed[first] + rank] = id.x; }
}
