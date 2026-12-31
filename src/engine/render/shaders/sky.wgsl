// What is all round, and the only thing that silver has a colour from; so this is most of how a game looks. Change it freely. Where the lamp
// is and what light it gives comes from `lights` in render/renderer.odin, since shadows fall from there: keep the two together.
//
//   studio   a dark room with a big warm lamp overhead, a cool strip of light to one side and a low glow all round
//   day      open sky over the sea, the sun halfway down

// A lit rectangle on the dome: how much of it is seen along v. soft blurs it.
fn panel(v: vec3f, way: vec3f, across: vec3f, half: vec2f, soft: f32) -> f32 {
  let d = dot(v, way);
  if (d <= 0.0) { return 0.0; }
  let u = cross(way, across);
  let q = abs(vec2f(dot(v, across), dot(v, u)) / d) - half;
  let e = smoothstep(vec2f(soft), vec2f(-soft), q);
  return e.x * e.y;
}

fn studio(v: vec3f, rough: f32) -> vec3f {
  let soft = 0.03 + rough * 0.9;
  let up = v.y;
  // the ceiling: light in the middle, darker toward the walls, so that whatever is round shows that it is
  var c = mix(vec3f(0.020, 0.022, 0.032), vec3f(0.30, 0.34, 0.42), smoothstep(0.25 - rough * 0.3, 1.0, up));
  let warm = dot(v.xz, vec2f(0.8, -0.6));
  c += vec3f(0.42, 0.21, 0.10) * exp(-pow((up - 0.03) / (0.15 + rough * 0.3), 2.0)) * (0.5 + 0.5 * warm);
  c += vec3f(0.06, 0.14, 0.30) * exp(-pow((up - 0.08) / (0.26 + rough * 0.3), 2.0)) * (0.5 - 0.5 * warm);
  let dim = 1.0 / (1.0 + rough * 5.0);
  c += f.shine * 2.2 * dim * panel(v, f.lamp, normalize(cross(f.lamp, vec3f(0.0, 0.0, 1.0))), vec2f(0.36, 0.36), soft);
  c += vec3f(0.60, 0.95, 1.6) * 1.3 * dim * panel(v, normalize(vec3f(-0.80, 0.55, 0.25)), normalize(vec3f(0.30, 0.0, 0.95)), vec2f(0.95, 0.16), soft);
  c += vec3f(1.6, 0.90, 0.48) * 0.9 * dim * panel(v, normalize(vec3f(0.30, 0.50, -0.80)), normalize(vec3f(0.94, 0.0, 0.35)), vec2f(0.80, 0.11), soft);
  return c;
}

fn day(v: vec3f, rough: f32) -> vec3f {
  let up = max(v.y, 0.0);
  let s = max(dot(v, f.lamp), 0.0);
  var c = mix(vec3f(0.36, 0.54, 0.72), vec3f(0.028, 0.125, 0.40), pow(up, 0.45));
  c = mix(c, vec3f(0.95, 0.70, 0.46), 0.60 * exp(-up * 7.0) * (0.35 + 0.65 * pow(s, 3.0)));
  if (rough < 0.3 && v.y > 0.015) { // clouds, on a ceiling that goes on to the horizon
    let q = v.xz / (v.y + 0.09) * 1.15 + vec2f(0.012, 0.007) * f.time;
    let d = noise(vec3f(q, 0.0)) * 0.55 + noise(vec3f(q * 2.1, 3.0)) * 0.27 + noise(vec3f(q * 4.7, 7.0)) * 0.13 + noise(vec3f(q * 10.3, 9.0)) * 0.05;
    let k = smoothstep(0.50, 0.78, d) * smoothstep(0.015, 0.16, v.y);
    c = mix(c, mix(vec3f(0.98, 0.95, 0.90), vec3f(0.58, 0.65, 0.74), smoothstep(0.62, 0.95, d)) * (0.95 + 0.7 * pow(s, 6.0)), k * 0.88);
  }
  let blur = 1.0 / (1.0 + rough * 40.0);
  c += f.shine * (0.10 * pow(s, 8.0) + 0.45 * blur * pow(s, 300.0 * blur + 4.0) + 24.0 * blur * blur * smoothstep(0.99955 - rough * 0.05, 0.9998, s));
  return c;
}

fn sky(v: vec3f, rough: f32) -> vec3f {
  if (f.sky == 1u) { return day(v, rough); }
  return studio(v, rough);
}

// What falls on a wall that faces n from the whole of it, without the lamp.
fn sky_on(n: vec3f) -> vec3f {
  if (f.sky == 1u) { return mix(vec3f(0.045, 0.080, 0.095), vec3f(0.17, 0.24, 0.34), 0.5 + 0.5 * n.y); }
  let side = dot(n, vec3f(-0.75, 0.2, 0.25));
  return mix(vec3f(0.050, 0.040, 0.034), vec3f(0.105, 0.115, 0.14), 0.5 + 0.5 * n.y) + vec3f(0.02, 0.05, 0.09) * max(side, 0.0);
}
