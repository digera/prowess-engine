struct Frame {
  eye: vec3f, time: f32,
  right: vec3f, samples: f32,  // right and up already as long as half the picture is wide and high, one metre deep
  up: vec3f, things: f32,      // how many there are
  fwd: vec3f, bounces: f32,
  size: vec2f, full: vec2f,    // the picture as it is worked out, and as it is shown
  lamp: vec3f, wide: f32,      // the way to the light, and how soft its shadows are
  shine: vec3f, sky: u32,      // its colour, and which sky: see sky.wgsl
  sea: vec4f,                  // x: 1 if there is one. How high it is when it is calm, at most, and at least
}
struct Thing {
  turn: vec4f,                 // into its own frame
  at: vec3f, size: f32,
  lo: vec3f, shape: u32,       // its box, in its own frame and before its size. The top bit of shape: it is a plain ball
  hi: vec3f, ball: f32,        // that ball's radius
  tint: vec3f, spare: f32,
  look: vec4f,                 // the game's own: Thing.look
}
struct Node { lo: vec3f, first: u32, hi: vec3f, count: u32 } // count 0: two nodes from first on. Else so many things from first on
struct Material {
  color: vec3f, metal: f32,
  other: vec3f, rough: f32,
  glow: f32, scale: f32, pattern: u32, spare: f32,
}

@group(0) @binding(0) var<uniform> f: Frame;
@group(0) @binding(1) var<storage, read> things: array<Thing>;
@group(0) @binding(2) var<storage, read> nodes: array<Node>;
@group(0) @binding(3) var<storage, read> materials: array<Material>;
@group(0) @binding(4) var<storage, read> waves: array<vec4f>; // which way it goes times radians a metre, height, phase

const FAR = 1200.0;
const PI = 3.14159265;

struct Whole { @builtin(position) at: vec4f }
@vertex fn whole(@builtin(vertex_index) i: u32) -> Whole { // one triangle over all of the picture
  return Whole(vec4f(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0));
}

fn hash3(p: vec3f) -> f32 {
  var q = fract(p * 0.1031);
  q += dot(q, q.zyx + 31.32);
  return fract((q.x + q.y) * q.z);
}
fn noise(x: vec3f) -> f32 {
  let i = floor(x);
  let w = x - i;
  let u = w * w * (3.0 - 2.0 * w);
  let e = vec2f(0.0, 1.0);
  return mix(
    mix(mix(hash3(i), hash3(i + e.yxx), u.x), mix(hash3(i + e.xyx), hash3(i + e.yyx), u.x), u.y),
    mix(mix(hash3(i + e.xxy), hash3(i + e.yxy), u.x), mix(hash3(i + e.xyy), hash3(i + e.yyy), u.x), u.y), u.z);
}
