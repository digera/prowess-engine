package game

import "core:math"
import "core:math/linalg"

import s "prowess:shape"
import "prowess:world"

// How a kid holds himself. kid_rig works out where his joints ought to be, in the frame of his body, for whatever he is at; kid_hang puts
// his pieces there, with all that is loose on him swinging after. Metres and radians; right is x, up is y, his front is -z.
//
// The way a piece is turned is said in three angles: nod, forward and down; turn, to his left; tilt, to his right.

Kid_Rig :: struct { // numbers and nothing else, so that two can be mixed
	hip:    world.Vec3,
	hips:   world.Vec3, // nod, turn, tilt
	chest:  world.Vec3,
	head:   world.Vec3, // on the frame of his body, and not on his chest: a kid keeps his head up
	spine:  f32, // m, longer than it is
	hand:   [2]world.Vec3, // left, right: the right one only where he holds nothing
	foot:   [2]world.Vec3, // the ankles
	toe:    [2]f32, // up
	out:    [2]f32, // his boots, turned out
	skirt:  f32, // m, how far his coat flies up
	cap:    world.Vec3, // nod, tilt, and metres off his head
	ears:   f32, // -1 hang .. 1 stand up
	limp:   f32, // 0 he puts hands and boots where he wants, 1 they go where they are thrown
}

// The ground he covers with a left step and a right one. Those legs are short: to be quick, he has to be quick with them.
@(private)
kid_stride :: proc(pace: f32) -> f32 {return clamp(0.46 + 0.20 * pace, 0.46, 1.22)}
// How much of a turn each boot is on the ground: less than half of it, and he runs.
@(private)
kid_stand :: proc(pace: f32) -> f32 {return math.lerp(f32(0.5), f32(0.35), kid_ease(1.8, 4, pace))}

@(private)
kid_turned :: proc(a: world.Vec3) -> world.Quat { // nod, turn, tilt
	return linalg.quaternion_angle_axis_f32(a.y, {0, 1, 0}) * linalg.quaternion_angle_axis_f32(-a.x, {1, 0, 0}) * linalg.quaternion_angle_axis_f32(-a.z, {0, 0, 1})
}

// Its y along `y`, and its z as near to `z` as goes.
@(private)
kid_aim :: proc(y, z: world.Vec3) -> world.Quat {
	up := linalg.normalize(y)
	x := s.cross(up, z)
	if s.length(x) < 1e-3 do x = s.cross(up, {0.3, 0.2, 0.9})
	x = linalg.normalize(x)
	back := s.cross(x, up)
	return linalg.quaternion_from_matrix3_f32(matrix[3, 3]f32{
		x.x, up.x, back.x,
		x.y, up.y, back.y,
		x.z, up.z, back.z,
	})
}

@(private)
kid_rig :: proc(d: ^Doll, k: Kid_Look) -> (r: Kid_Rig) {
	RIG_N :: size_of(Kid_Rig) / size_of(f32)
	sum: [RIG_N]f32
	all: f32
	for m in Kid_Mode {
		w := kid_ease(0, 1, d.modes[m])
		if w <= 0 do continue
		one: Kid_Rig
		switch m {
		case .Up: one = kid_up(d, k)
		case .Dizzy: one = kid_dizzy(d, k)
		case .Wet: one = kid_wet(d, k)
		case .Falling: one = kid_falling(d, k)
		}
		sum += transmute([RIG_N]f32)one * w
		all += w
	}
	return transmute(Kid_Rig)(sum / all)
}

// His arms and legs as they hang when nothing is asked of them
@(private = "file")
stood :: proc() -> (r: Kid_Rig) {
	r.hip = {0, KID_HIP, 0}
	r.hand = {{-0.275, 0.355, -0.03}, {0.275, 0.355, -0.03}}
	r.foot = {{-0.105, KID_ANKLE, 0.02}, {0.105, KID_ANKLE, 0.02}}
	r.out = 0.24
	return
}

@(private = "file")
SHOULDER_Y :: KID_HIP + KID_SHOULDER.y

// On his feet, or off them because he jumped.
@(private = "file")
kid_up :: proc(d: ^Doll, k: Kid_Look) -> (r: Kid_Rig) {
	TAU :: math.TAU
	r = stood()
	t := d.t
	g := d.gait * (1 - d.air)
	run := kid_ease(1.8, 4, d.pace)
	still := (1 - d.gait) * (1 - d.air)
	way := world.Vec3{d.way.x, 0, d.way.y}

	// ---- His boots. While one is down it goes back under him just as fast as he goes on
	stand := kid_stand(d.pace)
	half := kid_stride(d.pace) * stand / 2
	for i in 0 ..< 2 {
		u := d.step + (i == 0 ? 0 : 0.5)
		u -= math.floor(u)
		ahead, lift: f32
		if u < stand do ahead = 1 - 2 * u / stand
		else {
			v := (u - stand) / (1 - stand)
			ahead = -1 + 2 * kid_ease(0, 1, v)
			lift = math.sin(v * math.PI)
			// heels up behind him when he runs
			r.foot[i] += way * (-0.13 * run * lift * (1 - v)) * g
			lift *= 1 + 0.5 * run * (1 - v)
		}
		r.foot[i] += way * (half * ahead * g)
		r.foot[i].y += (0.085 + 0.035 * run) * lift * g
		// down on the heel, and the rest of that boot comes after it with a slap; off over the toe
		front := -d.way.y
		up := 0.50 * kid_ease(0.55, 1, ahead) - (0.70 + 0.3 * run) * lift * kid_ease(0.9, -0.8, ahead)
		r.toe[i] = up * g * (front < 0 ? -0.6 * abs(front) : 0.3 + 0.7 * front)
		r.foot[i].y += 0.05 * max(-r.toe[i], 0)
		r.out[i] *= 1 - 0.5 * g * run
	}

	// ---- His hips: over the boot that is down, up and down twice a turn, and round with his steps
	beat := TAU * d.step
	top := math.lerp(f32(0.25), f32(0.42), run) // when he is highest: over the leg he stands on, or between two if he runs
	bob := math.cos(2 * (beat - TAU * top))
	sway := math.sin(beat)
	breath := math.sin(t * TAU * 0.33)
	shift := still * math.sin(t * 0.9 + 0.5 * math.sin(t * 0.37))
	r.hip.y += (-0.016 - 0.030 * run + (0.024 + 0.014 * run) * bob) * g
	r.hip.x += -0.026 * sway * g + 0.022 * shift
	r.hips = {0.04 * g, (0.22 - 0.08 * abs(d.way.x)) * -math.cos(beat) * g * -d.way.y + 0.06 * shift, -0.10 * sway * g + 0.06 * shift}
	r.spine = 0.004 * breath + 0.012 * bob * g

	// ---- His chest: he leans into where he goes, and into what pushes him
	lean := world.Vec2{d.way.x, -d.way.y} * (min(d.pace, 5) * 0.062 * d.gait)
	r.chest = {
		0.05 + 0.012 * breath + lean.y + clamp(-d.push.z, -25, 25) * 0.006 + 0.05 * g,
		-r.hips.y * 1.3,
		lean.x * 0.9 + clamp(d.push.x, -25, 25) * 0.006 + 0.07 * sway * g - 0.09 * shift,
	}
	// ---- His head: where he looks
	fwd := s.rotate(k.rot, {0, 0, -1})
	round := k.yaw - math.atan2(-fwd.x, -fwd.z)
	round -= TAU * math.round(round / TAU)
	r.head = {clamp(k.pitch, -0.9, 0.9) * 0.75 + 0.05 * bob * g + 0.02 * breath, clamp(round, -1.3, 1.3), 0.05 * sway * g + 0.05 * shift}

	// ---- The arm that has nothing to do
	swings := math.cos(beat) * g * -d.way.y // with the right boot
	walk := world.Vec3{-0.29 - 0.03 * abs(swings), 0.42 + 0.05 * abs(swings), -0.02 + 0.17 * swings}
	ran := world.Vec3{-0.29 - 0.05 * swings, 0.63 - 0.12 * swings, -0.13 + 0.20 * swings}
	r.hand[0] += (linalg.lerp(walk, ran, run) - r.hand[0]) * g
	r.hand[0].y += 0.008 * breath * still
	r.hand[1] = {-r.hand[0].x, r.hand[0].y, r.hand[0].z - 0.34 * swings}
	if !k.empty {
		// it balances what the other one swings; and his chest goes with that
		out := d.reach - {KID_SHOULDER.x, SHOULDER_Y, 0}
		far := s.length(out)
		if far > 0.6 do out *= 0.6 / far
		other := world.Vec3{-0.46 + 0.12 * out.x, SHOULDER_Y - 0.12 - 0.75 * out.y, -0.9 * out.z - 0.10}
		w := (0.14 + 0.86 * d.swing) * (1 - 0.4 * g)
		r.hand[0] += (other - r.hand[0]) * w
		r.chest.y += clamp(-(out.x - 0.08) * 0.9 - (out.z + 0.30) * 0.8, -0.75, 0.75) * (0.55 + 0.45 * d.swing)
		r.chest.x += 0.14 * d.swing
		r.hips.y += 0.3 * (r.chest.y - r.hips.y) * d.swing
		if still > 0 { // feet apart, to swing better
			r.foot[0] += world.Vec3{-0.045, 0, -0.05} * d.swing * still
			r.foot[1] += world.Vec3{0.045, 0, 0.06} * d.swing * still
			r.hip.y -= 0.03 * d.swing * still
		}
	}

	// ---- Off the ground: knees up; then he hangs there, and his legs look for it
	if d.air > 0.01 {
		a := d.air
		down := kid_ease(-1, 3, -k.v.y)
		wild := max(kid_ease(1.2, 0.2, k.hurt), kid_ease(5, 9, s.length(k.v))) // flung, and not jumped
		w := t * (13 + 6 * wild)
		for i in 0 ..< 2 {
			side: f32 = i == 0 ? -1 : 1
			w1 := w + (i == 0 ? 0 : math.PI)
			tuck := world.Vec3{side * 0.115, KID_ANKLE + 0.15 - 0.05 * f32(i), 0.10 - 0.16 * f32(i)}
			pedal := world.Vec3{side * (0.12 + 0.05 * wild), KID_ANKLE + 0.09 + (0.075 + 0.04 * wild) * math.sin(w1), (0.13 + 0.05 * wild) * math.cos(w1)}
			r.foot[i] += (linalg.lerp(tuck, pedal, max(down, wild)) - r.foot[i]) * a
			r.toe[i] += (-0.45 + 0.5 * math.cos(w1) * max(down, wild) - r.toe[i]) * a
			up := world.Vec3{side * 0.38, SHOULDER_Y + 0.14 + 0.18 * down, -0.06}
			up += {0, 0.05 * math.sin(w * 1.3 + f32(i)), 0.05 * math.cos(w * 1.3 + f32(i))} * down
			mill := world.Vec3{side * 0.27, SHOULDER_Y + 0.36 * math.sin(w1 * 0.9), 0.36 * math.cos(w1 * 0.9)}
			r.hand[i] += (linalg.lerp(up, mill, wild) - r.hand[i]) * a * (i == 0 || k.empty ? 1 : 0)
		}
		r.spine += 0.030 * a * (1 - down)
		r.skirt = 0.055 * a * down
		r.ears = a * (2 * down - 0.8)
		r.cap.z = 0.05 * a * down
		r.chest.x += 0.10 * a * down
	}
	// ---- And on it again
	r.hip.y += d.squash.x
	r.chest.x -= 1.7 * min(d.squash.x, 0)
	r.head.x += 1.3 * min(d.squash.x, 0)
	r.spine += 0.18 * d.squash.x
	r.hand[0] += world.Vec3{0.7, -0.9, 0} * min(d.squash.x, 0) // out, for balance
	for i in 0 ..< 2 do r.foot[i].x += (i == 0 ? 0.35 : -0.35) * min(d.squash.x, 0)

	kid_acts(d, k, &r, still)
	return
}

// What he does because of something: struck, up again, bored, or full of himself.
@(private = "file")
kid_acts :: proc(d: ^Doll, k: Kid_Look, r: ^Kid_Rig, still: f32) {
	t := d.t
	skull := r.hip + {0, KID_SPINE + KID_NECK + KID_SKULL, 0}
	hand_to :: proc(r: ^Kid_Rig, i: int, to: world.Vec3, w: f32) {r.hand[i] += (to - r.hand[i]) * w}

	if k.hurt < 1.5 { // his cap comes down over his eyes, and he pushes it up again
		g := kid_bump(k.hurt, 0, 0.05, 0.15, 0.7)
		r.hip.y -= 0.05 * g
		r.chest.x += 0.22 * g
		r.head.x += 0.20 * g
		r.hand[0] += world.Vec3{-0.10, 0.22, 0.05} * g
		r.cap.x += 0.40 * kid_bump(k.hurt, 0.02, 0.10, 0.92, 1.05) - 0.16 * kid_bump(k.hurt, 0.95, 1.06, 1.1, 1.4)
		r.cap.z -= 0.035 * kid_bump(k.hurt, 0.02, 0.10, 0.92, 1.05)
		hand_to(r, 0, skull + {-0.10, 0.02 + 0.10 * kid_ease(0.88, 1.05, k.hurt), -0.33}, kid_bump(k.hurt, 0.55, 0.85, 1.08, 1.4) * (1 - d.swing))
	}
	if k.struck < 1.8 { // hee hee
		g := kid_bump(k.struck, 0.1, 0.25, 1.2, 1.8) * still
		r.hip.y += 0.012 * abs(math.sin(t * 21)) * g
		r.chest.x += (0.10 + 0.05 * math.sin(t * 21)) * g
		r.head.x -= 0.15 * g
		r.head.z += 0.12 * g
	}
	if d.rose < 1.2 { // on his hams, and his head shaken like a wet dog's
		g := kid_bump(d.rose, 0, 0.02, 0.35, 0.95)
		r.hip.y -= 0.19 * g
		r.hip.z += 0.05 * g
		r.chest.x += 0.55 * g
		hand_to(r, 0, {-0.21, 0.20, -0.24}, g)
		shake := kid_bump(d.rose, 0.2, 0.35, 0.7, 1.1)
		r.head.y += 0.55 * math.sin(t * 30) * shake
		r.cap.y += 0.20 * math.sin(t * 30 - 1) * shake
		r.ears += 1.2 * math.sin(t * 30 - 0.8) * shake
	}
	if d.fidget_t > 0 && still > 0.5 {
		f := d.fidget_t
		if d.fidget == 0 { // his nose, along his sleeve
			on := kid_bump(f, 0.02, 0.28, 0.80, 1.2)
			along := kid_ease(0.32, 0.75, f)
			hand_to(r, 0, skull + {math.lerp(f32(0.10), f32(-0.20), along), -0.10, -0.315}, on)
			r.head.y += (-0.18 + 0.36 * along) * on
			r.head.x += 0.10 * on - 0.15 * kid_bump(f, 0.86, 0.95, 1.0, 1.4)
		} else { // under his cap
			on := kid_bump(f, 0.05, 0.3, 1.3, 1.6)
			rub := math.sin(f * 27) * kid_bump(f, 0.3, 0.42, 1.1, 1.25)
			hand_to(r, 0, skull + {-0.265, 0.12 + 0.02 * rub, -0.02 + 0.02 * rub}, on)
			r.cap.y += 0.26 * on + 0.05 * rub
			r.head.z -= 0.22 * on
			r.head.x += 0.03 * rub
		}
	}
	if k.taunt > 0 {
		g := kid_ease(0, 0.18, k.taunt)
		switch d.taunts % 3 {
		case 1: // a wave, up on his toes
			w := math.sin(k.taunt * 17)
			hand_to(r, 0, {-0.40 - 0.10 * w, 1.20 - 0.03 * abs(w), -0.10}, g)
			r.chest.z += (0.16 + 0.04 * w) * g
			r.head.z += (-0.18 - 0.05 * w) * g
			up := 0.045 * abs(math.sin(k.taunt * 8.5)) * g
			r.hip.y += up
			for i in 0 ..< 2 {
				r.toe[i] -= up * 6
				r.foot[i].y += up * 0.9
			}
		case 2: // his behind, and what he thinks of them
			w := math.sin(k.taunt * 14)
			turn: f32 = k.own ? 0 : 2.25 * g
			r.hip += world.Vec3{0.10 * w, -0.08, 0.13} * g
			r.hips += {0.60, 0.25 * w, 0.50 * w} * g
			r.chest += {0.95 * g, -0.20 * w * g, -0.28 * w * g}
			r.head += {0.05 * g, -1.50 * g, 0.30 * w * g} // over his shoulder
			r.hand[0] += (world.Vec3{-0.20, 0.50, 0.17} - r.hand[0]) * g
			for i in 0 ..< 2 do r.foot[i].x += (i == 0 ? -0.045 : 0.045) * g
			r.skirt += 0.045 * (0.5 + 0.5 * math.sin(k.taunt * 28)) * g
			// all of him but the hand that holds something, round so that they see it
			q := kid_turned({0, turn, 0})
			r.hip, r.hand[0] = s.rotate(q, r.hip), s.rotate(q, r.hand[0])
			for i in 0 ..< 2 do r.foot[i] = s.rotate(q, r.foot[i])
			for i in 0 ..< 2 do r.out[i] += (i == 0 ? 1 : -1) * turn
			r.hips.y += turn
			r.chest.y += turn
			r.head.y += turn
		case: // hops from one boot to the other, a thumb at his ear
			u := k.taunt * 2.6
			hop := abs(math.sin(u * math.PI))
			odd := int(u) & 1
			lean: f32 = odd == 0 ? -1 : 1
			r.hip.y += (0.10 * hop - 0.03) * g
			r.hip.x += 0.05 * lean * hop * g
			r.chest.z += 0.15 * lean * hop * g
			r.head.z -= 0.28 * lean * hop * g
			for i in 0 ..< 2 {
				r.foot[i].y += (0.09 * hop + (i == odd ? 0.13 * hop : 0)) * g
				r.foot[i].z -= (i == odd ? 0.16 * hop : 0) * g
				r.toe[i] += (i == odd ? 0.5 : -0.4) * hop * g
			}
			hand_to(r, 0, skull + {-0.285, 0.05 + 0.05 * hop, -0.03 + 0.03 * math.sin(k.taunt * 24)}, g)
			r.ears += 1.2 * math.sin(k.taunt * 24) * g
		}
	}
}

// Knocked over. What there is to hold is held by nobody: kid_hang lets his hands and boots go where they are thrown.
@(private = "file")
kid_dizzy :: proc(d: ^Doll, k: Kid_Look) -> (r: Kid_Rig) {
	r = stood()
	t := d.t
	down := s.unturn(k.rot, {0, -1, 0})
	r.chest = {0.10 + 0.05 * math.sin(t * 2.1), 0.10 * math.sin(t * 1.3), 0.10 * math.sin(t * 1.7)}
	r.head = {0.15 - 0.35 * down.z, 0.30 * math.sin(t * 2.2), 0.45 * down.x + 0.30 * math.sin(t * 2.9)}
	for i in 0 ..< 2 {
		side: f32 = i == 0 ? -1 : 1
		shoulder := world.Vec3{side * KID_SHOULDER.x, SHOULDER_Y, 0}
		r.hand[i] = shoulder + linalg.normalize(world.Vec3{side * 0.75, 0.15, 0} + down * 0.8) * 0.44
		r.foot[i] = world.Vec3{side * KID_HIP_WIDE, KID_HIP - 0.02, 0} + linalg.normalize(world.Vec3{side * 0.35, -1, 0} + down * 0.45) * 0.38
	}
	if !k.ground {
		w := t * 17
		for i in 0 ..< 2 {
			side: f32 = i == 0 ? -1 : 1
			w1 := w + (i == 0 ? 0 : math.PI)
			r.hand[i] = {side * 0.30, SHOULDER_Y + 0.36 * math.sin(w1), 0.36 * math.cos(w1)}
			r.foot[i] += {side * 0.04, 0.10 + 0.10 * math.sin(w1 * 0.8), 0.17 * math.cos(w1 * 0.8)}
		}
	}
	r.toe = -0.35
	r.out = 0.5
	r.ears = -0.7
	r.skirt = 0.02
	r.limp = k.ground ? 1 : 0.45
	return
}

// Kids in the sea do not swim. They wave.
@(private = "file")
kid_wet :: proc(d: ^Doll, k: Kid_Look) -> (r: Kid_Rig) {
	r = stood()
	t := d.t
	rock := math.sin(t * 3.1)
	r.hip.y += 0.045 * math.sin(t * 6.2)
	r.hips = {0.10, 0, 0.14 * rock}
	r.chest = {-0.12 + 0.10 * math.sin(t * 5), 0.30 * math.sin(t * 4.3), 0.16 * rock}
	r.head = {-0.28 + 0.10 * math.sin(t * 6.2 + 1), 0.45 * math.sin(t * 2.3), -0.20 * rock}
	for i in 0 ..< 2 {
		side: f32 = i == 0 ? -1 : 1
		w := t * 12 + f32(i) * 2.2
		r.hand[i] = {side * (0.42 + 0.12 * math.sin(w)), SHOULDER_Y + 0.42 + 0.06 * math.cos(w), -0.04 + 0.10 * math.cos(w * 0.7)} // beside his head, not in his face
		if k.own do r.hand[i] += {0, -0.14, -0.40} // where he sees them
		w = t * 9 + f32(i) * math.PI
		r.foot[i] = {side * 0.13, KID_ANKLE + 0.09 + 0.08 * math.sin(w), 0.15 * math.cos(w)}
	}
	r.toe = -0.6
	r.skirt = 0.075 + 0.02 * math.sin(t * 6)
	r.cap.z = 0.035 + 0.03 * math.sin(t * 6.2 + 0.7)
	r.cap.y = 0.12 * math.sin(t * 4.1)
	r.ears = 0.5 * math.sin(t * 11)
	r.limp = 0.15
	return
}

// Back from the sky, spread out like a frog.
@(private = "file")
kid_falling :: proc(d: ^Doll, k: Kid_Look) -> (r: Kid_Rig) {
	r = stood()
	t := d.t
	r.chest = {-0.10 + 0.04 * math.sin(t * 23), 0, 0.05 * math.sin(t * 5)}
	r.head = {0.35, 0.15 * math.sin(t * 2.4), 0.06 * math.sin(t * 31)}
	for i in 0 ..< 2 {
		side: f32 = i == 0 ? -1 : 1
		w := t * 27 + f32(i) * 1.7
		r.hand[i] = {side * 0.50, SHOULDER_Y + 0.26 + 0.05 * math.sin(w), 0.05 + 0.03 * math.cos(w)}
		r.foot[i] = {side * 0.31, KID_ANKLE + 0.17 + 0.035 * math.sin(w * 0.9), 0.10 + 0.03 * math.cos(w)}
	}
	r.toe = -0.5
	r.out = 0.7
	r.skirt = 0.095 + 0.012 * math.sin(t * 44)
	r.cap.z = 0.10 + 0.02 * math.sin(t * 38)
	r.cap.x = 0.12 * math.sin(t * 21)
	r.ears = 1 + 0.3 * math.sin(t * 49)
	r.limp = 0.25
	return
}

// The joint between two bones that are each `bone` long, from a to b, bent the way `bend` points.
@(private = "file")
joint :: proc(a, b: world.Vec3, bone: f32, bend: world.Vec3) -> world.Vec3 {
	ab := b - a
	l2 := max(s.dot(ab, ab), 1e-6)
	way := bend - ab * (s.dot(bend, ab) / l2)
	return (a + b) / 2 + linalg.normalize0(way) * math.sqrt(max(bone * bone - l2 / 4, 0))
}

@(private = "file")
SLEEVE_MOST :: f32(1.2) // m: so long can his right arm grow. The handle is never farther from his shoulder as long as he holds it

// All his pieces, where his joints say.
@(private)
kid_hang :: proc(w: ^world.World, d: ^Doll, k: Kid_Look, r: Kid_Rig) {
	r := r
	head_seen := !k.own
	out :: proc(k: Kid_Look, p: world.Vec3) -> world.Vec3 {return k.at + s.rotate(k.rot, p)} // into the world
	into :: proc(k: Kid_Look, p: world.Vec3) -> world.Vec3 {return s.unturn(k.rot, p - k.at)}
	down := s.unturn(k.rot, {0, -1, 0})
	// Where the ground is, if he lies on it: under the middle of him, and he is thinner lying than standing
	floor := min(f32)
	if k.ground do floor = out(k, {0, KID_MIDDLE, 0}).y - math.lerp(f32(0.24), KID_MIDDLE, abs(down.y))
	over :: proc(k: Kid_Look, p: world.Vec3, floor: f32) -> world.Vec3 { // not under it
		q := out(k, p)
		return q.y < floor ? into(k, {q.x, floor, q.z}) : p
	}
	if k.own { // he looks down past his chin, and he has none now: so what is under it steps back
		r.hip.z += 0.10
		r.chest.x *= 0.3
	}

	// The ground slopes: each boot stands as high as it is there, and flat on it
	slope := s.unturn(k.rot, k.up)
	d.slope = d.far ? slope : d.slope + (slope - d.slope) * 0.25
	flat := (1 - d.air) * (1 - r.limp)
	slope = linalg.lerp(world.Vec3{0, 1, 0}, d.slope, flat)
	slope.y = max(slope.y, 0.6)
	slope = linalg.normalize(slope)
	for &f in r.foot do f.y += KID_R * flat * (1 - 1 / slope.y) - (slope.x * f.x + slope.z * f.z) / slope.y
	sloped := linalg.quaternion_between_two_vector3_f32({0, 1, 0}, slope)

	// ---- Hips, chest and coat
	hips, chest := kid_turned(r.hips), kid_turned(r.chest)
	neck := r.hip + s.rotate(chest, {0, KID_SPINE + r.spine, 0}) // where it begins
	if k.own do neck.z += 0.05
	kid_place(w, d, k, .Chest, neck - s.rotate(chest, {0, KID_SPINE, 0}), chest)
	for i in 0 ..< 2 { // each half of it goes out of the way of a leg, and falls back. The thigh lifts it, and that goes ahead of the leg
		leg := s.unturn(hips, r.foot[i] - r.hip)
		thigh := joint({}, leg, KID_LEG, {0, 0, -1})
		o := &d.skirt[i]
		kid_spring(o, clamp(max(0.75 * math.atan2(-leg.z, max(-leg.y, 0.12)), math.atan2(-thigh.z, max(-thigh.y, 0.03)) - 0.15) - d.push.z * 0.010, -0.6, 1.3), 5.5, 0.32)
		o.x = clamp(o.x, -0.7, 1.4)
		aside := clamp((i == 0 ? -1 : 1) * leg.x - 0.10, 0, 0.25) * 1.2
		q := hips * kid_turned({-o.x, 0, (i == 0 ? 1 : -1) * aside})
		kid_place(w, d, k, i == 0 ? .Skirt_L : .Skirt_R, r.hip + s.rotate(hips, {0, r.skirt, 0}), q)
	}

	// ---- Hands. The right one is where the handle is; his arm grows to it if it must
	limp := r.limp
	elbows: [2]world.Vec3
	for i in 0 ..< 2 {
		side: f32 = i == 0 ? -1 : 1
		loose := i == 0 ? &d.left : &d.right
		shoulder := neck + s.rotate(chest, KID_SHOULDER * {side, 1, 1} - {0, KID_SPINE, 0})
		holds := i == 1 && !k.empty
		to := r.hand[i]
		if d.far do loose^ = {out(k, to), k.v}
		kid_swing(loose, out(k, to), math.lerp(f32(6.5), f32(2.4), limp), math.lerp(f32(0.42), f32(0.28), limp))
		lags := into(k, loose.at)
		hand := holds ? d.reach : linalg.lerp(to, lags, 0.55 + 0.45 * limp)
		if !holds do hand = over(k, hand, floor + 0.05)
		arm := hand - shoulder
		far := s.length(arm)
		most := holds ? SLEEVE_MOST : KID_ARM * 2 * 1.04
		wrist := hand
		if far > most {
			wrist = shoulder + arm * (most / far)
			if !holds do hand = wrist
		}
		bone := max(KID_ARM, min(far, most) / 2 + 0.0005)
		bend := world.Vec3{side * 0.65, -0.7, 0.6}
		if hand.y > shoulder.y + 0.1 do bend = {side * 0.9, -0.3, 0.2}
		elbow := joint(shoulder, wrist, bone, s.rotate(chest, bend))
		elbows[i] = elbow
		big := clamp(bone / KID_ARM, 1, k.own ? 1 : 1.15)
		upper, fore := elbow - shoulder, wrist - elbow
		kid_place(w, d, k, i == 0 ? .Upper_L : .Upper_R, shoulder, kid_aim(upper, {0, 0, 1}), size = big)
		if i == 1 { // what is still missing, about his elbow
			way := linalg.normalize(arm)
			kid_place(w, d, k, .Sleeve_R, elbow - way * KID_ARM * big / 2, kid_aim(way, {0, 0, 1}), bone > KID_ARM * big + 0.01, big)
		}
		// from the hand back, so that a cuff is always at it
		kid_place(w, d, k, i == 0 ? .Fore_L : .Fore_R, wrist - linalg.normalize(fore) * KID_ARM * big, kid_aim(fore, {0, 0, 1}), size = big)
		if i == 0 {
			kid_place(w, d, k, .Hand_L, hand + linalg.normalize(fore) * 0.012, kid_aim(fore, s.rotate(chest, {0.15, 0, 1})))
			continue
		}
		q := kid_aim(fore, {0, 0, 1}) * linalg.quaternion_angle_axis_f32(-math.PI / 2, {1, 0, 0}) // a fist at the end of his arm
		if holds {
			grip := conj(k.rot) * k.grip
			from := s.unturn(grip, elbow - hand)
			if s.length2({from.x, from.z}) > 0.04 {
				to := math.atan2(from.x, from.z)
				turn := to - d.fist
				turn -= math.TAU * math.round(turn / math.TAU)
				d.fist += turn * (d.far ? 1 : 0.2)
			}
			q = grip * linalg.quaternion_angle_axis_f32(d.fist, {0, 1, 0})
		}
		kid_place(w, d, k, .Hand_R, hand, q)
	}

	// ---- Legs
	for i in 0 ..< 2 {
		side: f32 = i == 0 ? -1 : 1
		hip := r.hip + s.rotate(hips, {side * KID_HIP_WIDE, -0.02, 0})
		to := r.foot[i]
		loose := &d.boots[i]
		if d.far do loose^ = {out(k, to), k.v}
		kid_swing(loose, out(k, to), math.lerp(f32(8), f32(2.8), limp), 0.3)
		foot := linalg.lerp(to, into(k, loose.at), limp)
		if limp > 0.01 do foot = over(k, foot, floor + 0.085)
		leg := foot - hip
		far := s.length(leg)
		if far > KID_LEG * 2.10 do foot = hip + leg * (KID_LEG * 2.10 / far)
		bone := max(KID_LEG, far / 2 + 0.0005)
		q := kid_turned({0, -side * r.out[i], 0})
		ahead := s.rotate(q, {0, 0, -1})
		knee := joint(hip, foot, bone, ahead + {side * 0.10, 0, 0})
		kid_place(w, d, k, i == 0 ? .Thigh_L : .Thigh_R, hip, kid_aim(knee - hip, -ahead))
		kid_place(w, d, k, i == 0 ? .Shin_L : .Shin_R, knee, kid_aim(foot - knee, -ahead))
		stands := sloped * kid_turned({-r.toe[i], -side * r.out[i], 0})
		hangs := kid_aim(knee - foot, -ahead) * kid_turned({-r.toe[i], 0, 0})
		boot := linalg.quaternion_slerp_f32(stands, hangs, clamp(limp + 0.5 * d.air, 0, 1))
		kid_place(w, d, k, i == 0 ? .Boot_L : .Boot_R, foot, boot)
	}

	// ---- His head, on a neck that is not up to it
	kid_spring(&d.nod, clamp(-d.push.z * 0.013 - max(d.head_a.y, -20) * 0.002, -0.6, 0.6), 2.7, 0.20)
	kid_spring(&d.roll, clamp(-d.push.x * 0.013, -0.6, 0.6), 2.4, 0.18)
	kid_spring(&d.turn, r.head.y, 5, 0.45)
	if d.far do d.turn = {r.head.y, 0}
	if k.hurt < 0.02 && !d.far {
		d.nod.v += kid_dice(d, -4, 5)
		d.roll.v += kid_dice(d) < 0.5 ? -7 : 7
	}
	head := kid_turned({r.head.x + d.nod.x, d.turn.x, r.head.z + d.roll.x})
	top := neck + s.rotate(chest, {0, KID_NECK, 0})
	skull := top + s.rotate(linalg.quaternion_slerp_f32(1, head, 0.8), {0, KID_SKULL, 0})
	skull = over(k, skull, floor + 0.23)
	kid_place(w, d, k, .Head, skull, head, head_seen)
	world.get(w, d.part[.Head]).look = kid_paint(d, k)

	// how his head goes, for all that is loose on it, in its own frame
	{
		at := out(k, skull)
		if d.far do d.head_at = at
		v := (at - d.head_at) / world.DT
		a := (v - d.head_v) / world.DT
		if l := s.length(a); l > 160 do a *= 160 / l
		if d.far do a = {}
		d.head_at, d.head_v = at, v
		a = s.unturn(head, s.unturn(k.rot, a))
		for i in 0 ..< 3 do kid_near(&d.head_a[i], a[i], 50)
	}
	on_head :: proc(skull: world.Vec3, head: world.Quat, p: world.Vec3) -> world.Vec3 {return skull + s.rotate(head, p)}
	a := d.head_a
	f := &d.face

	// ---- Brows, hung over his eyes
	for i in 0 ..< 2 {
		e := i == 0 ? KID_EYE_L : KID_EYE_R
		side: f32 = i == 0 ? -1 : 1
		up := e.w + 0.014 + 0.013 * f.brow - 0.006 * abs(f.cross)
		at := kid_h({e.x + 0.026 - 0.012 * max(f.brow, 0), e.y * 1.04, e.z + up})
		tilt := side * (-0.12 - 0.50 * f.cross)
		kid_place(w, d, k, i == 0 ? .Brow_L : .Brow_R, on_head(skull, head, at), head * kid_turned({0, -side * 0.25, -tilt}), head_seen, i == 0 ? 1.1 : 1)
	}
	// ---- Ears
	for i in 0 ..< 2 {
		side: f32 = i == 0 ? -1 : 1
		o := &d.ears[i]
		kid_spring(o, clamp(r.ears * 0.55 - a.y * 0.012 - side * a.x * 0.006, -0.9, 0.9), i == 0 ? 5.5 : 6.3, 0.13)
		o.x = clamp(o.x, -0.95, 0.95)
		back := 0.35 + 0.05 * min(d.pace, 6)
		q := head * kid_turned({0, -side * back, 0}) * linalg.quaternion_angle_axis_f32(side * o.x, {0, 0, 1})
		if i == 0 do q *= linalg.quaternion_angle_axis_f32(math.PI, {0, 0, 1})
		kid_place(w, d, k, i == 0 ? .Ear_L : .Ear_R, on_head(skull, head, kid_h({-0.004, -side * 0.128, -0.030})), q, head_seen)
	}
	// ---- Cheeks full of air, and a tongue
	for i in 0 ..< 2 {
		side: f32 = i == 0 ? -1 : 1
		at := kid_h({0.064 + 0.016 * f.puff, -side * (0.068 + 0.022 * f.puff), -0.062})
		kid_place(w, d, k, i == 0 ? .Cheek_L : .Cheek_R, on_head(skull, head, at), head, head_seen && f.puff > 0.04, 0.70 + 0.42 * f.puff)
	}
	kid_spring(&d.tongue, clamp(0.15 + a.z * 0.02 + max(-k.v.y - 5, 0) * 0.10, -0.2, 2.4), 3.4, 0.16)
	kid_spring(&d.tongue_x, clamp(-a.x * 0.02 + 0.20, -0.9, 0.9), 3.0, 0.16)
	kid_place(w, d, k, .Tongue, on_head(skull, head, kid_h({0.103, 0.012, -0.116 - 0.012 * f.mouth})), head * kid_turned({0, 0, d.tongue_x.x}) * linalg.quaternion_angle_axis_f32(0.42 + clamp(d.tongue.x, -0.3, 2.4), {1, 0, 0}), head_seen && f.tongue > 0.08 && f.mouth > 0.12, 0.35 + 0.75 * f.tongue)

	// ---- The cap, that only lies on him
	kid_spring(&d.cap_nod, r.cap.x - 0.13 - 0.05 * f.brow + clamp(-a.z * 0.006, -0.3, 0.3), 3.6, 0.22)
	kid_spring(&d.cap_roll, r.cap.y + 0.05 + clamp(-a.x * 0.006, -0.3, 0.3), 3.3, 0.20)
	d.cap_up.v += (-9.8 - 1.2 * a.y) * world.DT // what it does while his head goes up and down under it
	d.cap_up.x += d.cap_up.v * world.DT
	if d.cap_up.x < 0 do d.cap_up = {0, max(-0.35 * d.cap_up.v, 0)}
	if d.cap_up.x > 0.13 do d.cap_up = {0.13, min(d.cap_up.v, 0)}
	lift := d.cap_up.x + r.cap.z
	cap := head * kid_turned({d.cap_nod.x, 0, d.cap_roll.x})
	capped := on_head(skull, head, {0, 0.020 + lift, 0})
	kid_place(w, d, k, .Cap, capped, cap, head_seen)
	kid_place(w, d, k, .Crown, capped + s.rotate(cap, kid_h({-0.012, -0.014, 0.198})), cap * kid_turned({0.06, 0, 0.18}), head_seen && k.crown, 1.55)

	// ---- The scarf, and its ends that fly behind him
	round := chest * kid_turned({0.06, 0, 0})
	kid_place(w, d, k, .Scarf, neck, round, head_seen)
	knot := neck + s.rotate(round, KID_KNOT)
	{
		LONG :: f32(0.17)
		at := out(k, knot)
		wind := k.v * 0.22
		if l := s.length(wind); l > 1.6 do wind *= 1.6 / l
		way := world.Vec3{0, -1, 0} - wind + s.rotate(k.rot, s.rotate(chest, {0, 0, -0.35}))
		to := at + linalg.normalize(way) * LONG
		if d.far do d.tail = {to, k.v}
		kid_swing(&d.tail, to, 3.2, 0.24)
		hang := s.unturn(chest, into(k, d.tail.at) - knot)
		// before his belly, not in it
		if hang.z > -0.30 * abs(hang.y) && hang.y < 0.05 do hang.z = -0.30 * abs(hang.y)
		hang = s.rotate(chest, hang)
		if s.length(hang) > 0.01 do kid_place(w, d, k, .Tail, knot, kid_aim(-hang, s.rotate(chest, {0, 0, 1})), head_seen)
	}

	// ---- His pupils lie loose behind glass: thrown about first, and then they look
	for i in 0 ..< 2 {
		p := &d.pupil[i]
		hz: f32 = i == 0 ? 4.4 : 3.6
		inward: f32 = i == 0 ? -1 : 1
		squint := 0.55 * kid_bump(k.hurt, 0, 0.05, 0.6, 1.3) + 0.25 * f.tongue * (1 - f.swirl)
		kid_spring(&p.x, clamp(f.eyes.x * 0.7 + inward * squint + a.x * 0.055, -1.2, 1.2), hz, 0.20)
		kid_spring(&p.y, clamp(f.eyes.y * 0.7 - a.y * 0.045, -1.2, 1.2), hz * 1.1, 0.20)
		if l := s.length2({p.x.x, p.y.x}); l > 1 { // against the edge, and back from it
			n := world.Vec2{p.x.x, p.y.x} / l
			p.x.x, p.y.x = n.x, n.y
			if v := p.x.v * n.x + p.y.v * n.y; v > 0 do p.x.v, p.y.v = p.x.v - 1.5 * v * n.x, p.y.v - 1.5 * v * n.y
		}
	}

	// ---- Stars. He sees them as well as we do
	stars := [3]Kid_Part{.Star_A, .Star_B, .Star_C}
	seen := k.mode == .Dizzy && (k.since > 0.35 || k.ground) || k.mode == .Up && d.rose < 0.4
	for p, i in stars {
		u := d.t * 5.2 + f32(i) * math.TAU / 3
		wide: f32 = k.own ? 0.55 : 0.33
		up := world.Vec3{math.cos(u) * wide, (k.own ? 0.10 : 0.30) + 0.045 * math.sin(u * 2 + 1), math.sin(u) * wide}
		at := skull + s.unturn(k.rot, up)
		kid_place(w, d, k, p, at, conj(k.rot) * kid_turned({0, -u - math.PI / 2, d.t * 3}), seen, 1.25)
	}

	// ---- And how dirty and how wet his clothes are
	for p in Kid_Part do #partial switch p {
	case .Head, .Brow_L, .Brow_R, .Tongue, .Crown, .Star_A, .Star_B, .Star_C:
	case:
		t := world.get(w, d.part[p])
		t.look.z, t.look.w = clamp(k.sore, 0, 1), d.soaked
	}
}
