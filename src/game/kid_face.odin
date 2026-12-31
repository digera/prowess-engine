package game

import "core:math"

import s "prowess:shape"
import "prowess:world"

// What a kid remembers, what is loose on him, and what his face does. Everything on springs is here.

Kid_Spring :: struct {
	x, v: f32,
}

@(private)
kid_spring :: proc(o: ^Kid_Spring, to, hz, damp: f32) {
	w := math.TAU * hz
	o.v += (w * w * (to - o.x) - 2 * damp * w * o.v) * world.DT
	o.x += o.v * world.DT
}

// The end of something that swings in the world: a hand, a boot, a scarf.
Kid_Loose :: struct {
	at, v: world.Vec3,
}

@(private)
kid_swing :: proc(o: ^Kid_Loose, to: world.Vec3, hz, damp: f32) {
	w := math.TAU * hz
	o.v += (w * w * (to - o.at) - 2 * damp * w * o.v) * world.DT
	o.at += o.v * world.DT
}

Kid_Memory :: struct {
	fresh:    bool, // set as long as he has never been posed
	started:  bool,
	far:      bool, // he is somewhere else than a tick ago: nothing on him shall fly after him
	t:        f32, // seconds
	dice:     u32,
	was:      Kid_Look,
	push:     world.Vec3, // m/s2, in the frame of his body: how he is thrown about, smoothed over some ticks
	modes:    [Kid_Mode]f32, // how much he is in each, 0..1
	rose:     f32, // seconds since he got up from being dizzy
	// his walk
	step:     f32, // in turns: it goes by the ground he covers, so his boots stay where he puts them
	gait:     f32, // 0 stands, 1 walks
	way:      world.Vec2, // which way he goes, in the frame of his body: right, and back
	pace:     f32, // m/s
	air:      f32, // 0 on the ground, 1 off it
	fall:     f32, // m/s down, the last time he was in the air
	squash:   Kid_Spring, // m, of his hips when he lands
	slope:    world.Vec3, // up from the ground he stands on, in the frame of his body
	// what he does with his arms
	reach:    world.Vec3, // where his right hand was, in the frame of his body
	swing:    f32, // 0..1, how hard he swings what he holds
	fist:     f32, // radians, the fist about the handle
	left:     Kid_Loose,
	right:    Kid_Loose,
	boots:    [2]Kid_Loose,
	taunts:   int, // how often he has made fun of the others: each time in another way
	fidget:   int, // what he does when nothing happens, and seconds into it
	fidget_t: f32,
	// what is loose
	head_at:  world.Vec3,
	head_v:   world.Vec3,
	head_a:   world.Vec3,
	nod:      Kid_Spring, // his head, on that neck
	roll:     Kid_Spring,
	turn:     Kid_Spring,
	cap_nod:  Kid_Spring,
	cap_roll: Kid_Spring,
	cap_up:   Kid_Spring, // m
	ears:     [2]Kid_Spring,
	tongue:   Kid_Spring,
	tongue_x: Kid_Spring,
	skirt:    [2]Kid_Spring, // the left half and the right one
	tail:     Kid_Loose,
	pupil:    [2][2]Kid_Spring, // of each eye, to his left and up, -1..1
	// his face
	blink:    f32,
	blink_in: f32, // seconds
	eyes:     world.Vec2, // where he looks if he is let
	eyes_in:  f32,
	soaked:   f32, // 0..1, his clothes: they take a while to dry
	face:     Kid_Face,
}

// What can be seen in his face. Numbers and nothing else, so that two can be mixed.
Kid_Face :: struct {
	mouth:  f32, // 0..1 open
	smile:  f32, // -1..1
	brow:   f32, // -1..1 up
	cross:  f32, // -1 worried .. 1 angry
	shut:   [2]f32, // 0..1, the left eye, the right one
	tongue: f32, // 0..1 out
	puff:   f32, // 0..1, his cheeks
	swirl:  f32, // 0..1, his eyes go round
	eyes:   world.Vec2, // where he looks: to his left, up
}

@(private)
kid_dice :: proc(d: ^Doll, lo: f32 = 0, hi: f32 = 1) -> f32 { // his own, and not the world's: a picture must not change what happens
	d.dice = d.dice * 1664525 + 1013904223
	return lo + (hi - lo) * f32(d.dice >> 8) / f32(1 << 24)
}

// Smoothly from 0 at a to 1 at b.
@(private)
kid_ease :: proc(a, b, x: f32) -> f32 {
	t := clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
}
// Up between a and b, down between c and d.
@(private)
kid_bump :: proc(x, a, b, c, d: f32) -> f32 {return kid_ease(a, b, x) * (1 - kid_ease(c, d, x))}
@(private)
kid_near :: proc(x: ^f32, to, rate: f32) {x^ += (to - x^) * (1 - math.exp(-rate * world.DT))}

// The time that has gone by, before he is posed.
@(private)
kid_feel :: proc(d: ^Doll, k: Kid_Look) {
	DT :: world.DT
	first := !d.started
	d.started = true
	d.far = first || s.length(k.at - d.was.at) > 1.5
	if d.far {
		d.was = k
		d.push, d.head_v, d.head_a = {}, {}, {}
	}
	if first {
		d.fresh = true
		for &m, i in d.modes do m = i == k.mode ? 1 : 0
		d.rose = 100
		d.eyes_in = kid_dice(d, 0, 2)
		d.blink_in = kid_dice(d, 0.2, 3)
		d.t = kid_dice(d, 0, 40)
		d.fidget_t = -kid_dice(d, 3, 9)
	}
	d.t += DT
	for &m, i in d.modes do m = clamp(m + (i == k.mode ? 1 : -1) * DT / 0.2, 0, 1)
	d.rose = k.mode != .Up ? 0 : (d.was.mode == .Dizzy ? 0 : (d.was.mode != .Up ? 100 : d.rose + DT))

	// how he is thrown about. No more than so much: what comes over a wire comes in jerks
	a := (k.v - d.was.v) / DT
	if l := s.length(a); l > 90 do a *= 90 / l
	a = s.unturn(k.rot, a)
	for i in 0 ..< 3 do kid_near(&d.push[i], a[i], 45)

	// the ground he covers
	v := s.unturn(k.rot, k.v)
	flat := world.Vec2{v.x, v.z}
	pace := s.length2(flat)
	kid_near(&d.pace, pace, 14)
	walks := k.mode == .Up && k.ground && pace > 0.15
	kid_near(&d.gait, walks ? kid_ease(0.1, 0.8, pace) : 0, 12)
	if pace > 0.15 do for i in 0 ..< 2 do kid_near(&d.way[i], flat[i] / pace, 12)
	if k.ground do d.step += pace * DT / kid_stride(d.pace)
	d.step -= math.floor(d.step)

	// up, and down again
	if !k.ground {
		d.fall = max(-k.v.y, 0)
		if d.was.ground do d.squash.v += 1.1
	} else if !d.was.ground {
		d.squash.v -= min(d.fall, 9) * 0.85
	}
	kid_near(&d.air, k.ground ? 0 : 1, k.ground ? 22 : 14)
	kid_spring(&d.squash, 0, 4.2, 0.34)
	d.squash.x = clamp(d.squash.x, -0.20, 0.08)

	// what he swings
	if !k.empty {
		at := s.unturn(k.rot, k.hand - k.at)
		if d.far do d.reach = at
		quick := s.length(at - d.reach) / DT // m/s
		d.reach = at
		kid_near(&d.swing, kid_ease(1.6, 4.5, quick), quick > 2.5 ? 22 : 3.5)
	} else do kid_near(&d.swing, 0, 6)
	if k.taunt > 0 && d.was.taunt <= 0 do d.taunts += 1
	d.soaked = k.mode == .Wet ? min(d.soaked + DT * 3, 1) : max(d.soaked - DT / 12, 0)

	// Left to himself for long enough, his nose runs or his cap itches
	calm := k.mode == .Up && d.gait < 0.1 && k.ground && d.swing < 0.1 && k.taunt <= 0 && k.hurt > 2 && k.says == 0
	d.fidget_t = calm ? d.fidget_t + DT : -4
	if d.fidget_t > 2 {
		d.fidget = kid_dice(d) < 0.5 ? 0 : 1
		d.fidget_t = -kid_dice(d, 5, 13)
	}

	// Eyes are never still, and a look somewhere else goes with a blink
	d.eyes_in -= DT
	if d.eyes_in <= 0 {
		d.eyes_in = kid_dice(d, 0.5, 2.6)
		d.eyes = kid_dice(d) < 0.5 ? {} : {kid_dice(d, -0.8, 0.8), kid_dice(d, -0.35, 0.5)}
		if kid_dice(d) < 0.5 do d.blink_in = 0
	}
	d.blink_in -= DT
	if d.blink_in < -0.2 do d.blink_in = kid_dice(d) < 0.2 ? 0.08 : kid_dice(d, 1.2, 4.6)
	since := -d.blink_in // seconds into the blink
	d.blink = since < 0 ? 0 : kid_bump(since, 0, 0.05, 0.07, 0.19)
	d.was = k
}

// What his face does, from what happens to him.
@(private)
kid_moods :: proc(d: ^Doll, k: Kid_Look) -> (f: Kid_Face) {
	t := d.t
	sore := clamp(k.sore, 0, 1)
	switch k.mode {
	case .Up:
		f = {smile = 0.62 - 0.55 * sore, brow = 0.15 - 0.2 * sore, cross = -0.35 * sore, eyes = d.eyes}
		run := kid_ease(2, 4, d.pace) * d.gait
		f.mouth = 0.22 * run
		f.smile += 0.3 * run
		if d.air > 0.05 {
			// whee, and then: oh
			down := kid_ease(-0.5, 2.5, -k.v.y)
			f.mouth = max(f.mouth, d.air * (0.55 + 0.35 * down))
			f.brow += 0.8 * d.air
			f.cross -= 0.7 * d.air * down
			f.smile += (0.9 - 1.5 * down - f.smile) * d.air
			f.eyes.y -= 0.6 * down * d.air
		}
		// He cannot swing without his tongue
		f.tongue = kid_ease(0.25, 0.6, d.swing)
		f.cross += d.swing * 0.9
		f.mouth = max(f.mouth, 0.42 * d.swing)
		f.shut += 0.12 * d.swing
		if k.struck < 2.4 {
			g := kid_bump(k.struck, 0, 0.08, 1.5, 2.4)
			f.smile += (1 - f.smile) * g
			f.brow += 0.7 * g
			f.cross *= 1 - 0.7 * g
			f.mouth = max(f.mouth * (1 - g), g * (0.40 + 0.25 * math.sin(t * 24)))
			f.shut += 0.35 * g
			f.tongue *= 1 - g
		}
		if k.hurt < 1.4 {
			g := kid_bump(k.hurt, 0, 0.03, 0.35, 1.2)
			f.smile += (-1 - f.smile) * g
			f.mouth = max(f.mouth, 0.75 * kid_bump(k.hurt, 0, 0.03, 0.2, 0.6))
			f.shut += (world.Vec2{1, 0.55} - f.shut) * kid_bump(k.hurt, 0, 0.03, 0.18, 0.5)
			f.cross -= 0.8 * g
			f.brow -= 0.4 * g
			f.tongue = max(f.tongue, kid_bump(k.hurt, 0, 0.03, 0.15, 0.4))
			f.eyes = {0, 0.2}
		}
		if d.rose < 1.2 { // where was I
			g := kid_bump(d.rose, 0, 0.02, 0.5, 1.2)
			f.swirl = d.rose < 0.35 ? 1 : 0
			f.shut += 0.5 * g * (0.5 + 0.5 * math.sin(t * 30))
			f.smile -= 0.8 * g
		}
		if k.says > 0 {
			f.mouth = max(f.mouth * 0.3, k.says)
			f.brow += 0.4 * math.sin(t * 2.3)
		}
	case .Dizzy:
		f = {mouth = 0.45 + 0.1 * math.sin(t * 3), smile = 0.25, brow = 0.6, cross = -0.5, tongue = 1, swirl = 1, shut = {0.05, 0.22}}
		if k.since < 0.5 && !k.ground { // still flying: he has had no time yet to be dizzy
			f = {mouth = 1, smile = -0.6, brow = 1, cross = -1, eyes = {0, 0}}
		}
	case .Wet:
		// a shout, and then as much air as goes in
		beat := t / 1.5 - math.floor(t / 1.5)
		held := kid_bump(beat, 0.50, 0.58, 0.88, 0.96)
		f = {mouth = (1 - held) * (0.75 + 0.25 * math.sin(t * 19)), smile = -0.7, brow = 0.8, cross = -1, puff = held, shut = {0.75 * held, 0.95 * held}}
		f.eyes = {0.6 * math.sin(t * 4), 0.5}
	case .Falling:
		f = {mouth = 0.95, smile = 0.75, brow = 1, cross = -0.3, tongue = 1, puff = 0.42 + 0.28 * math.sin(t * 47), eyes = {0.3 * math.sin(t * 3), -0.7}}
	}
	if k.taunt > 0 && k.mode == .Up {
		g := kid_ease(0, 0.15, k.taunt)
		f.smile += (1 - f.smile) * g
		f.brow += 0.6 * g
		f.tongue = max(f.tongue, d.taunts % 3 == 1 ? 0 : g)
		f.mouth = max(f.mouth, 0.45 * g)
		if d.taunts % 3 == 1 do f.shut.x = max(f.shut.x, kid_bump(k.taunt, 0.5, 0.58, 1.0, 1.1)) // a wink
	}
	f.shut.x, f.shut.y = max(f.shut.x, d.blink * (1 - f.swirl)), max(f.shut.y, d.blink * (1 - f.swirl))
	return
}

// Eased, and handed to the two looks that are on his head: the numbers that kid_who (kid_body.odin) takes apart, three or four to one float.
// A float holds whole numbers up to 2^24.
@(private)
kid_paint :: proc(d: ^Doll, k: Kid_Look) -> [4]f32 {
	FACE_N :: size_of(Kid_Face) / size_of(f32)
	to := transmute([FACE_N]f32)kid_moods(d, k)
	is := transmute([FACE_N]f32)d.face
	for i in 0 ..< FACE_N do kid_near(&is[i], to[i], 24)
	d.face = transmute(Kid_Face)is
	f := &d.face
	// lids are quick
	want := transmute(Kid_Face)to
	for i in 0 ..< 2 do kid_near(&f.shut[i], want.shut[i], 40)
	f.swirl = want.swirl

	part :: proc(x: f32, bits: uint) -> u32 { // 0..1
		most := f32(u32(1) << bits - 1)
		return u32(clamp(x, 0, 1) * most + 0.5)
	}
	both :: proc(x: f32) -> f32 {return x * 0.5 + 0.5}
	a := part(both(d.pupil[0].x.x), 8) | part(both(d.pupil[0].y.x), 8) << 8 | part(f.shut[0], 8) << 16
	b := part(both(d.pupil[1].x.x), 8) | part(both(d.pupil[1].y.x), 8) << 8 | part(f.shut[1], 8) << 16
	c := part(f.mouth, 6) | part(both(f.smile), 6) << 6 | part(both(f.cross), 6) << 12 | part(f.puff, 6) << 18
	e := u32(d.hue) | part(d.soaked, 6) << 3 | part(f.swirl, 6) << 9 | part(k.sore, 6) << 15
	return {f32(a), f32(b), f32(c), f32(e)}
}
