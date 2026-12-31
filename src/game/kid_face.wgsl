  // His skin, and what is painted on it. The eyes are balls of their own: kid_eye.wgsl.
  let hy = abs(h.y);
  let side = select(-1.0, 1.0, h.y > 0.0);
  let RED = vec3f(0.84, 0.16, 0.10) * (0.35 + 0.95 * skin.r); // not so bright on who is darker
  let DARK = vec3f(0.030, 0.014, 0.012);
  var c = skin * (0.95 + 0.08 * noise(h * 24.0));

  // Cheeks and nose, as red as if it were always winter; and all of him, when he has had enough
  let cheek = 1.0 - smoothstep(0.012, 0.056, length(vec2f(hy - 0.092, h.z + 0.062)));
  let nose = 1.0 - smoothstep(nose_at.w * 0.95, nose_at.w * 1.25, length(h - nose_at.xyz));
  c = mix(c, RED, clamp(0.68 * cheek + 0.72 * nose + sore * 0.30 + 0.25 * cheek * puff, 0.0, 0.85));
  c = mix(c, skin * vec3f(0.62, 1.05, 0.75), 0.45 * swirl * (1.0 - nose)); // green, when his head goes round
  c = mix(c, skin * vec3f(0.62, 0.90, 1.30), 0.50 * wet * (1.0 - nose));
  if (h.x > 0.02) {
    // Freckles, over his cheeks and across his nose
    let g = vec2f(h.y, h.z) * 88.0;
    let at = floor(g);
    let spot = vec2f(hash3(vec3f(at, 1.0)), hash3(vec3f(at, 5.0))) * 0.56 + 0.22;
    let there = step(0.52, hash3(vec3f(at, 9.0))) * (1.0 - smoothstep(0.024, 0.052, length(vec2f((hy - 0.078) * 0.75, h.z + 0.054))));
    c = mix(c, skin * vec3f(0.50, 0.33, 0.26), 0.75 * there * (1.0 - smoothstep(0.12, 0.24, length(fract(g) - spot))) * (1.0 - smoothstep(0.004, 0.012, aa)));

    // His fringe, cut with a knife
    let lock = abs(fract(h.y * 15.0 + 0.32) - 0.5) * 2.0;
    c = mix(c, hair * (0.7 + 0.5 * noise(h * vec3f(20.0, 90.0, 20.0))), smoothstep(-aa, aa, h.z - (0.066 + 0.026 * lock - 0.16 * hy)));

    // The dark line his eyes sit in, and lashes that stand out from it
    let ball = select(ball_r, ball_l, h.y > 0.0);
    let q = h - ball.xyz;
    let rim = length(q) - ball.w;
    let round = atan2(q.z, q.y * side);
    let flick = 0.011 * (1.0 - smoothstep(0.0, 0.55, abs(fract(round * 2.6 + 0.2) - 0.5) * 2.0)) * smoothstep(-0.25, 0.10, round) * (1.0 - smoothstep(0.95, 1.35, round));
    if (sore > 0.55 && h.y < 0.0) { c = mix(c, vec3f(0.13, 0.05, 0.17), 0.80 * (1.0 - smoothstep(0.008, 0.028, rim + 0.006 * noise(h * 60.0)))); } // a black eye
    c = mix(c, DARK, smoothstep(aa, -aa, rim - 0.0030 - flick));

    // His mouth: a line that bends with how he feels, and opens downward. A smile shows his teeth, and what is between them
    let glad = max(smile, 0.0);
    let wide = 0.040 + 0.026 * glad - 0.012 * mouth * (1.0 - glad);
    let my0 = h.y + 0.004;
    let mx = my0 / wide;
    let top = -0.094 - 0.006 * glad + 0.004 * mouth + (0.026 * smile - 0.004 * mouth) * mx * mx;
    let grin = smoothstep(0.35, 0.80, smile);
    let deep = max(0.046 * mouth, 0.0200 * grin);
    let bend = sqrt(max(1.0 - mx * mx, 0.0));
    let my = h.z - top;
    let hole = max(max(my, -deep * bend - my), abs(my0) - wide);
    let lips = max(abs(my + deep * bend * 0.5) - deep * bend * 0.5 - 0.0040, abs(my0) - wide - 0.0035);
    c = mix(c, mix(vec3f(0.20, 0.035, 0.03), vec3f(0.12, 0.05, 0.12), wet), smoothstep(aa, -aa, lips));
    // dimples, where it ends
    let dent = length(vec2f(abs(my0) - wide - 0.004, h.z - (-0.094 + 0.020 * smile)) * vec2f(1.0, 0.55)) - 0.0042;
    c = mix(c, skin * vec3f(0.55, 0.32, 0.26), 0.7 * grin * smoothstep(aa * 2.0, -aa * 2.0, dent));
    if (deep > 0.002) {
      let back = length(vec2f(my0, my + deep) / vec2f(0.026, 0.017)) - 1.0;
      var in_ = mix(vec3f(0.050, 0.008, 0.010), vec3f(0.62, 0.10, 0.11), (1.0 - smoothstep(-0.15, 0.15, back)) * smoothstep(0.15, 0.4, mouth));
      let gap = abs(my0 + 0.002) - 0.0075; // one could post a letter in it
      let split = abs(abs(my0 + 0.002) - 0.0245) - 0.0009;
      let long = mix(0.0165, 0.0115, smoothstep(0.022, 0.026, abs(my0)));
      let teeth = max(max(-my - long, -gap), max(-split, abs(my0) - wide * 0.86));
      in_ = mix(in_, vec3f(0.94, 0.90, 0.76), smoothstep(aa, -aa, teeth) * max(grin, smoothstep(0.25, 0.5, mouth)));
      c = mix(c, in_, smoothstep(aa, -aa, hole));
    }

    // Plasters: one, and then another
    if (sore > 0.25) {
      let turned = mat2x2f(0.86, 0.50, -0.50, 0.86);
      for (var k = 0; k < 2; k++) {
        if (k == 1 && sore < 0.8) { break; }
        let o = select(vec2f(-0.030, 0.052), vec2f(0.106, -0.072), k == 0);
        var w = (vec2f(h.y, h.z) - o) * turned;
        if (k == 1) { w = w.yx; }
        let l = abs(w) - vec2f(0.027, 0.0105) + 0.006;
        let body = length(max(l, vec2f(0.0))) - 0.006;
        c = mix(c, vec3f(0.80, 0.50, 0.30), smoothstep(aa, -aa, body));
        c = mix(c, vec3f(0.92, 0.76, 0.58), smoothstep(aa, -aa, max(body, abs(w.x) - 0.010)));
        c = mix(c, vec3f(0.45, 0.24, 0.13), smoothstep(aa, -aa, max(body + 0.003, max(length(fract(w * 160.0) - 0.5) * 0.00625 - 0.0012, 0.013 - abs(w.x)))));
      }
    }
  } else {
    c = mix(c, hair, 0.6 * smoothstep(0.0, 0.03, h.z + 0.03));
  }
  m.color = c;
