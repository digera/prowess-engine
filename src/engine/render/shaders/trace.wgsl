// The picture. Every point of it is a line from the eye to whatever it meets first; where that is a mirror, the line goes on from there.
// Before this file come solids.wgsl, common.wgsl, the shapes written out by shape/wgsl.odin, sky.wgsl and sea.wgsl.

const EPS = 0.0004;

fn box_in(o: vec3f, inv: vec3f, lo: vec3f, hi: vec3f) -> vec2f { // where a line goes in, and out again
  let a = (lo - o) * inv;
  let b = (hi - o) * inv;
  let s = min(a, b);
  let l = max(a, b);
  return vec2f(max(s.x, max(s.y, s.z)), min(l.x, min(l.y, l.z)));
}
fn safe_inv(v: vec3f) -> vec3f { return 1.0 / select(v, vec3f(1e-7), abs(v) < vec3f(1e-7)); }

fn is_ball(t: Thing) -> bool { return (t.shape >> 31u) == 1u; }

struct Meet { t: f32, thing: i32 }

fn meet_one(i: u32, o: vec3f, v: vec3f, most: f32) -> f32 { // how far along the line, or most
  let t = things[i];
  if (is_ball(t)) {
    let r = t.ball * t.size;
    let q = o - t.at;
    let b = dot(q, v);
    // the nearest the line comes to the middle, worked out so that it holds for small balls far away
    let h2 = r * r - dot(q - b * v, q - b * v);
    if (h2 < 0.0) { return most; }
    let h = sqrt(h2);
    var s = -b - h;
    if (s < EPS) { s = -b + h; }
    return select(most, s, s > EPS && s < most);
  }
  let k = 1.0 / t.size;
  let oo = turn(t.turn, (o - t.at) * k);
  let vv = turn(t.turn, v);
  let span = box_in(oo, safe_inv(vv), t.lo, t.hi);
  var s = max(span.x, EPS * k);
  let end = min(span.y, most * k);
  let which = t.shape;
  // in the direction it starts from: from inside a solid one comes out, too
  for (var n = 0; n < 110 && s < end; n++) {
    let d = abs(shape_at(which, oo + vv * s).x);
    if (d < 0.00012 + 0.0003 * s * 0.5) { return s * t.size; }
    s += d;
  }
  return most;
}

fn meet(o: vec3f, v: vec3f, most: f32) -> Meet {
  var best = Meet(most, -1);
  let inv = safe_inv(v);
  var stack: array<u32, 24>;
  var top = 0;
  var at = 0u;
  loop {
    let n = nodes[at];
    var down = false;
    if (n.count > 0u) {
      for (var i = n.first; i < n.first + n.count; i++) {
        let t = meet_one(i, o, v, best.t);
        if (t < best.t) { best = Meet(t, i32(i)); }
      }
    } else {
      let a = box_in(o, inv, nodes[n.first].lo, nodes[n.first].hi);
      let b = box_in(o, inv, nodes[n.first + 1u].lo, nodes[n.first + 1u].hi);
      let ga = a.x <= a.y && a.y > 0.0 && a.x < best.t;
      let gb = b.x <= b.y && b.y > 0.0 && b.x < best.t;
      if (ga && gb) {
        let first = select(1u, 0u, a.x <= b.x);
        at = n.first + first;
        stack[top] = n.first + 1u - first;
        top++;
        down = true;
      } else if (ga || gb) {
        at = n.first + select(1u, 0u, ga);
        down = true;
      }
    }
    if (down) { continue; }
    // up again, past what lies behind what was found meanwhile
    var more = false;
    while (top > 0) {
      top--;
      at = stack[top];
      let s = box_in(o, inv, nodes[at].lo, nodes[at].hi);
      if (s.x < best.t) { more = true; break; }
    }
    if (!more) { break; }
  }
  return best;
}

// How much of the lamp is seen from here, 0..1, soft at the edges and without noise.
fn lit(o: vec3f, v: vec3f, most: f32) -> f32 {
  let inv = safe_inv(v);
  var seen = 1.0;
  var stack: array<u32, 24>;
  var top = 1;
  stack[0] = 0u;
  while (top > 0 && seen > 0.01) {
    top--;
    let n = nodes[stack[top]];
    let wide = 0.35; // as far as a half shadow reaches from what throws it
    var s = box_in(o, inv, n.lo - wide, n.hi + wide);
    if (s.x > s.y || s.y < 0.0 || s.x > most) { continue; }
    // a half shadow is the narrower the nearer to what throws it: so close by, a smaller box will do
    let near = min(wide, f.wide * s.y);
    s = box_in(o, inv, n.lo - near, n.hi + near);
    if (s.x > s.y || s.y < 0.0 || s.x > most) { continue; }
    if (n.count == 0u) {
      stack[top] = n.first;
      stack[top + 1] = n.first + 1u;
      top += 2;
      continue;
    }
    for (var i = n.first; i < n.first + n.count; i++) {
      let t = things[i];
      if (is_ball(t)) {
        let q = t.at - o;
        let r = t.ball * t.size;
        let along = dot(q, v);
        if (along < 0.0) { continue; }
        let off = length(q - v * along) - r;
        let e = clamp(off / (f.wide * max(along, 0.02)) * 0.5 + 0.5, 0.0, 1.0);
        seen *= mix(1.0, e * e * (3.0 - 2.0 * e), smoothstep(0.0, 0.05, along - r * 0.2));
        continue;
      }
      let k = 1.0 / t.size;
      let oo = turn(t.turn, (o - t.at) * k);
      let vv = turn(t.turn, v);
      let vi = safe_inv(vv);
      var b = box_in(oo, vi, t.lo - wide * k, t.hi + wide * k);
      if (b.x > b.y || b.y < 0.0) { continue; }
      let close = min(wide * k, f.wide * b.y);
      b = box_in(oo, vi, t.lo - close, t.hi + close);
      var s1 = max(b.x, 0.004 * k);
      var least = 1.0;
      for (var m = 0; m < 48 && s1 < b.y; m++) {
        let d = shape_at(t.shape, oo + vv * s1).x;
        least = min(least, d / (f.wide * s1) * 0.5 + 0.5);
        if (least < 0.01) { break; }
        s1 += clamp(d, 0.006 * k, 0.4 * k);
      }
      let e = clamp(least, 0.0, 1.0);
      seen *= e * e * (3.0 - 2.0 * e);
    }
  }
  return seen;
}

// How much of the sky is seen from here: what stands close takes some of it away.
fn open(p: vec3f, n: vec3f, self_: i32) -> f32 {
  const REACH = 0.7;
  var o = 1.0;
  var stack: array<u32, 24>;
  var top = 1;
  stack[0] = 0u;
  while (top > 0) {
    top--;
    let b = nodes[stack[top]];
    let q = max(max(b.lo - p, p - b.hi), vec3f(0.0));
    if (dot(q, q) > REACH * REACH) { continue; }
    if (b.count == 0u) {
      stack[top] = b.first;
      stack[top + 1] = b.first + 1u;
      top += 2;
      continue;
    }
    for (var i = b.first; i < b.first + b.count; i++) {
      let t = things[i];
      if (is_ball(t)) {
        if (i32(i) == self_) { continue; }
        let d = t.at - p;
        let l = length(d);
        let r = t.ball * t.size;
        let h = r / max(l, r);
        o *= 1.0 - max(dot(n, d / l) * 0.8 + 0.2, 0.0) * h * h;
        continue;
      }
      let k = 1.0 / t.size;
      let pp = turn(t.turn, (p - t.at) * k);
      let nn = turn(t.turn, n);
      var got = 0.0;
      var w = 0.55;
      for (var h = 0.05; h < REACH; h *= 2.4) {
        got += w * clamp(1.0 - shape_at(t.shape, pp + nn * h * k).x * t.size / h, 0.0, 1.0);
        w *= 0.62;
      }
      o *= 1.0 - min(got * 0.8, 0.9);
    }
  }
  return o;
}

struct Skin { n: vec3f, color: vec3f, m: Material }

fn skin(i: u32, p: vec3f, far: f32) -> Skin {
  let t = things[i];
  let q = turn(t.turn, (p - t.at) / t.size);
  var n: vec3f;
  let ball = is_ball(t);
  let h = max(0.0004, 0.0004 * far) / t.size;
  // In a loop, and one that nobody can unroll beforehand: compilers put all shapes in wherever shape_at is written, and five times that is what
  // a browser on Windows compiles longest
  let taps = array(vec3f(1.0, -1.0, -1.0), vec3f(-1.0, -1.0, 1.0), vec3f(-1.0, 1.0, -1.0), vec3f(1.0, 1.0, 1.0), vec3f(0.0));
  var what: vec2f;
  for (var i = select(0, 4, ball); i < 5; i++) {
    what = shape_at(t.shape & 0x7FFFFFFFu, q + taps[i] * h);
    n += taps[i] * what.x;
  }
  if (ball) { n = normalize(p - t.at); } else { n = turn(vec4f(-t.turn.xyz, t.turn.w), normalize(n)); }
  var m = materials[u32(max(what.y, 0.0))];
  if (m.pattern == 5u) {
    // A look of the game's own. p: the place, in the frame of the shape and before its size; n: the way out there, in the same frame; grain:
    // how wide a point of the picture is there, for edges; look: Thing.look. Its lines change m: color, rough, metal, glow.
    let own_n = turn(t.turn, n);
    m = own(u32(max(what.y, 0.0)), q, own_n, far * 2.0 * length(f.up) / f.size.y / t.size, t.look, m);
    return Skin(n, m.color * t.tint, m);
  }
  var k = 0.0;
  let g = q * t.size / max(m.scale, 1e-4);
  switch m.pattern {
    case 1u: {
      let e = abs(fract(g - 0.5) - 0.5);
      let on = abs(turn(t.turn, n)) < vec3f(0.6);
      let w = 0.02 + 0.002 * far / m.scale;
      k = max(max(select(0.0, 1.0 - smoothstep(0.0, w, e.x), on.x), select(0.0, 1.0 - smoothstep(0.0, w, e.y), on.y)), select(0.0, 1.0 - smoothstep(0.0, w, e.z), on.z));
    }
    case 2u: { let c = floor(g + 0.001); k = abs((c.x + c.y + c.z) % 2.0); }
    case 3u: { k = 0.5 + 0.5 * sin((length(g.yz) + 0.35 * noise(g * vec3f(0.25, 1.0, 1.0))) * 6.2832); }
    case 4u: { k = mix(noise(g) * noise(g * 2.3 + 7.0) * 1.8, 0.45, smoothstep(2.0, 9.0, far)) + 0.5 * (noise(g * 0.021) - 0.5); }
    default: {}
  }
  return Skin(n, mix(m.color, m.other, clamp(k, 0.0, 1.0)) * t.tint, m);
}

fn clear_air(far: f32) -> f32 { // how much of what is so far away is still seen: a floor ends in the dark, and the sea in the light
  if (f.sky == 1u) { return exp(-pow(far / 420.0, 1.3)); }
  return exp(-pow(far / 17.0, 2.0));
}
fn air(c: vec3f, v: vec3f, far: f32) -> vec3f {
  if (f.sky == 1u) { return mix(sky(normalize(vec3f(v.x, 0.02, v.z)), 1.0), c, clear_air(far)); }
  return mix(sky(vec3f(v.x, max(v.y, 0.0), v.z), 1.0) * 0.8, c, exp(-pow(far / 17.0, 2.0)));
}

// What stands in the water where the eye looks into it, and how much of its light comes back up. p: where the line went in, way: how far it went
// from there.
fn sunken(p: vec3f, q: vec3f, way: f32, s: Skin) -> vec4f {
  let deep = max(p.y - q.y, 0.0);
  let left = exp(-(way + deep) * THIRST / CLEAR);
  let light = f.shine * (0.25 + 0.75 * max(dot(s.n, f.lamp), 0.0)) * 0.7 + sky_on(s.n) * 2.0;
  let web = 0.7 + 1.2 * pow(lace(q.xz * 0.9), 6.0); // the net of light that waves throw on what lies under them
  // silver down there shows the water round it
  let c = mix(s.color, mix(CREST, s.color, 0.55), s.m.metal);
  return vec4f(c * light * web * left, left.y);
}

// The line into the water that is still to be followed.
struct Dip { on: bool, p: vec3f, way: vec3f, far: f32, body: vec3f, much: vec3f }

// meet, skin, lit and open stand here once each, and that is why this reads less straight than it could: in a browser on Windows each place that
// calls them is another copy of all shapes in the compiled shader. Nine copies took the brawl 18 seconds to load.
fn look(o0: vec3f, v0: vec3f) -> vec3f {
  var o = o0;
  var v = v0;
  var sum = vec3f(0.0);
  var through = vec3f(1.0); // how much of what is still to come reaches the eye
  let last = i32(f.bounces);
  var far = 0.0;
  var done = false;
  var dip: Dip;
  for (var n = 0; n <= last + 1; n++) {
    // at the very end comes the line that went into the water, if there was one
    let under = done || n > last;
    if (under) {
      if (!dip.on) { break; }
      o = dip.p;
      v = dip.way;
    }
    let hit = meet(o, v, select(FAR, CLEAR * 3.0, under));
    var wave = FAR * 2.0;
    if (!under) { wave = meet_sea(o, v, hit.t, select(0.012, 0.0016, n == 0), select(8, WAVES, n == 0)); }
    let wet = wave < hit.t;
    if (!wet && hit.thing < 0) {
      if (under) { break; }
      sum += through * sky(v, 0.0);
      done = true;
      continue;
    }
    let way = select(hit.t, wave, wet);
    far = select(far, dip.far, under) + way;
    let p = o + v * way;
    var s: Skin;
    if (!wet) { s = skin(u32(hit.thing), p, far); }
    if (under) {
      let c = sunken(o, p, way, s);
      if (c.a > 0.0001) { sum += dip.much * (c.rgb - dip.body * c.a); }
      break;
    }
    // how much of the lamp and of the sky is seen from there
    let metal = !wet && s.m.metal > 0.5;
    let lamp = max(dot(s.n, f.lamp), 0.0);
    var seen = 0.0;
    if (wet || (!metal && lamp > 0.0)) { seen = lit(p + select(s.n * 0.002, vec3f(0.0, 0.02, 0.0), wet), f.lamp, select(30.0, 12.0, wet)); }
    // the rougher, the less of a mirror: then it is lit by a sky that is blurred, and by the lamp
    let clear = select(0.0, 1.0 - smoothstep(0.05, 0.45, s.m.rough), metal);
    var shade = 1.0;
    if (!wet && (clear < 0.99 || n == last)) { shade = open(p, s.n, hit.thing); }

    if (wet) {
      let w = water(p, v, far, seen);
      var c = mix(w.body * (1.0 - w.mirror), w.foam, w.much);
      if (n == 0) { dip = Dip(true, p, refract(v, w.n, 1.0 / 1.33), far, w.body, through * (1.0 - w.mirror) * (1.0 - w.much) * clear_air(far)); }
      // the sun in it, scattered by facets that lean by chance
      let h = normalize(f.lamp - v);
      let nh = max(dot(w.n, h), 0.001);
      let a = w.rough * w.rough * 0.35 + 0.0006;
      let glint = min(exp((1.0 - 1.0 / (nh * nh)) / a) / (a * pow(nh, 4.0)) * 0.012, 14.0);
      c += f.shine * glint * seen * (1.0 - w.much) * 0.5;
      sum += through * air(c, v, far);
      through *= w.mirror * (1.0 - w.much) * clear_air(far);
      v = reflect(v, w.n);
      if (n == last || max(through.x, through.y) < 0.012) {
        sum += through * sky(normalize(vec3f(v.x, 0.15, v.z)), 0.5);
        done = true;
        continue;
      }
      v = normalize(vec3f(v.x, max(v.y, 0.015), v.z));
      o = p + vec3f(0.0, 0.01 + 0.002 * far, 0.0);
      continue;
    }
    let fr = pow(1.0 - max(dot(s.n, -v), 0.0), 5.0);
    let r = reflect(v, s.n);
    if (metal) {
      let tint = s.color + (1.0 - s.color) * fr;
      if (clear < 0.99 || n == last) {
        let blurred = sky(r, max(s.m.rough, 0.15)) * shade * shade;
        sum += through * tint * air(blurred, v, far) * select(1.0 - clear, 1.0, n == last);
      }
      through *= tint * clear;
    } else {
      let light = sky_on(s.n) * shade * 3.0 + f.shine * lamp * seen;
      let f0 = 0.04 + 0.96 * fr * (1.0 - s.m.rough);
      let c = s.color * light * (1.0 - f0) + s.color * s.m.glow;
      sum += through * air(c, v, far);
      through *= f0 * (1.0 - s.m.rough) * (1.0 - s.m.rough) * clear_air(far);
    }
    if (max(through.x, max(through.y, through.z)) < 0.012) { done = true; }
    o = p + s.n * EPS * (1.0 + far);
    v = r;
  }
  return sum;
}

@fragment fn trace(@builtin(position) at: vec4f) -> @location(0) vec4f {
  var c = vec3f(0.0);
  let n = i32(f.samples);
  for (var i = 0; i < n; i++) {
    // spread over the point so that no two are in one row or column
    let k = (f32(i) + 0.5) / f32(n);
    let j = vec2f(k, fract(f32(i) * 0.61803399 + 0.5)) - 0.5;
    let q = (at.xy + select(j, vec2f(0.0), n == 1)) / f.size * 2.0 - 1.0;
    let v = normalize(f.fwd + f.right * q.x - f.up * q.y);
    let one = look(f.eye, v);
    // pressed together before they are added, so that one bright glint does not outweigh the rest and leave a stair
    c += one / (1.0 + max(one.x, max(one.y, one.z)));
  }
  c /= f32(n);
  return vec4f(c / max(1.0 - max(c.x, max(c.y, c.z)), 1e-3), 1.0);
}
