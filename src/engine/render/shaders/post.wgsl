// From light to a picture: what is bright spills over a little, then everything is pressed into what a screen can show.
struct Post { size: vec2f, full: vec2f, time: f32, a: f32, b: f32, c: f32 }
@group(0) @binding(0) var<uniform> u: Post;
@group(0) @binding(1) var smp: sampler;
@group(0) @binding(2) var src: texture_2d<f32>;
@group(0) @binding(3) var spill: texture_2d<f32>;

struct Whole { @builtin(position) at: vec4f }
@vertex fn whole(@builtin(vertex_index) i: u32) -> Whole {
  return Whole(vec4f(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0));
}

// Half the size, and again, and again; then all the way back up, each added to the last.
@fragment fn halve(@builtin(position) at: vec4f) -> @location(0) vec4f {
  let px = 1.0 / vec2f(textureDimensions(src));
  let q = at.xy * 2.0 * px;
  var c = textureSampleLevel(src, smp, q, 0.0).rgb * 4.0;
  for (var i = 0; i < 4; i++) {
    let o = vec2f(f32(i & 1) * 2.0 - 1.0, f32(i >> 1) * 2.0 - 1.0) * px * 1.5;
    c += min(textureSampleLevel(src, smp, q + o, 0.0).rgb, vec3f(12.0));
  }
  return vec4f(min(c / 8.0, vec3f(12.0)), 1.0);
}
@fragment fn double(@builtin(position) at: vec4f) -> @location(0) vec4f {
  let px = 1.0 / vec2f(textureDimensions(src));
  let q = at.xy * 0.5 * px;
  var c = vec3f(0.0);
  for (var i = 0; i < 4; i++) {
    let o = vec2f(f32(i & 1) - 0.5, f32(i >> 1) - 0.5) * px * 1.6;
    c += textureSampleLevel(src, smp, q + o, 0.0).rgb;
  }
  return vec4f(c * 0.25 * 0.62, 1.0);
}

fn press(x: vec3f) -> vec3f { // filmic: soft in the dark, soft at the top
  let c = x * 0.95;
  return clamp((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14), vec3f(0.0), vec3f(1.0));
}
fn luma(c: vec3f) -> f32 { return dot(sqrt(c / (1.0 + c)), vec3f(0.3, 0.59, 0.11)); }

// Edges are smoothed along the way they run, for when there is only one line to a point.
fn smooth_(q: vec2f) -> vec3f {
  let px = 1.0 / vec2f(textureDimensions(src));
  let m = textureSampleLevel(src, smp, q, 0.0).rgb;
  let nw = luma(textureSampleLevel(src, smp, q + vec2f(-0.75, -0.75) * px, 0.0).rgb);
  let ne = luma(textureSampleLevel(src, smp, q + vec2f(0.75, -0.75) * px, 0.0).rgb);
  let sw = luma(textureSampleLevel(src, smp, q + vec2f(-0.75, 0.75) * px, 0.0).rgb);
  let se = luma(textureSampleLevel(src, smp, q + vec2f(0.75, 0.75) * px, 0.0).rgb);
  let lm = luma(m);
  let lo = min(lm, min(min(nw, ne), min(sw, se)));
  let hi = max(lm, max(max(nw, ne), max(sw, se)));
  if (hi - lo < max(0.04, hi * 0.12)) { return m; }
  var way = vec2f((sw + se) - (nw + ne), (nw + sw) - (ne + se));
  way = clamp(way / (min(abs(way.x), abs(way.y)) + (nw + ne + sw + se) * 0.03 + 0.004), vec2f(-6.0), vec2f(6.0)) * px;
  let a = 0.5 * (textureSampleLevel(src, smp, q - way / 6.0, 0.0).rgb + textureSampleLevel(src, smp, q + way / 6.0, 0.0).rgb);
  let b = 0.5 * a + 0.25 * (textureSampleLevel(src, smp, q - way * 0.5, 0.0).rgb + textureSampleLevel(src, smp, q + way * 0.5, 0.0).rgb);
  let lb = luma(b);
  return select(b, a, lb < lo || lb > hi);
}

@fragment fn show(@builtin(position) at: vec4f) -> @location(0) vec4f {
  let q = at.xy / u.full;
  var c = smooth_(q) * 0.93 + textureSampleLevel(spill, smp, q, 0.0).rgb * 0.07;
  let d = (q - 0.5) * vec2f(u.full.x / u.full.y, 1.0);
  c *= 1.0 - 0.28 * smoothstep(0.25, 1.2, length(d));
  c = pow(press(c), vec3f(1.0 / 2.2));
  let n = fract(52.9829189 * fract(dot(at.xy, vec2f(0.06711056, 0.00583715)))) - 0.5; // against bands in the dark
  return vec4f(c + n / 255.0, 1.0);
}
