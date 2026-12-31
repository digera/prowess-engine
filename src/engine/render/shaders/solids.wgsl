// The solids and the ways to put them together, for the GPU. Each says the same as its case in src/engine/shape/shape.odin.

fn turn(q: vec4f, v: vec3f) -> vec3f { let t = 2.0 * cross(q.xyz, v); return v + q.w * t + cross(q.xyz, t); }

fn sd_box(p: vec3f, half: vec3f, r: f32) -> f32 {
  let q = abs(p) - half + r;
  return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
fn sd_capsule(p: vec3f, a: vec3f, b: vec3f, r: f32) -> f32 {
  let ba = b - a;
  let h = clamp(dot(p - a, ba) / max(dot(ba, ba), 1e-12), 0.0, 1.0);
  return length(p - a - ba * h) - r;
}
fn sd_cylinder(p: vec3f, radius: f32, half: f32, r: f32) -> f32 {
  let q = vec2f(length(p.xz) - radius + r, abs(p.y) - half + r);
  return min(max(q.x, q.y), 0.0) + length(max(q, vec2f(0.0))) - r;
}
fn sd_cone(p: vec3f, v: vec3f) -> f32 {
  let q = vec2f(length(p.xz), p.y);
  let k1 = vec2f(v.z, v.y);
  let k2 = vec2f(v.z - v.x, 2.0 * v.y);
  let ca = vec2f(q.x - min(q.x, select(v.z, v.x, q.y < 0.0)), abs(q.y) - v.y);
  let cb = q - k1 + k2 * clamp(dot(k1 - q, k2) / dot(k2, k2), 0.0, 1.0);
  return select(1.0, -1.0, cb.x < 0.0 && ca.y < 0.0) * sqrt(min(dot(ca, ca), dot(cb, cb)));
}
fn sd_bowl(p: vec3f, radius: f32, rim: f32, r: f32) -> f32 {
  let q = vec2f(length(p.xz), p.y);
  let w = sqrt(max(radius * radius - rim * rim, 0.0));
  if (rim * q.x > w * q.y) { return abs(length(q) - radius) - r; }
  return length(q - vec2f(w, rim)) - r;
}

fn paint(a: vec2f, m: f32) -> vec2f { return vec2f(a.x, select(a.y, m, a.y < 0.0)); }
fn join(a: vec2f, b: vec2f) -> vec2f { return select(a, b, b.x < a.x); }
fn common_(a: vec2f, b: vec2f) -> vec2f { return select(a, b, b.x > a.x); }
fn cut(a: vec2f, b: vec2f) -> vec2f {
  if (-b.x > a.x) { return vec2f(-b.x, select(a.y, b.y, b.y >= 0.0)); }
  return a;
}
fn melt(a: vec2f, b: vec2f, k: f32) -> vec2f {
  let h = max(k - abs(a.x - b.x), 0.0) / k;
  return vec2f(min(a.x, b.x) - h * h * k * 0.25, select(a.y, b.y, b.x < a.x));
}
