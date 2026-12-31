package game

import "core:fmt"
import "core:math"
import "core:strings"

import s "prowess:shape"
import "prowess:world"

// What a kid is made of: his shapes, his cloth and his colours. How he moves is in kid_moves.odin.
//
// He is Yearning's kid, half as big again and sillier: his head, clothes and face were worked out there. Each piece of him is stiff and has a
// frame of its own, with the joint it hangs from at its origin; right is x, up is y, and his front is -z. A bone lies along its y.

KID_TALL :: f32(1.45) // m, to the top of his cap
KID_EYE :: f32(1.13) // m, his eyes over his soles, when he stands: where to look from
KID_MIDDLE :: f32(0.70) // m, what he turns about when he tumbles
KID_BIG :: f32(1.6) // times the numbers in which his head was drawn: `kid_h` and the first lines of kid_face.wgsl

// His bones, metres
KID_HIP :: f32(0.52) // the middle of his hips over his soles, standing
KID_SPINE :: f32(0.32) // from there to where his neck begins
KID_NECK :: f32(0.105) // his neck, longer and thinner than is good for that head
KID_SKULL :: f32(0.215) // from the top of it to the middle of his skull
KID_ARM :: f32(0.25) // each of its two bones. His hands hang by his knees
KID_LEG :: f32(0.205)
KID_ANKLE :: f32(0.128) // over the sole
KID_SHOULDER :: world.Vec3{0.142, 0.252, 0} // the right one, in the frame of his chest
KID_HIP_WIDE :: f32(0.088)
KID_KNOT :: world.Vec3{-0.055, 0.005, -0.118} // where the ends of the scarf hang from, in the frame of the scarf

Kid_Part :: enum {
	Head,
	Brow_L,
	Brow_R,
	Ear_L,
	Ear_R,
	Cheek_L, // these three only when there is something in them
	Cheek_R,
	Tongue,
	Cap,
	Crown,
	Scarf,
	Tail,
	Chest,
	Skirt_L, // in two, since each half goes with a leg
	Skirt_R,
	Upper_L,
	Upper_R,
	Sleeve_R, // more of it, between the two, when he reaches out farther than his arm is long
	Fore_L,
	Fore_R,
	Hand_L,
	Hand_R,
	Thigh_L,
	Thigh_R,
	Shin_L,
	Shin_R,
	Boot_L,
	Boot_R,
	Star_A,
	Star_B,
	Star_C,
}

// Who he is, 0xRRGGBB as a screen has them. The spots are those on the scarf.
Kid_Hue :: struct {
	coat, cap, scarf, spots, legs, boots, skin, hair: u32,
}

// The first is the one from Yearning. The coats are what tells them apart from far off: no two are of one colour, and none is that of sand.
@(rodata)
KID_HUES := [HUES]Kid_Hue {
	{coat = 0x6E4028, cap = 0xA98556, scarf = 0xD9261A, spots = 0xFFF2DC, legs = 0x56565E, boots = 0x4A2E1E, skin = 0xD98C6A, hair = 0x4A2815},
	{coat = 0xE8A912, cap = 0xD98E12, scarf = 0x2458C8, spots = 0xFFFFFF, legs = 0x3C5674, boots = 0xC23B22, skin = 0xE6A488, hair = 0xD9742A},
	{coat = 0x2F8A3C, cap = 0x2C6B3A, scarf = 0xF58A1C, spots = 0xFFF3C8, legs = 0x6B5238, boots = 0x2E2A28, skin = 0x84502F, hair = 0x1C1310},
	{coat = 0xB82024, cap = 0x7E1822, scarf = 0xDCD6C6, spots = 0xB82024, legs = 0x34384A, boots = 0x2A2A30, skin = 0xEBB29C, hair = 0xEFC95E},
	{coat = 0x6A38AC, cap = 0x532A8C, scarf = 0xF8D338, spots = 0xFFFFFF, legs = 0x4C4658, boots = 0x5A3A22, skin = 0xB8704C, hair = 0x2A1912},
	{coat = 0x246CC0, cap = 0x1D4688, scarf = 0xD8D8D0, spots = 0x246CC0, legs = 0x8A7A5C, boots = 0x6A3E20, skin = 0xE09A80, hair = 0x864820},
	{coat = 0xE2649C, cap = 0xC93F80, scarf = 0x3CC4AC, spots = 0xFFFFFF, legs = 0x5C4468, boots = 0xE8B030, skin = 0x653A24, hair = 0x140E0E},
	{coat = 0xD2D4CE, cap = 0x1C9C9C, scarf = 0x8E36B8, spots = 0xFBE36A, legs = 0x3E6E70, boots = 0x34302E, skin = 0xD08A66, hair = 0xB2381A},
}

kid_shapes: [Kid_Part]s.Shape

// Shapes and materials, once. Call it when a scene begins.
kid_make :: proc() {
	if kid_shapes[.Head] != 0 do return
	cloth :: proc(name, code: string, rough: f32 = 1) -> s.Material_Id {
		return s.material({name = name, code = strings.contains(code, "skins") ? code : strings.concatenate({KID_DYES, code}), color = {0.5, 0.5, 0.5}, rough = rough, density = 300, bounce = 0.2, friction = 0.7, roll = 0.02, pitch = 90, ring = 0.03})
	}
	who := kid_who()
	face := cloth("kid's face", strings.concatenate({who, #load("kid_face.wgsl", string)}))
	eye := cloth("kid's eye", strings.concatenate({who, #load("kid_eye.wgsl", string)}), 0.03)
	hair := cloth("kid's hair", strings.concatenate({who, KID_HAIR}))
	skin := cloth("kid's skin", KID_SKIN)
	ear := cloth("kid's ear", KID_EAR)
	brow := cloth("kid's brow", `m.color = a * 0.45;`)
	tongue := cloth("kid's tongue", KID_TONGUE, 0.35)
	tweed := cloth("tweed", KID_TWEED)
	coat := cloth("coat", KID_COAT)
	hem := cloth("coat's skirt", KID_SKIRT)
	sleeve := cloth("sleeve", KID_SLEEVE)
	lining := cloth("lining", KID_LINING)
	spotted := cloth("scarf", KID_SPOTS)
	trouser := cloth("trouser", KID_TROUSER)
	rag := cloth("rag", KID_RAG)
	sock := cloth("sock", KID_SOCK)
	boot := cloth("boot", KID_BOOT, 0.5)
	sole := cloth("sole", `m.color = vec3f(0.42, 0.30, 0.17) * (0.75 + 0.4 * noise(p * 60.0)); if (n.y < -0.6) { m.color *= 0.55; }`)
	paper := s.material({name = "gold paper", color = {0.95, 0.52, 0.05}, glow = 0.12, rough = 0.25, density = 300, pitch = 300, ring = 0.1}) // real gold shows nothing but the sky
	star := s.material({name = "seen stars", color = {1.0, 0.50, 0.03}, glow = 1.1, rough = 1, density = 100, pitch = 900, ring = 1})

	ball :: proc(r: f32, at: world.Vec3) -> s.Shape {return s.move(s.sphere(r), at)}

	// His head: a skull, two cheeks and a chin that flow together, and a nose stuck on it.
	h :: proc(ahead, left, up: f32) -> world.Vec3 {return kid_h({ahead, left, up})}
	K :: KID_BIG
	flesh := s.melt(0.05 * K, ball(0.136 * K, h(-0.008, 0, 0.012)), ball(0.086 * K, h(0.036, 0.058, -0.054)), ball(0.086 * K, h(0.036, -0.058, -0.054)), ball(0.046 * K, h(0.062, 0, -0.096)))
	nose := ball(KID_NOSE.w * K, h(KID_NOSE.x, KID_NOSE.y, KID_NOSE.z))
	eyes := s.join(ball(KID_EYE_L.w * K, h(KID_EYE_L.x, KID_EYE_L.y, KID_EYE_L.z)), ball(KID_EYE_R.w * K, h(KID_EYE_R.x, KID_EYE_R.y, KID_EYE_R.z)))
	lock :: proc(a, b: world.Vec3, r: f32) -> s.Shape { // thick at a, and nothing at b
		p, q := kid_h(a), kid_h(b)
		l := s.length(q - p)
		way := (q - p) / l
		return s.move(s.turn(s.cone(r * K, 0.003, l / 2), s.cross({0, 1, 0}, way), math.to_degrees(math.acos(way.y))), (p + q) / 2)
	}
	// close to his skull at the back, and tufts that get out from under the cap
	mop := s.melt(
		0.012 * K,
		s.cut(ball(0.147 * K, h(-0.012, 0, 0.006)), ball(0.30 * K, h(0.2336, 0, -0.1752))),
		s.join(lock({0.018, 0.122, 0.058}, {0.052, 0.172, -0.020}, 0.026), lock({0.018, -0.122, 0.058}, {0.046, -0.176, -0.006}, 0.026)),
		s.join(lock({0.056, 0.104, 0.066}, {0.100, 0.142, 0.004}, 0.024), lock({0.056, -0.104, 0.066}, {0.092, -0.146, 0.016}, 0.024)),
		s.join(lock({-0.085, 0.066, -0.040}, {-0.178, 0.112, -0.062}, 0.034), lock({-0.085, -0.066, -0.040}, {-0.182, -0.098, -0.044}, 0.034), lock({-0.100, 0, -0.050}, {-0.190, 0.008, -0.088}, 0.036)),
	)
	kid_shapes[.Head] = s.join(s.paint(s.melt(0.008 * K, flesh, nose), face), s.paint(eyes, eye), s.paint(mop, hair))
	kid_shapes[.Brow_L] = s.paint(s.melt(0.02, s.capsule({-0.038, -0.004, 0.006}, {0, 0.004, 0}, 0.0135), s.capsule({0, 0.004, 0}, {0.038, -0.004, 0.006}, 0.0135)), brow)
	kid_shapes[.Brow_R] = kid_shapes[.Brow_L]
	// out along x. Round, so the left one is the right one upside down
	kid_shapes[.Ear_L] = s.paint(s.cut(s.move(s.turn(s.cylinder(0.078, 0.021, 0.021), {1, 0, 0}, 90), {0.050, 0, 0}), ball(0.075, {0.056, 0, -0.080})), ear)
	kid_shapes[.Ear_R] = kid_shapes[.Ear_L]
	kid_shapes[.Cheek_L] = s.paint(s.sphere(0.105), cloth("kid's cheek", KID_CHEEK))
	kid_shapes[.Cheek_R] = kid_shapes[.Cheek_L]
	kid_shapes[.Tongue] = s.paint(s.melt(0.02, s.move(s.box({0.031, 0.05, 0.010}, 0.010), {0, -0.035, 0}), s.move(s.turn(s.cylinder(0.037, 0.011, 0.011), {1, 0, 0}, 90), {0, -0.088, 0})), tongue)

	// The cap: a big soft crown that flops back and to one side, on a band, with a stiff peak and a button. Its frame is that of his head.
	crown := s.move(s.turn(s.cylinder(0.186 * K, 0.052 * K, 0.052 * K), {1, 0, 0.25}, 7), h(-0.046, -0.008, 0.112))
	band := s.move(s.cylinder(0.153 * K, 0.030 * K, 0.014 * K), h(-0.012, 0, 0.072))
	peak := s.move(s.turn(s.cylinder(0.122 * K, 0.0100 * K, 0.0100 * K), {1, 0, 0}, -15), h(0.122, 0, 0.064))
	kid_shapes[.Cap] = s.paint(s.join(s.melt(0.03 * K, crown, band, peak), ball(0.022 * K, h(-0.050, -0.012, 0.163))), tweed)
	spikes: [5]s.Shape
	for &p, i in spikes do p = s.turn(s.move(s.join(s.move(s.cone(0.026, 0.004, 0.030), {0, 0.045, 0}), ball(0.0115, {0, 0.080, 0})), {0, 0, -0.066}), {0, 1, 0}, f32(i) * 72)
	kid_shapes[.Crown] = s.paint(s.join(s.cut(s.cylinder(0.075, 0.026, 0.004), s.cylinder(0.062, 0.05)), s.join(..spikes[:])), paper)

	// Wound twice round a neck that one can see is too thin
	kid_shapes[.Scarf] = s.join(
		s.paint(s.join(s.move(s.torus(0.084, 0.041), {0, 0.012, 0}), s.move(s.turn(s.torus(0.076, 0.034), {1, 0, 0.6}, 8), {0, 0.058, 0}), ball(0.036, KID_KNOT)), spotted),
		s.paint(s.capsule({0, 0, 0}, {0, KID_NECK + 0.03, 0}, 0.044), skin),
	)
	kid_shapes[.Tail] = s.paint(s.join(s.move(s.turn(s.box({0.040, 0.105, 0.013}, 0.013), {0, 0, 1}, 9), {0.014, -0.100, 0}), s.move(s.turn(s.box({0.036, 0.075, 0.013}, 0.013), {0.2, 0, 1}, -13), {-0.020, -0.070, -0.014})), spotted)

	// A man's coat cut down, over a belly; what is under the belt is a piece of its own, since it swings
	kid_shapes[.Chest] = s.join(s.paint(s.torus(0.166, 0.017), lining), s.paint(s.melt(0.09, ball(0.160, {0, 0.055, -0.014}), s.capsule({0, 0.06, 0}, {0, 0.235, 0}, 0.118), s.capsule({-0.110, 0.243, 0}, {0.110, 0.243, 0}, 0.068)), coat))
	tails := s.move(s.swell(s.cone(0.214, 0.146, 0.080), 0.014), {0, -0.084, 0})
	kid_shapes[.Skirt_L] = s.paint(s.common(tails, s.move(s.box({0.15, 0.2, 0.3}, 0.012), {-0.140, 0, 0})), hem)
	kid_shapes[.Skirt_R] = s.paint(s.common(tails, s.move(s.box({0.15, 0.2, 0.3}, 0.012), {0.140, 0, 0})), hem)
	kid_shapes[.Upper_L] = s.paint(s.capsule({0, 0, 0}, {0, KID_ARM, 0}, 0.060), sleeve)
	kid_shapes[.Upper_R] = kid_shapes[.Upper_L]
	kid_shapes[.Sleeve_R] = kid_shapes[.Upper_L]
	kid_shapes[.Fore_L] = s.join(s.paint(s.capsule({0, -0.02, 0}, {0, 0.165, 0}, 0.057), sleeve), s.paint(s.move(s.cylinder(0.076, 0.034, 0.018), {0, 0.180, 0}), lining))
	kid_shapes[.Fore_R] = kid_shapes[.Fore_L]

	// The left hand is open, its fingers along y and its palm to the front. The right one is shut round a handle that lies along y.
	finger :: proc(x: f32) -> s.Shape {return s.capsule({x, 0.030, 0}, {x * 1.75, 0.088, -0.010}, 0.0165)}
	kid_shapes[.Hand_L] = s.paint(s.melt(0.016, s.box({0.044, 0.046, 0.024}, 0.022), s.join(finger(-0.030), finger(0), finger(0.030)), s.capsule({0.030, -0.012, 0}, {0.078, 0.030, -0.014}, 0.0165)), skin)
	curl :: proc(y: f32) -> s.Shape {return s.capsule({0.030, y, -0.036}, {-0.030, y, -0.034}, 0.0185)}
	kid_shapes[.Hand_R] = s.paint(s.melt(0.012, s.box({0.050, 0.050, 0.046}, 0.030), s.join(curl(-0.034), curl(0), curl(0.034)), s.capsule({-0.042, 0.010, 0.020}, {-0.030, 0.062, -0.030}, 0.0175)), skin)

	kid_shapes[.Thigh_L] = s.paint(s.capsule({0, 0, 0}, {0, KID_LEG, 0}, 0.070), trouser)
	kid_shapes[.Thigh_R] = kid_shapes[.Thigh_L]
	kid_shapes[.Shin_L] = s.join(
		s.paint(s.capsule({0, 0, 0}, {0, 0.115, 0}, 0.066), trouser),
		s.paint(s.move(s.turn(s.cylinder(0.082, 0.036, 0.022), {1, 0, 1}, 9), {0, 0.018, 0}), rag),
		s.paint(s.capsule({0, 0.12, 0}, {0, KID_LEG, 0}, 0.050), sock),
	)
	kid_shapes[.Shin_R] = kid_shapes[.Shin_L]
	// Somebody else's boots: the toe is where his foot does not reach
	kid_shapes[.Boot_L] = s.join(
		s.paint(s.melt(0.035, s.capsule({0, 0.035, 0.004}, {0, -0.03, 0.006}, 0.066), s.capsule({0, -0.060, 0.020}, {0, -0.058, -0.110}, 0.060), ball(0.080, {0, -0.044, -0.158})), boot),
		s.paint(s.move(s.torus(0.063, 0.016), {0, 0.062, 0.004}), lining),
		s.paint(s.melt(0.02, s.move(s.cylinder(0.082, 0.016, 0.012), {0, -0.112, -0.158}), s.move(s.cylinder(0.064, 0.016, 0.012), {0, -0.112, 0.024}), s.move(s.box({0.056, 0.016, 0.09}, 0.012), {0, -0.112, -0.07})), sole),
	)
	kid_shapes[.Boot_R] = kid_shapes[.Boot_L]
	rays: [5]s.Shape
	for &r, i in rays do r = s.turn(s.capsule({0, 0, 0}, {0, 0.034, 0}, 0.0085), {0, 0, 1}, f32(i) * 72)
	kid_shapes[.Star_A] = s.paint(s.melt(0.02, ..rays[:]), star)
	kid_shapes[.Star_B] = kid_shapes[.Star_A]
	kid_shapes[.Star_C] = kid_shapes[.Star_A]
}

// A place on his head as it was drawn, ahead, left and up from the middle of his skull, in the frame of his head.
kid_h :: proc(p: world.Vec3) -> world.Vec3 {return world.Vec3{-p.y, p.z, -p.x} * KID_BIG}

// Middle and radius, as drawn. kid_eye.wgsl and kid_face.wgsl have them too. His left eye is the bigger one.
KID_EYE_L :: [4]f32{0.094, 0.057, -0.012, 0.051}
KID_EYE_R :: [4]f32{0.099, -0.053, -0.017, 0.041}
KID_NOSE :: [4]f32{0.150, 0.002, -0.054, 0.027}

// ---- His cloth --------------------------------------------------------------------------------------------------------------------------
// Thing.look of all but his head: two colours, 0xRRGGBB each; then how dirty he is, 0..1, and how wet.

@(private = "file")
KID_DYES :: `
  let ua = u32(look.x); let ub = u32(look.y);
  let a = pow(vec3f(f32((ua >> 16u) & 255u), f32((ua >> 8u) & 255u), f32(ua & 255u)) / 255.0, vec3f(2.2));
  let b = pow(vec3f(f32((ub >> 16u) & 255u), f32((ub >> 8u) & 255u), f32(ub & 255u)) / 255.0, vec3f(2.2));
  let aa = max(grain * 0.7, 0.0006);
  let worn = (1.0 - 0.45 * look.w) * (1.0 - 0.6 * look.z * smoothstep(0.45, 0.7, noise(p * 11.0 + 3.0)));
`

// Thing.look of his head is what his face does: kid_face in kid_face.odin packs it. This takes it apart, and goes before each of the three
// looks that are on his head. Lengths in them are those of the drawing.
@(private = "file")
kid_who :: proc() -> string {
	b := strings.builder_make()
	list :: proc(b: ^strings.Builder, name: string, of: [HUES]u32) {
		fmt.sbprintf(b, "  var %s = array<vec3f, %d>(", name, HUES)
		for c, i in of {
			l := kid_light(c)
			fmt.sbprintf(b, "%svec3f(%.4f, %.4f, %.4f)", i > 0 ? ", " : "", l.x, l.y, l.z)
		}
		fmt.sbprintln(b, ");")
	}
	skins, hairs: [HUES]u32
	for h, i in KID_HUES do skins[i], hairs[i] = h.skin, h.hair
	list(&b, "skins", skins)
	list(&b, "hairs", hairs)
	fmt.sbprintfln(&b, "  let KID = %.3f;", KID_BIG)
	fmt.sbprintfln(&b, "  let ball_l = vec4f(%.4f, %.4f, %.4f, %.4f);", KID_EYE_L.x, KID_EYE_L.y, KID_EYE_L.z, KID_EYE_L.w)
	fmt.sbprintfln(&b, "  let ball_r = vec4f(%.4f, %.4f, %.4f, %.4f);", KID_EYE_R.x, KID_EYE_R.y, KID_EYE_R.z, KID_EYE_R.w)
	fmt.sbprintfln(&b, "  let nose_at = vec4f(%.4f, %.4f, %.4f, %.4f);", KID_NOSE.x, KID_NOSE.y, KID_NOSE.z, KID_NOSE.w)
	strings.write_string(&b, KID_WHO)
	return strings.to_string(b)
}

// 0xRRGGBB as light
kid_light :: proc(c: u32) -> (l: world.Vec3) {
	for &v, i in l do v = math.pow(f32((c >> uint(16 - 8 * i)) & 255) / 255, 2.2)
	return
}

@(private = "file")
KID_WHO :: `
  let u = vec4u(look);
  let h = vec3f(-p.z, -p.x, p.y) / KID; // ahead, to his left, up
  let aa = max(grain * 0.7 / KID, 0.0005);
  let who = u.w & 7u;
  let wet = f32((u.w >> 3u) & 63u) / 63.0;
  let swirl = f32((u.w >> 9u) & 63u) / 63.0;
  let sore = f32((u.w >> 15u) & 63u) / 63.0;
  let mouth = f32(u.z & 63u) / 63.0;
  let smile = f32((u.z >> 6u) & 63u) / 31.5 - 1.0;
  let cross_ = f32((u.z >> 12u) & 63u) / 31.5 - 1.0;
  let puff = f32((u.z >> 18u) & 63u) / 63.0;
  let skin = skins[who];
  let hair = hairs[who];
`

@(private = "file")
KID_SKIN :: `m.color = a * (0.94 + 0.10 * noise(p * 30.0)); m.color = mix(m.color, vec3f(0.80, 0.24, 0.15), 0.12 + 0.35 * look.z * noise(p * 22.0));`

@(private = "file")
KID_CHEEK :: `m.color = mix(a, vec3f(0.80, 0.15, 0.09) * (0.35 + 0.95 * a.r), 0.55 * smoothstep(0.1, 0.9, dot(normalize(p), vec3f(0.0, 0.0, -1.0))));`

@(private = "file")
KID_EAR :: `
  let hollow = (1.0 - smoothstep(0.040, 0.052, length(p.xy - vec2f(0.054, 0.0)))) * step(n.z, 0.0);
  m.color = mix(a, vec3f(0.80, 0.22, 0.14), 0.22 + 0.45 * hollow) * (1.0 - 0.45 * hollow);
  m.glow = 0.10; // light comes through them`

@(private = "file")
KID_HAIR :: `m.color = hair * (0.72 + 0.6 * noise(p * vec3f(70.0, 16.0, 70.0))) * (1.0 - 0.4 * wet);`

@(private = "file")
KID_TONGUE :: `m.color = mix(vec3f(0.80, 0.16, 0.17), vec3f(0.50, 0.06, 0.08), (1.0 - smoothstep(0.001, 0.006, abs(p.x))) * step(-0.095, p.y));`

// Of eight pieces sewn to a button, with herringbone in it; the peak and the band are darker.
@(private = "file")
KID_TWEED :: `
  let c = vec3f(-p.z, -p.x, p.y) / 1.6;
  let r = c.xy + vec2f(0.045, 0.012);
  let round = atan2(r.y, r.x) * 1.27324;
  let seam = smoothstep(0.004 + aa, 0.0015, (0.5 - abs(fract(round) - 0.5)) * length(r) * 0.785) * step(0.085, c.z);
  let bones = abs(fract(c.y * 26.0) - 0.5) * 2.0;
  let weave = smoothstep(0.3, 0.7, abs(fract((c.x + c.z) * 60.0 + bones * 1.6) - 0.5) * 2.0);
  m.color = a * mix(0.80 + 0.36 * weave, 0.98, smoothstep(0.004, 0.012, grain)) * (0.84 + 0.30 * noise(p * 40.0));
  m.color = mix(m.color, a * 0.42, 0.8 * seam);
  m.color = mix(m.color, a * 0.55, smoothstep(0.045, 0.060, c.x - 0.09 - 0.9 * max(c.z - 0.075, 0.0)));
  m.color = mix(m.color, b, smoothstep(0.012 + aa, 0.012 - aa, abs(c.z - 0.066)) * step(c.x, 0.112));
  if (length(r) < 0.026 && c.z > 0.150) { m.color = b; }
  if (n.y < -0.75 && c.z < 0.06) { m.color = vec3f(0.10, 0.07, 0.05); }
  m.color *= worn;`

// Heavy cloth, buttoned in front (one is gone), with a patch and a pocket on it.
@(private = "file")
KID_COAT :: `
  m.color = a * (0.80 + 0.34 * noise(p * 26.0)) * (0.94 + 0.12 * noise(p * 130.0));
  if (p.z < 0.0) {
    let edge = abs(p.x - 0.014) - 0.0045;
    m.color = mix(m.color, a * 0.32, smoothstep(aa, -aa, edge));
    for (var i = 0; i < 3; i++) {
      let q = vec2f(p.x + 0.018, p.y - 0.215 + 0.088 * f32(i));
      if (i == 1) { // only the thread is left
        m.color = mix(m.color, vec3f(0.75, 0.70, 0.60), smoothstep(aa, -aa, max(abs(q.x + q.y * 0.6) - 0.0018, abs(q.y) - 0.010)));
        continue;
      }
      let d = length(q);
      m.color = mix(m.color, a * 0.30, smoothstep(aa, -aa, length(q + vec2f(0.002, 0.004)) - 0.0205));
      m.color = mix(m.color, vec3f(0.86, 0.70, 0.40) * (0.75 + 0.35 * smoothstep(0.011, 0.015, d)), smoothstep(aa, -aa, d - 0.0185));
      m.color = mix(m.color, vec3f(0.10, 0.06, 0.03), smoothstep(aa, -aa, abs(abs(q.x) - 0.005) + abs(q.y) - 0.0035));
    }
    let w = abs(vec2f(p.x - 0.088, p.y - 0.045) * mat2x2f(0.98, 0.17, -0.17, 0.98)) - vec2f(0.036, 0.034);
    let patch_ = max(w.x, w.y);
    m.color = mix(m.color, b * (0.8 + 0.3 * noise(p * 60.0)), smoothstep(aa, -aa, patch_));
    let stitch = max(abs(patch_ + 0.005) - 0.0013, 0.35 - abs(fract((p.x + p.y) * 60.0) - 0.5) * 2.0);
    m.color = mix(m.color, vec3f(0.88, 0.82, 0.68), smoothstep(aa, -aa, stitch) * step(patch_, 0.0));
  }
  m.color *= worn;`

// Its lining shows when it flies up.
@(private = "file")
KID_SKIRT :: `
  m.color = a * (0.80 + 0.34 * noise(p * 26.0));
  if (p.z < 0.0) { m.color = mix(m.color, a * 0.32, smoothstep(aa, -aa, abs(p.x - 0.014) - 0.0045)); }
  m.color = mix(m.color, a * 0.40, smoothstep(aa, -aa, abs(p.y + 0.142) - 0.0022));
  let flap = abs(vec2f(abs(p.x) - 0.125, p.y + 0.062)) - vec2f(0.040, 0.030);
  if (p.z < 0.0) { m.color = mix(m.color, a * 0.45, smoothstep(aa, -aa, abs(max(flap.x, flap.y)) - 0.003)); }
  if (n.y < -0.7) { m.color = vec3f(0.55, 0.42, 0.27) * (0.5 + 0.25 * step(0.5, fract((p.x + p.z) * 24.0))); }
  m.color *= worn;`

@(private = "file")
KID_SLEEVE :: `
  m.color = a * (0.80 + 0.34 * noise(p * 26.0)) * (0.92 + 0.12 * smoothstep(-0.4, 0.8, sin(p.y * 95.0 + 5.0 * noise(p * 20.0)))) * worn;`

@(private = "file")
KID_LINING :: `m.color = vec3f(0.62, 0.50, 0.34) * (0.82 + 0.26 * noise(p * 42.0)) * mix(1.0, 0.78, step(0.5, fract(p.y * 55.0))) * worn;`

@(private = "file")
KID_SPOTS :: `
  let cell = p * 21.0 + vec3f(0.35, 0.5, 0.35);
  let spot = (1.0 - smoothstep(0.27, 0.33, length(fract(cell) - 0.5))) * (1.0 - smoothstep(0.012, 0.022, grain));
  m.color = mix(a * (0.80 + 0.30 * noise(p * 26.0)), b, 0.9 * spot);
  if (p.y < -0.165) { m.color *= 0.55 + 0.55 * step(0.45, fract(p.x * 70.0)); } // the fringe, if it is the end of it
  m.color *= worn;`

@(private = "file")
KID_TROUSER :: `
  m.color = a * (0.74 + 0.4 * noise(p * 28.0)) * worn;`

@(private = "file")
KID_RAG :: `m.color = vec3f(0.66, 0.60, 0.48) * (0.60 + 0.40 * (0.5 + 0.5 * sin(dot(p, vec3f(40.0, 230.0, 60.0))))) * worn;`

@(private = "file")
KID_SOCK :: `m.color = mix(b, vec3f(0.85, 0.82, 0.74), step(0.5, fract(p.y * 32.0))) * worn;`

// Laced over a tongue, or it was once; polished by nobody but for the toe, which shines by itself.
@(private = "file")
KID_BOOT :: `
  m.color = a * (0.70 + 0.5 * noise(p * 24.0));
  let cap = smoothstep(aa, -aa, p.z + 0.128);
  m.color = mix(m.color, a * 0.35, smoothstep(aa, -aa, abs(p.z + 0.128) - 0.003));
  m.rough = mix(0.75, 0.32, cap);
  let lace = abs(fract((p.y - p.z) * 26.0 + abs(p.x) * 14.0) - 0.5);
  if (abs(p.x) < 0.030 && p.z < -0.02 && p.z > -0.118 && n.y - n.z > 0.5) { m.color = mix(a * 0.45, vec3f(0.84, 0.78, 0.62), smoothstep(0.30, 0.36, lace)); }
  m.color *= worn;`
