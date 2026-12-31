package game

import "core:fmt"
import "core:math"

import "prowess:sea"
import s "prowess:shape"
import "prowess:world"

// Where the brawl is: a small round island, a few things to hide behind, and a few to trip over.
//
// The ground is the top of a big ball. That is what Box3D and the ray tracer both know best: exact in the one, and one line of arithmetic in
// the other. Grass, sand and the wet edge are only its paint.

ISLAND_R :: f32(16) // m, of the ball
ISLAND_SHORE :: f32(5.5) // m from the middle to where the sea begins when it is calm
ISLAND_DEEP :: f32(0.7) // m of water: who is in it up to there is out
ISLAND_LOW :: f32(-15.0250) // y of the ball's middle: -sqrt(R*R - SHORE*SHORE). The top is 0.975 m over the sea

LOOSE :: 4 // things that lie about

Loose :: struct {
	id:   world.Id,
	home: world.Vec3, // it falls from here when the sea has had it for a while
	lost: f32, // seconds in the sea
}

@(private = "file")
turf, boulder, bark, frond, husk, beach, plank: s.Material_Id
@(private = "file")
rock_a, rock_b, trunk, leaf, coconut, beach_ball, jetty, tuft: s.Shape

// y of the ground there, and under the sea of its bottom.
ground :: proc(x, z: f32) -> f32 {
	return math.sqrt(max(ISLAND_R * ISLAND_R - x * x - z * z, 0)) + ISLAND_LOW
}

@(private = "file")
materials :: proc() {
	if turf != 0 do return
	// The roll of a ball counts times the bigger of the two radii, and this one has sixteen metres. So two thousandths are three centimetres, and
	// that is what keeps a coconut on a slope
	turf = s.material({name = "island", color = {0.10, 0.20, 0.035}, rough = 0.95, density = 1600, bounce = 0.1, friction = 0.7, roll = 0, pitch = 60, ring = 0.03, code = fmt.aprintf(TURF, ISLAND_LOW)})
	boulder = s.material({name = "boulder", color = {0.20, 0.19, 0.18}, rough = 0.85, density = 2700, bounce = 0.25, friction = 0.5, roll = 0, pitch = 220, ring = 0.10, code = BOULDER})
	bark = s.material({name = "bark", color = {0.25, 0.16, 0.09}, rough = 0.9, density = 700, bounce = 0.3, friction = 0.6, roll = 0, pitch = 190, ring = 0.14, code = BARK})
	frond = s.material({name = "frond", color = {0.07, 0.21, 0.03}, rough = 0.6, density = 300, pitch = 200, ring = 0.05, code = FROND})
	husk = s.material({name = "coconut", color = {0.16, 0.075, 0.03}, rough = 0.8, density = 620, bounce = 0.35, friction = 0.5, roll = 0.002, pitch = 300, ring = 0.08, code = HUSK})
	beach = s.material({name = "beach ball", color = {0.85, 0.83, 0.78}, rough = 0.22, density = 22, bounce = 0.78, friction = 0.5, roll = 0.0022, pitch = 60, ring = 0.15, code = BEACH})
	plank = s.material({name = "plank", color = {0.34, 0.24, 0.15}, rough = 0.8, density = 600, bounce = 0.2, friction = 0.6, roll = 0, pitch = 170, ring = 0.18, code = PLANK})
}

// How high over the sea decides what grows: grass, sand, wet sand, and at the last a line of what the waves left behind. The border wanders, by a
// noise with three sizes of lobes in it. What is smaller than a point of the picture is left out, or it would flicker.
@(private = "file")
TURF :: `
  let high = p.y + %.4f;
  let wander = 0.20 * (noise(p * 0.9) - 0.5) + 0.11 * (noise(p * 3.1 + 4.0) - 0.5) + 0.05 * (noise(p * 11.0) - 0.5);
  let fine = 1.0 - smoothstep(0.004, 0.03, grain);
  let finer = 1.0 - smoothstep(0.0012, 0.008, grain);
  // blades: a noise that is drawn out along one way, in a place that is bent a little. To turn the way itself draws rings round the middle
  let bent = p.xz + 0.35 * vec2f(noise(p * 1.6 + 9.0), noise(p * 1.6 + 40.0));
  let along = vec2f(0.825, 0.565);
  let q = vec2f(dot(bent, along), dot(bent, vec2f(-along.y, along.x)));
  let blade = noise(vec3f(q.x * 11.0, q.y * 70.0, 2.0)) * finer + 0.5 * (1.0 - finer);
  let clump = noise(p * 5.0 + 2.0);
  var grass = mix(vec3f(0.036, 0.092, 0.014), vec3f(0.150, 0.232, 0.036), 0.55 * clump + 0.45 * noise(p * 1.3));
  grass *= 0.55 + 0.9 * blade * (0.6 + 0.4 * clump);
  grass = mix(grass, vec3f(0.30, 0.29, 0.07), 0.35 * smoothstep(0.62, 0.85, noise(p * 2.2 + 17.0)));
  // daisies, few and in families
  let cell = floor(p.xz * 7.0);
  let who = hash3(vec3f(cell, 3.0));
  let spot = length(fract(p.xz * 7.0) - 0.25 - 0.5 * vec2f(who, hash3(vec3f(cell, 8.0)))) / 7.0;
  let there = step(0.80, hash3(vec3f(cell, 5.0))) * smoothstep(0.52, 0.66, noise(p * 0.9 + 31.0)) * fine;
  grass = mix(grass, vec3f(0.85, 0.84, 0.78), there * (1.0 - smoothstep(0.016, 0.016 + grain, spot)));
  grass = mix(grass, vec3f(0.80, 0.50, 0.04), there * (1.0 - smoothstep(0.006, 0.006 + grain, spot)));
  // sand, with ripples across the slope and grains in it
  let speck = noise(p * 160.0) * finer + 0.5 * (1.0 - finer);
  var sand = mix(vec3f(0.56, 0.41, 0.23), vec3f(0.76, 0.60, 0.38), 0.5 * noise(p * 2.0) + 0.5 * noise(p * 9.0));
  sand *= 0.80 + 0.40 * speck;
  sand *= 1.0 - 0.10 * fine * sin(high * 95.0 + 5.0 * noise(p * 1.7));
  let wet = 1.0 - smoothstep(0.09, 0.17, high + 0.35 * wander);
  sand = mix(sand, sand * vec3f(0.42, 0.40, 0.40), wet);
  // what the last big wave left: shells and foam that has dried
  let line_ = 1.0 - smoothstep(0.012, 0.034, abs(high - 0.20 - 0.45 * wander));
  let bits = smoothstep(0.60, 0.74, noise(p * 26.0)) * fine;
  sand = mix(sand, mix(vec3f(0.86, 0.80, 0.72), vec3f(0.80, 0.50, 0.40), step(0.5, noise(p * 9.0 + 3.0))), line_ * bits);
  let green = smoothstep(-0.012, 0.012 + grain, high - 0.44 - wander * 1.3 + 0.05 * (blade - 0.5));
  // the turf ends in an edge, and that throws a little shade
  sand *= 1.0 - 0.35 * smoothstep(-0.05, 0.0, high - 0.44 - wander * 1.3);
  m.color = mix(sand, grass, green);
  m.rough = mix(0.95, 0.28, wet * (1.0 - green));`

@(private = "file")
BOULDER :: `
  let k = 0.5 * noise(p * 3.0) + 0.3 * noise(p * 9.0) + 0.2 * noise(p * 31.0);
  m.color = mix(vec3f(0.115, 0.108, 0.105), vec3f(0.34, 0.32, 0.29), k);
  let crack = abs(noise(p * 2.3 + 5.0) - 0.5);
  m.color *= 0.55 + 0.45 * smoothstep(0.0, 0.03, crack);
  let moss = smoothstep(0.55, 0.85, n.y + 0.7 * (noise(p * 5.0) - 0.5));
  m.color = mix(m.color, mix(vec3f(0.05, 0.11, 0.015), vec3f(0.14, 0.20, 0.035), noise(p * 14.0)), moss * 0.9);`

@(private = "file")
BARK :: `
  let ring = fract(p.y * 7.5 + 0.35 * noise(p * vec3f(6.0, 1.0, 6.0)));
  m.color = mix(vec3f(0.10, 0.062, 0.035), vec3f(0.33, 0.235, 0.145), smoothstep(0.0, 0.35, ring)) * (0.75 + 0.5 * noise(p * vec3f(40.0, 6.0, 40.0)));`

@(private = "file")
FROND :: `
  let rib = abs(p.z);
  let comb = sin((p.x - rib * 1.4) * 95.0);
  m.color = mix(vec3f(0.030, 0.115, 0.014), vec3f(0.120, 0.300, 0.040), 0.5 + 0.5 * comb * (1.0 - smoothstep(0.004, 0.02, grain)));
  m.color = mix(vec3f(0.30, 0.34, 0.09), m.color, smoothstep(0.006, 0.012 + grain, rib));
  m.color = mix(m.color, vec3f(0.34, 0.27, 0.07), 0.6 * smoothstep(0.75, 1.15, p.x));`

@(private = "file")
HUSK :: `
  m.color *= 0.55 + 0.9 * noise(p * vec3f(90.0, 14.0, 90.0));
  // the three eyes that every coconut looks surprised with
  let a = min(length(n - normalize(vec3f(0.42, 0.25, 0.9))), length(n - normalize(vec3f(-0.42, 0.25, 0.9))));
  let b = length((n - normalize(vec3f(0.0, -0.28, 0.95))) * vec3f(0.8, 1.0, 1.0));
  m.color = mix(vec3f(0.012, 0.007, 0.004), m.color, smoothstep(0.15, 0.17, min(a, b)));`

@(private = "file")
BEACH :: `
  let a = (atan2(n.z, n.x) / 6.2832 + 0.5) * 6.0;
  let i = i32(floor(a)) % 6;
  var c = vec3f(0.86, 0.84, 0.80);
  if (i == 1) { c = vec3f(0.80, 0.055, 0.035); }
  if (i == 3) { c = vec3f(0.95, 0.56, 0.03); }
  if (i == 5) { c = vec3f(0.03, 0.24, 0.68); }
  m.color = mix(vec3f(0.86, 0.84, 0.80), c, smoothstep(0.0, 0.01, 0.955 - abs(n.y)));`

@(private = "file")
PLANK :: `
  let one = hash3(vec3f(floor(p.x / 0.3 + 0.5), 1.0, 4.0));
  let g = vec3f(p.x * 26.0, p.y * 26.0, p.z * 1.8) + one * 20.0;
  m.color = mix(vec3f(0.17, 0.115, 0.07), vec3f(0.44, 0.33, 0.22), 0.55 * noise(g) + 0.25 * noise(g * 2.7) + 0.2 * one);`

@(private = "file")
shapes :: proc() {
	if rock_a != 0 do return
	materials()
	lump :: proc(half: world.Vec3, round: f32, at, axis: world.Vec3, degrees: f32) -> s.Shape {
		return s.move(s.turn(s.box(half, round), axis, degrees), at)
	}
	// round only as far as a hull can follow: see `prowess agree`. So a boulder is several that grew together, each turned another way
	rock_a = s.paint(s.join(
		lump({0.52, 0.36, 0.42}, 0.085, {0, 0.08, 0}, {0.3, 1, 0.5}, 24),
		lump({0.42, 0.40, 0.40}, 0.085, {-0.08, 0.10, -0.04}, {0.8, 0.5, 0.3}, 47),
		lump({0.34, 0.26, 0.30}, 0.080, {0.52, -0.04, 0.22}, {1, 0.4, 0.2}, 35),
	), boulder)
	rock_b = s.paint(s.join(
		lump({0.36, 0.50, 0.34}, 0.080, {0, 0.12, 0}, {0.6, 0.2, 1}, 17),
		lump({0.38, 0.38, 0.36}, 0.080, {0.05, 0.05, 0.05}, {0.3, 1, 0.7}, 52),
		lump({0.28, 0.20, 0.26}, 0.070, {-0.38, -0.12, 0.28}, {0.2, 1, 0.6}, 50),
	), boulder)
	// it grew toward the light, and then thought better of it
	trunk = s.paint(s.join(
		s.capsule({0, -0.3, 0}, {0.16, 0.5, 0}, 0.155),
		s.capsule({0.16, 0.5, 0}, {0.46, 1.2, 0}, 0.125),
		s.capsule({0.46, 1.2, 0}, {0.82, 1.9, 0}, 0.108),
		s.capsule({0.82, 1.9, 0}, {1.12, 2.65, 0}, 0.095),
		s.capsule({1.12, 2.65, 0}, {1.26, 3.3, 0}, 0.085),
	), bark)
	// a slice of a thin shell: where the walls of two wide pipes and a ball have something in common. Nobody touches it, so it may be hollow
	shell := s.cut(s.move(s.sphere(1.15), {0.35, -1.15, 0}), s.move(s.sphere(1.125), {0.35, -1.15, 0}))
	leaf = s.paint(s.common(shell, s.move(s.cylinder(1.30, 1.2), {0.62, 0, 1.10}), s.move(s.cylinder(1.30, 1.2), {0.62, 0, -1.10}), s.move(s.box({0.75, 1.2, 0.3}), {0.72, 0, 0})), frond)
	coconut = s.paint(s.sphere(0.13), husk)
	beach_ball = s.paint(s.sphere(0.36), beach)
	board :: proc(i: int) -> s.Shape {
		x := f32(i) * 0.30
		return s.move(s.turn(s.box({0.138, 0.025, 0.62 + 0.03 * f32(i * 7 % 3)}, 0.008), {0, 1, 0}, f32(i * 5 % 7) - 3), {x, 0.006 * f32(i * 3 % 4), 0})
	}
	post :: proc(x, z, top: f32) -> s.Shape {return s.capsule({x, -1.4, z}, {x + 0.03, top, z}, 0.055)}
	jetty = s.paint(s.join(
		s.join(board(0), board(1), board(2), board(3), board(4), board(5), board(6), board(7)),
		s.join(post(0.9, 0.55, -0.02), post(0.9, -0.55, 0.30), post(2.05, 0.55, 0.34), post(2.05, -0.55, -0.02)),
		s.move(s.box({1.05, 0.03, 0.05}), {1.05, -0.055, 0.42}),
		s.move(s.box({1.05, 0.03, 0.05}), {1.05, -0.055, -0.42}),
	), plank)
	blade :: proc(yaw, tip, tall: f32) -> s.Shape {
		a := math.to_radians(yaw)
		return s.capsule({0.03 * math.cos(a), -0.03, 0.03 * math.sin(a)}, {tip * math.cos(a), tall, tip * math.sin(a)}, 0.007)
	}
	tuft = s.paint(s.join(blade(10, 0.12, 0.17), blade(80, 0.09, 0.22), blade(150, 0.13, 0.15), blade(215, 0.07, 0.24), blade(290, 0.12, 0.19)), frond)
}

// Puts all of it into the world, and hands back what lies about loose.
island_put :: proc(w: ^world.World) -> (loose: [LOOSE]Loose) {
	shapes()
	w.sky = .Day
	w.sea = sea.make_sea(level = 0, longest = 9, rough = 0.55, way = 35)
	_ = world.put(w, {name = "island", shape = s.paint(s.sphere(ISLAND_R), turf), at = {0, ISLAND_LOW, 0}})
	stand :: proc(w: ^world.World, name: string, shape: s.Shape, x, z, up, yaw: f32, size: f32 = 1, ghost := false) {
		_ = world.put(w, {name = name, shape = shape, at = {x, ground(x, z) + up, z}, rot = about_y(math.to_radians(yaw)), size = size, ghost = ghost})
	}
	stand(w, "rock", rock_a, -3.0, -1.7, 0.05, 40)
	stand(w, "rock", rock_b, 2.1, -3.3, 0.0, -30)
	stand(w, "rock", rock_a, 1.7, 4.2, -0.12, 160, 0.62)
	PALM :: world.Vec3{-1.9, 0, 3.1}
	stand(w, "palm", trunk, PALM.x, PALM.z, 0, 60)
	top := world.Vec3{PALM.x, ground(PALM.x, PALM.z), PALM.z} + s.rotate(about_y(math.to_radians(f32(60))), {1.27, 3.36, 0})
	for i in 0 ..< 8 {
		q := about_y(f32(i) * math.TAU / 8 + 0.2 * f32(i % 3)) * about_z(0.28 - 0.17 * f32(i % 3))
		_ = world.put(w, {name = "leaf", shape = leaf, at = top + {0, 0.03 * f32(i % 2), 0}, rot = q, ghost = true, size = 1.05 + 0.12 * f32(i * 2 % 3)})
	}
	{
		a := math.to_radians(f32(-20))
		x, z := 4.55 * math.cos(a), -4.55 * math.sin(a)
		_ = world.put(w, {name = "jetty", shape = jetty, at = {x, ground(x, z) + 0.01, z}, rot = about_y(a)})
	}
	for p, i in ([?][2]f32{{-3.45, -1.0}, {2.65, -2.9}, {-1.6, 2.75}, {0.9, -2.2}, {-2.2, 0.9}, {3.1, 1.2}}) do stand(w, "tuft", tuft, p.x, p.y, 0, f32(i) * 70, 0.8 + 0.25 * f32(i % 3), true)
	loose = {
		{home = top + {0.3, -0.45, 0.1}},
		{home = top + {-0.25, -0.45, 0.25}},
		{home = top + {0.0, -0.45, -0.35}},
		{home = {0.6, 6, -1.2}},
	}
	for &l, i in loose {
		ball := i == LOOSE - 1
		x, z := ball ? f32(1.7) : -0.9 + 0.5 * f32(i), ball ? f32(-1.1) : 3.3 - 0.9 * f32(i)
		l.id = world.put(w, {name = ball ? "beachball" : "coconut", shape = ball ? beach_ball : coconut, moves = true, at = {x, ground(x, z) + (ball ? 0.37 : 0.14), z}})
	}
	return
}

// The sea gives back what it took, after a while.
loose_step :: proc(w: ^world.World, loose: []Loose) {
	for &l in loose {
		t := world.get(w, l.id)
		if t == nil do continue
		out := math.sqrt(t.at.x * t.at.x + t.at.z * t.at.z)
		l.lost = out > ISLAND_SHORE + 0.5 ? l.lost + world.DT : 0
		if l.lost > 6 || out > 30 || t.at.y < -6 {
			world.move_to(t, l.home)
			l.lost = 0
		}
	}
}

about_y :: proc "contextless" (a: f32) -> world.Quat {
	sn, cs := math.sincos(a / 2)
	return quaternion(w = cs, x = 0, y = sn, z = 0)
}
about_z :: proc "contextless" (a: f32) -> world.Quat {
	sn, cs := math.sincos(a / 2)
	return quaternion(w = cs, x = 0, y = 0, z = sn)
}
