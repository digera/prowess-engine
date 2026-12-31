  // One of his eyes: a ball that sticks out of his face. On it lie a dark disc that is loose, as in a toy, and the lids.
  let left = h.y > 0.0;
  let ball = select(ball_r, ball_l, left);
  let bits = select(u.y, u.x, left);
  let look_ = vec2f(f32(bits & 255u), f32((bits >> 8u) & 255u)) / 127.5 - 1.0; // to his left and up
  let shut = f32((bits >> 16u) & 255u) / 255.0;
  let d = normalize(h - ball.xyz);
  let e = d.yz; // where on it, seen from in front: 1 is its edge
  let ab = aa / ball.w;
  let out = select(-e.x, e.x, left); // away from his nose

  let i = e - look_ * 0.40 - vec2f(select(0.05, -0.05, left), 0.0);
  let r = length(i);
  m.color = mix(vec3f(0.93, 0.92, 0.88), vec3f(0.80, 0.30, 0.24), 0.30 * smoothstep(0.62, 1.0, length(e)) + 0.35 * sore * smoothstep(0.5, 1.0, length(e)));
  // brown, lighter where the light goes through it to the lower side
  let glow_ = mix(vec3f(0.030, 0.014, 0.008), hair * 0.5 + vec3f(0.16, 0.075, 0.025), (1.0 - smoothstep(-0.62, 0.10, i.y)));
  let threads = 0.75 + 0.5 * noise(vec3f(atan2(i.y, i.x) * 7.0, r * 3.0, 1.0));
  m.color = mix(m.color, vec3f(0.012, 0.007, 0.006), smoothstep(0.700 + ab, 0.700 - ab, r));
  m.color = mix(m.color, glow_ * threads, smoothstep(0.640 + ab, 0.640 - ab, r));
  m.color = mix(m.color, vec3f(0.004, 0.003, 0.003), smoothstep(0.430 + ab, 0.430 - ab, r));
  // the light in them, on the same side of both
  let spark = max(smoothstep(0.200 + ab, 0.200 - ab, length(i - vec2f(0.24, 0.30))), 0.75 * smoothstep(0.095 + ab, 0.095 - ab, length(i - vec2f(-0.24, -0.27))));
  m.color = mix(m.color, vec3f(1.0), spark);
  m.glow = 0.10 + 1.3 * spark;

  if (swirl > 0.4) { // he sees stars, and one sees that he does
    let turns = select(-1.0, 1.0, left);
    let r1 = length(e);
    let arm = abs(fract(r1 * 2.1 - turns * atan2(e.y, e.x) / 6.28318 - f.time * 1.4) - 0.5) * 2.0;
    m.color = mix(vec3f(0.95, 0.94, 0.90), vec3f(0.03, 0.015, 0.02), smoothstep(0.42 - ab * 3.0, 0.42 + ab * 3.0, arm));
    m.glow = 0.12;
  }

  // The lids turn about an axis through the ball, as lids do. cross_ tips them: down to his nose if he is angry, down outside if he worries
  let up = atan2(d.z, max(d.x, 0.02));
  let tip = cross_ * 0.55 * out;
  let joy = smoothstep(0.35, 0.9, smile);
  let meet_ = mix(-0.42, 0.10, joy);
  let upper = mix(1.02 - 0.25 * abs(cross_), meet_, shut) + tip * (1.0 - shut);
  let lower = mix(-1.12 + 0.42 * joy, meet_ - 0.02, shut);
  let edge = max(up - upper, lower - up) * ball.w;
  let lid = smoothstep(-aa, aa, edge);
  if (lid > 0.0) {
    var c = mix(skin * vec3f(0.80, 0.70, 0.66), vec3f(0.80, 0.26, 0.18), 0.16);
    c *= 1.0 - 0.16 * (1.0 - smoothstep(0.0, 0.006, abs(up - upper - 0.45) * ball.w)); // the fold in it
    if (!left && sore > 0.55) { c = mix(c, vec3f(0.12, 0.05, 0.16), 0.75); }
    m.color = mix(m.color, c, lid);
    m.glow *= 1.0 - lid;
    m.rough = mix(m.rough, 1.0, step(0.5, lid));
  }
  // thick lashes along the upper one, thickest outside, and all there is of a shut eye
  let lash = abs(up - upper) * ball.w - mix(0.0040, 0.0062, clamp(out * 0.5 + 0.5, 0.0, 1.0)) * (1.0 + 0.25 * shut);
  let line = smoothstep(aa, -aa, lash);
  m.color = mix(m.color, vec3f(0.022, 0.012, 0.010), line);
  m.glow *= 1.0 - line;
  m.rough = mix(m.rough, 1.0, step(0.5, line));
