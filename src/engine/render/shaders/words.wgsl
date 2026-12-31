// Letters, drawn from how far each point is from the path of the pen: sharp at any size.
struct Letter { box: vec4f, uv: vec2f, step: f32, scale: f32, color: vec4f, half: f32, a: f32, b: f32, c: f32 }
struct Sheet { full: vec2f, spare: vec2f }
@group(0) @binding(0) var<uniform> u: Sheet;
@group(0) @binding(1) var<storage, read> letters: array<Letter>;
@group(0) @binding(2) var font: texture_2d<f32>;
@group(0) @binding(3) var smp: sampler;
struct Out { @builtin(position) at: vec4f, @location(0) @interpolate(flat) i: u32 }
@vertex fn vs(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> Out {
  let b = letters[i].box;
  let p = mix(b.xy, b.zw, vec2f(f32(v & 1u), f32(v >> 1u))) / u.full;
  return Out(vec4f(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0), i);
}
@fragment fn fs(o: Out) -> @location(0) vec4f {
  let l = letters[o.i];
  let d = textureSampleLevel(font, smp, l.uv + (o.at.xy - l.box.xy) * l.step / vec2f(textureDimensions(font)), 0.0).r * l.scale;
  let k = clamp(l.half + 0.5 - d, 0.0, 1.0) * l.color.a;
  let dark = clamp(1.0 - (d - l.half) / (l.half * 1.8 + 1.0), 0.0, 1.0) * 0.45 * l.color.a; // a little shade behind, to be read on anything
  return vec4f(l.color.rgb * k, k + dark * (1.0 - k));
}
