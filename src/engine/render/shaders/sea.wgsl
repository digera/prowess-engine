// The water. How it moves is one table of waves, the same that src/engine/sea/sea.odin floats things on; each line of `sea_at` says what its
// `height` says. How it looks is mostly learned from Pirate Ocean by Andrew DiZenzo (MIT): dark in the troughs and green where the light
// comes through a crest, 2 percent of a mirror from above and all of one from along it, foam where the crests get narrow.

const WAVES = 18;
const DEEP = vec3f(0.0022, 0.0150, 0.0240);
const CREST = vec3f(0.0170, 0.2650, 0.2900);
const THIRST = vec3f(2.60, 1.04, 0.90); // water drinks the red of the light first
const CLEAR = 3.0; // metres, about, that one sees into it

// y: how high. zw: how it leans along x and z. x: how narrow the crest is, 1/m. grain: metres to a point of the picture there. Waves too short to
// be seen are left out.
fn sea_at(p: vec2f, grain: f32, many: i32) -> vec4f {
  var y = f.sea.y;
  var lean = vec2f(0.0);
  var bend = 0.0;
  for (var i = 0; i < many; i++) {
    let w = waves[i];
    let k2 = dot(w.xy, w.xy);
    let there = 1.0 - smoothstep(0.8, 2.4, sqrt(k2) * grain);
    if (there <= 0.0) { break; }
    let a = dot(w.xy, p) - w.w;
    let s = sin(a);
    let c = 0.5 + 0.5 * s;
    let o = cos(a);
    y += there * 2.0 * w.z * (c * c - 0.375);
    lean += there * 2.0 * w.z * c * o * w.xy;
    bend += there * 2.0 * w.z * k2 * (c * s - 0.5 * o * o);
  }
  return vec4f(bend, y, lean);
}

// Where a line goes into the water, or most.
fn meet_sea(o: vec3f, v: vec3f, most: f32, grain: f32, many: i32) -> f32 {
  if (f.sea.x == 0.0) { return most; }
  let top = f.sea.z;
  let bottom = f.sea.w;
  var t = 0.0;
  var end = most;
  if (v.y < 0.0) {
    t = max((top - o.y) / v.y, 0.0);
    end = min(most, (bottom - o.y) / v.y + 0.01);
  } else {
    if (o.y > top || v.y < 1e-5) { return most; }
    end = min(most, (top - o.y) / v.y);
  }
  if (t >= most) { return most; }
  var was = t;
  var gap = 0.0;
  for (var i = 0; i < 40; i++) {
    if (t > end) { return select(most, end, v.y < 0.0 && end < most); }
    let p = o + v * t;
    let s = sea_at(p.xz, grain * t, many);
    let d = p.y - s.y;
    if (d < 0.0004 * t + 0.0005) {
      // between the last place over it and this one under it
      if (d < 0.0 && gap > 0.0) { return max(was + (t - was) * gap / (gap - d), 0.0); }
      return t;
    }
    was = t;
    gap = d;
    // as fast as line and water draw near to each other just here, and a little less
    t += max(d / max(0.35 - v.y + max(dot(s.zw, v.xz), 0.0), 0.12) * 0.9, 0.0006 * t + 0.002);
  }
  return t;
}

// The nearest thing to a place at the water, up to 0.4 m: it has foam round it.
fn beside(p: vec3f) -> f32 {
  var least = 0.4;
  var stack: array<u32, 24>;
  var top = 1;
  stack[0] = 0u;
  while (top > 0) {
    top--;
    let b = nodes[stack[top]];
    let q = max(max(b.lo - p, p - b.hi), vec3f(0.0));
    if (dot(q, q) > least * least) { continue; }
    if (b.count == 0u) {
      stack[top] = b.first;
      stack[top + 1] = b.first + 1u;
      top += 2;
      continue;
    }
    for (var i = b.first; i < b.first + b.count; i++) {
      let t = things[i];
      least = min(least, abs(shape_at(t.shape & 0x7FFFFFFFu, turn(t.turn, (p - t.at) / t.size)).x) * t.size);
    }
  }
  return least;
}

fn lace(p: vec2f) -> f32 { // the net that foam breaks up into: thin walls, and holes of every size between them
  let t = f.time;
  let q = p + 0.30 * vec2f(noise(vec3f(p * 2.1, t * 0.3)), noise(vec3f(p.yx * 2.1 + 9.0, t * 0.3)));
  let a = abs(noise(vec3f(q * 4.3, t * 0.15)) - 0.5) * 2.0;
  let b = abs(noise(vec3f(q.yx * 9.7 + 4.0, t * 0.25)) - 0.5) * 2.0;
  let c = noise(vec3f(q * 23.0, t * 0.4));
  return 1.0 - clamp(a * 0.62 + b * 0.40 + c * 0.16 - 0.05, 0.0, 1.0);
}

struct Water { n: vec3f, body: vec3f, foam: vec3f, much: f32, mirror: f32, rough: f32 }

fn water(p: vec3f, v: vec3f, far: f32, lamp: f32) -> Water {
  var w: Water;
  let grain = far * 0.0016;
  let s = sea_at(p.xz, grain, WAVES);
  // the smallest ripples, too many to count one by one: two fields of them that slide over each other
  let e = 0.03 + grain;
  let near = 1.0 - smoothstep(4.0, 45.0, far);
  let q = p.xz * 2.3 + vec2f(0.31, 0.22) * f.time;
  let r = p.zx * 5.1 - vec2f(0.42, 0.55) * f.time;
  let z = f.time * 0.6;
  let h0 = noise(vec3f(q, z)) + 0.5 * noise(vec3f(r, z));
  let hx = noise(vec3f(q + vec2f(e * 2.3, 0.0), z)) + 0.5 * noise(vec3f(r + vec2f(0.0, e * 5.1), z));
  let hz = noise(vec3f(q + vec2f(0.0, e * 2.3), z)) + 0.5 * noise(vec3f(r + vec2f(e * 5.1, 0.0), z));
  let ripple = vec2f(hx - h0, hz - h0) / e * 0.030 * near;
  w.n = normalize(vec3f(-s.z - ripple.x, 1.0, -s.w - ripple.y));
  if (dot(w.n, v) > -0.02) { w.n = normalize(w.n - v * (dot(w.n, v) + 0.03)); }
  // what the waves too short for here still do: they blur the mirror
  w.rough = 0.04 + 0.16 * smoothstep(8.0, 160.0, far);
  let graze = 1.0 - max(dot(-v, w.n), 0.0);
  w.mirror = (0.02 + 0.98 * pow(graze, 5.0)) * mix(1.0, 0.62, smoothstep(20.0, 200.0, far));
  let tall = smoothstep(-0.9, 1.0, (p.y - f.sea.y) / max(f.sea.z - f.sea.y, 0.05) * 2.0);
  let sunny = pow(max(dot(v, normalize(f.lamp * vec3f(1.0, 0.3, 1.0))), 0.0), 3.0);
  w.body = mix(DEEP, CREST, tall * tall * 0.42) * (0.35 + 0.65 * lamp) + CREST * f.shine * 0.09 * tall * tall * (sunny * 1.5 + 0.25) * lamp;
  let edge = 1.0 - smoothstep(0.0, 0.20, beside(p) - 0.03 * noise(vec3f(p.xz * 5.0, f.time)));
  let patch_ = 0.55 + 0.45 * smoothstep(0.35, 0.65, noise(vec3f(p.xz * 0.21, f.time * 0.05)));
  let breaks = smoothstep(0.55, 2.4, s.x) * smoothstep(0.30, 0.85, tall) * patch_;
  let much = clamp(max(breaks * 0.9, edge * 0.95), 0.0, 1.0);
  let holes = lace(p.xz);
  w.much = smoothstep(1.0 - much * 0.8, 1.0 - much * 0.8 + 0.34, holes) * smoothstep(0.02, 0.15, much) * mix(1.0, 0.6, smoothstep(20.0, 120.0, far));
  w.foam = vec3f(0.80, 0.84, 0.84) * (f.shine * 0.30 * max(dot(normalize(w.n + vec3f(0.0, 0.5, 0.0)), f.lamp), 0.0) * lamp + sky_on(vec3f(0.0, 1.0, 0.0)) * 1.2);
  return w;
}
