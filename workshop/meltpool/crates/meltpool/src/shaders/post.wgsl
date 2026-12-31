// From one noisy, small picture to a clean, sharp, full-size one.

@group(0) @binding(2) var small_tex: texture_2d<f32>;
@group(0) @binding(3) var past: texture_2d<f32>;
@group(0) @binding(4) var smp: sampler;
@group(0) @binding(5) var out_tex: texture_storage_2d<rgba16float, write>;

struct Eye {
  pos: vec3f, aspect: f32,
  right: vec3f, zoom: f32,
  up: vec3f, time: f32,
  ahead: vec3f, rim: f32,
  was_pos: vec3f, lift: f32,
  was_right: vec3f, frame: u32,
  was_up: vec3f, sharp: f32,
  was_ahead: vec3f, was_lift: f32,
  small: vec2f, full: vec2f,
  jitter: vec2f, lamp: f32, still: f32,
}
@group(0) @binding(1) var<uniform> E: Eye;

fn luma(c: vec3f) -> f32 { return dot(c, vec3f(0.25, 0.5, 0.25)); }
// Averages are taken on squeezed values, so one bright speck cannot win.
fn squeeze(c: vec3f) -> vec3f { return c / (1.0 + luma(c)); }
fn unsqueeze(c: vec3f) -> vec3f { return c / max(1.0 - luma(c), 1e-3); }
fn to_y(c: vec3f) -> vec3f {
  return vec3f(dot(c, vec3f(0.25, 0.5, 0.25)), 0.5 * (c.r - c.b), dot(c, vec3f(-0.25, 0.5, -0.25)));
}
fn from_y(c: vec3f) -> vec3f { return vec3f(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z); }

// Past picture, sampled with a sharp curve so it does not blur over time.
fn past_at(uv: vec2f) -> vec3f {
  let size = E.full;
  let p = uv * size;
  let c = floor(p - 0.5) + 0.5;
  let f = p - c;
  let w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
  let w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
  let w2 = f * (0.5 + f * (2.0 - 1.5 * f));
  let w3 = f * f * (-0.5 + 0.5 * f);
  let w12 = w1 + w2;
  let t0 = (c - 1.0) / size;
  let t3 = (c + 2.0) / size;
  let t12 = (c + w2 / w12) / size;
  var s = vec4f(0.0);
  s += textureSampleLevel(past, smp, vec2f(t12.x, t0.y), 0.0) * w12.x * w0.y;
  s += textureSampleLevel(past, smp, vec2f(t0.x, t12.y), 0.0) * w0.x * w12.y;
  s += textureSampleLevel(past, smp, t12, 0.0) * w12.x * w12.y;
  s += textureSampleLevel(past, smp, vec2f(t3.x, t12.y), 0.0) * w3.x * w12.y;
  s += textureSampleLevel(past, smp, vec2f(t12.x, t3.y), 0.0) * w12.x * w3.y;
  let w = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
  return max(s.rgb / w, vec3f(0.0));
}

@compute @workgroup_size(8, 8)
fn resolve(@builtin(global_invocation_id) id: vec3u) {
  if (any(vec2f(id.xy) >= E.full)) { return; }
  let uv = (vec2f(id.xy) + 0.5) / E.full;
  let q = uv * E.small;
  let base = vec2i(floor(q - E.jitter));
  let zoom = E.full.x / E.small.x;
  var sum = vec3f(0.0);
  var weight = 0.0;
  var m1 = vec3f(0.0);
  var m2 = vec3f(0.0);
  var z = 1e3;
  var close = 0.0;
  for (var y = -1; y <= 1; y++) {
    for (var x = -1; x <= 1; x++) {
      let i = clamp(base + vec2i(x, y), vec2i(0), vec2i(E.small) - 1);
      let s = textureLoad(small_tex, i, 0);
      let c = to_y(squeeze(s.rgb));
      let d = (vec2f(i) + 0.5 + E.jitter - q) * mix(1.0, zoom, 0.75);
      let w = exp(-2.2 * dot(d, d));
      sum += c * w;
      weight += w;
      close = max(close, w);
      m1 += c;
      m2 += c * c;
      z = min(z, s.a);
    }
  }
  let mean = m1 / 9.0;
  let dev = sqrt(max(m2 / 9.0 - mean * mean, vec3f(0.0)));
  var now = mean;
  if (weight > 1e-4) { now = sum / weight; }

  // Where was this spot last frame?
  let at_ = uv * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0);
  let ray = E.ahead + (E.right * at_.x * E.aspect + E.up * (at_.y - E.lift)) * E.zoom;
  let d = E.pos + ray * z - E.was_pos;
  let wz = dot(d, E.was_ahead);
  let was = vec2f(dot(d, E.was_right) / (wz * E.zoom * E.aspect), dot(d, E.was_up) / (wz * E.zoom) + E.was_lift);
  let was_uv = was * vec2f(0.5, -0.5) + 0.5;
  var c = now;
  if (E.still > 0.0 && wz > 0.0 && all(was_uv > vec2f(0.0)) && all(was_uv < vec2f(1.0))) {
    var old = to_y(squeeze(past_at(was_uv)));
    // Hold the past to what the neighbourhood looks like now.
    let room = dev * 1.35 + 0.004;
    let off = old - mean;
    let over = max(abs(off.x) / room.x, max(abs(off.y) / room.y, abs(off.z) / room.z));
    if (over > 1.0) { old = mean + off / over; }
    let a = clamp(0.03 + 0.13 * close, 0.03, 0.16);
    c = mix(old, now, a);
  }
  textureStore(out_tex, id.xy, vec4f(unsqueeze(from_y(c)), 1.0));
}

// Light that spills in the lens: ever smaller copies, then back up.
@compute @workgroup_size(8, 8)
fn shrink(@builtin(global_invocation_id) id: vec3u) {
  let size = vec2f(textureDimensions(out_tex));
  if (any(vec2f(id.xy) >= size)) { return; }
  let uv = (vec2f(id.xy) + 0.5) / size;
  let e = 0.5 / size;
  var s = vec3f(0.0);
  for (var k = 0u; k < 4u; k++) {
    let o = vec2f(f32(k & 1u), f32(k >> 1u)) * 2.0 - 1.0;
    let c = textureSampleLevel(small_tex, smp, uv + o * e, 0.0).rgb;
    s += c / (1.0 + 0.15 * luma(c));
  }
  textureStore(out_tex, id.xy, vec4f(min(s * 0.25, vec3f(40.0)), 1.0));
}
@compute @workgroup_size(8, 8)
fn grow(@builtin(global_invocation_id) id: vec3u) {
  let size = vec2f(textureDimensions(out_tex));
  if (any(vec2f(id.xy) >= size)) { return; }
  let uv = (vec2f(id.xy) + 0.5) / size;
  let e = 1.0 / vec2f(textureDimensions(past));
  var s = vec3f(0.0);
  for (var k = 0u; k < 4u; k++) {
    let o = vec2f(f32(k & 1u), f32(k >> 1u)) * 2.0 - 1.0;
    s += textureSampleLevel(past, smp, uv + o * e, 0.0).rgb;
  }
  let own = textureSampleLevel(small_tex, smp, uv, 0.0).rgb;
  textureStore(out_tex, id.xy, vec4f(own * 0.45 + s * 0.25 * 0.75, 1.0));
}

struct Full { @builtin(position) at_: vec4f, @location(0) uv: vec2f }
@vertex
fn full_vs(@builtin(vertex_index) i: u32) -> Full {
  let p = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return Full(vec4f(p * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), 0.0, 1.0), p);
}

fn film(c: vec3f) -> vec3f {
  // Bright colours give way to white a little, as on film.
  let l = dot(c, vec3f(0.3, 0.55, 0.15));
  let x = mix(c, vec3f(l), 0.03 * smoothstep(0.5, 6.0, l)) * 0.95;
  let y = (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
  return pow(clamp(y, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.12));
}

@fragment
fn finish(v: Full) -> @location(0) vec4f {
  let p = vec2i(v.at_.xy);
  let hi = vec2i(E.full) - 1;
  let c = textureLoad(small_tex, clamp(p, vec2i(0), hi), 0).rgb;
  // A touch of sharpening, held inside its neighbours' range.
  let n = squeeze(textureLoad(small_tex, clamp(p + vec2i(0, -1), vec2i(0), hi), 0).rgb);
  let s = squeeze(textureLoad(small_tex, clamp(p + vec2i(0, 1), vec2i(0), hi), 0).rgb);
  let e = squeeze(textureLoad(small_tex, clamp(p + vec2i(1, 0), vec2i(0), hi), 0).rgb);
  let w = squeeze(textureLoad(small_tex, clamp(p + vec2i(-1, 0), vec2i(0), hi), 0).rgb);
  let m = squeeze(c);
  let lo = min(m, min(min(n, s), min(e, w)));
  let top = max(m, max(max(n, s), max(e, w)));
  let crisp = clamp(m + (m - 0.25 * (n + s + e + w)) * 0.55, lo, top);
  let bloom = textureSampleLevel(past, smp, v.uv, 0.0).rgb;
  var col = unsqueeze(crisp) + bloom * 0.055;
  let q = v.uv - 0.5;
  col *= 1.0 - 0.55 * dot(q, q);
  let dither = fract(52.9829189 * fract(dot(v.at_.xy, vec2f(0.06711056, 0.00583715)))) - 0.5;
  return vec4f(film(col) + dither / 255.0, 1.0);
}
