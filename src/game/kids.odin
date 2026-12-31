package game

import "core:fmt"
import "core:math"
import "core:math/linalg"

import s "prowess:shape"
import "prowess:world"

// The kids to look at, one for each thing that can happen to one. Nothing is played here: it is where a look, a walk or a face is worked on.

kids := world.Scene {
	name  = "kids",
	about = "the kids from the brawl in a row: look at them from all sides",
	begin = kids_begin,
	tick  = kids_tick,
	pose  = kids_pose,
	draw  = kids_draw,
}

@(private = "file")
Show :: enum {
	Stands,
	Swings,
	Struck,
	Taunts,
	Dizzy,
	Wet,
	Falls,
	Walks, // beside the others, round a place of his own
}

@(private = "file")
APART :: f32(1.5) // m, from one to the next

@(private = "file")
show: struct {
	dolls:  [Show]Doll,
	clubs:  [Show]world.Id,
	at:     int, // whom one looks at: 0 all of them, then one after the other
	eyes:   bool, // out of the eyes of that one
	bare:   bool, // nobody there: what the rest of the picture costs
}

@(private = "file")
sand: s.Material_Id

@(private = "file")
place_of :: proc(x: Show) -> world.Vec3 {return {(f32(x) - f32(len(Show) - 1) / 2 + (x == .Walks ? 1.1 : 0)) * APART, 0, 0}}

@(private = "file")
kids_begin :: proc(w: ^world.World) {
	kid_make()
	w.sky = .Day
	show = {}
	if sand == 0 do sand = s.material({name = "trodden sand", color = {0.46, 0.38, 0.26}, other = {0.38, 0.31, 0.21}, pattern = .Speckle, scale = 0.05, rough = 1, density = 1600, bounce = 0.1, friction = 0.8, roll = 0.05, pitch = 120, ring = 0.03})
	_ = world.put(w, {name = "ground", shape = s.paint(s.box({60, 0.5, 60}), sand), at = {0, -0.5, 0}})
	stick := s.join(s.paint(s.capsule({0, -0.12, 0}, {0, 0.55, 0}, 0.026), s.WOOD), s.paint(s.move(s.sphere(0.13), {0, 0.64, 0}), s.RUBBER))
	for x in Show {
		show.dolls[x] = kid_put(w, int(x))
		if x != .Wet && x != .Falls do show.clubs[x] = world.put(w, {name = "stick", shape = stick, moves = true, ghost = true})
	}
	w.view = {at = {0.5, 0.75, 0}, yaw = math.PI + 0.25, pitch = 0.12, far = 11.5, fov = 0.62}
	w.hand.off = true
}

@(private = "file")
kids_tick :: proc(w: ^world.World) {
	world.orbit(w, near = 0.7, far = 40, low = show.eyes ? -1.4 : -0.1)
	n := len(Show) + 1
	if world.pressed(w, .Right) do show.at = (show.at + 1) % n
	if world.pressed(w, .Left) do show.at = (show.at + n - 1) % n
	if world.pressed(w, .Use) {
		show.eyes = !show.eyes
		w.view.yaw, w.view.pitch = show.eyes ? 0 : math.PI + 0.25, 0.12
		w.view.fov = show.eyes ? 1.2 : 0.62
		if !show.eyes do w.view.far = 3.4
	}
	if world.pressed(w, .More) do show.bare = !show.bare
	if world.pressed(w, .Reset) do show.at, show.eyes = 0, false
	if world.pressed(w, .Left) || world.pressed(w, .Right) do w.view.far = show.at == 0 ? 11.5 : 3.4
}

// What each of them is at, u seconds after the beginning.
@(private = "file")
look_of :: proc(x: Show, u: f32) -> (k: Kid_Look) {
	TAU :: math.TAU
	k = {at = place_of(x), rot = 1, ground = true, hurt = 100, struck = 100}
	face: f32 // toward the camera, and the sun
	k.hand = {0.36, 0.72, -0.30}
	k.grip = kid_turned({0.5, 0, 0.35})
	again :: proc(u, every: f32) -> (since: f32, round: int) {
		n := math.floor(u / every)
		return u - n * every, int(n)
	}
	switch x {
	case .Stands: // and talks to whoever is there
		k.pitch = -0.05
		k.crown = true
		one, _ := again(u, 5)
		if one > 2 && one < 4.4 do k.says = max(math.sin(u * 23) * math.sin(u * 7.1), 0) * 0.9
	case .Swings:
		one, n := again(u, 1.5)
		back := kid_bump(one, 0, 0.35, 0.42, 0.56)
		through := kid_ease(0.42, 0.62, one) * (1 - kid_ease(0.9, 1.4, one))
		k.hand = linalg.lerp(k.hand, world.Vec3{0.50, 1.08, 0.18}, back)
		k.hand = linalg.lerp(k.hand, world.Vec3{-0.18, 0.72, -0.52}, through)
		k.grip = kid_turned({0.5 - 0.9 * back + 1.0 * through, 0.9 * through - 0.4 * back, 0.35 + 0.3 * back - 0.9 * through})
		if n % 2 == 1 do k.struck = max(one - 0.55, 0)
		if n % 2 == 1 && one < 0.55 do k.struck = 100
		if n % 2 == 0 && n > 0 do k.struck = one + 0.95
	case .Walks: // round and round, slower and faster; and now and then a jump
		R :: f32(1.35)
		// how far he has come, so that his speed is what it changes by
		way := 2.4 * u - 1.3 * math.cos(u * 0.7) / 0.7
		pace := 2.4 + 1.3 * math.sin(u * 0.7)
		a := way / R
		k.at += {R * math.cos(a), 0, R * math.sin(a)}
		k.v = world.Vec3{-math.sin(a), 0, math.cos(a)} * pace
		face = math.atan2(-k.v.x, -k.v.z)
		one, _ := again(u, 4)
		UP :: f32(3.4) // m/s
		if air := one - 2.6; air > 0 && air < 2 * UP / world.G {
			k.at.y = UP * air - world.G / 2 * air * air
			k.v.y = UP - world.G * air
			k.ground = false
		}
		k.hand = {0.40, 0.80, -0.22}
		k.grip = kid_turned({-0.5, 0, 0.5})
	case .Struck:
		one, n := again(u, 2.2)
		k.hurt = u < 0.3 ? 100 : one
		k.sore = min(f32(n) * 0.17, 1)
		push := math.exp(-one * 9) * (n % 2 == 0 ? f32(1) : -1)
		k.at.x += 0.10 * push
		k.v = {-0.9 * push, 0, 0}
		k.rot = kid_turned({0, 0, 0.35 * push})
	case .Taunts:
		one, _ := again(u, 3)
		if one > 0.4 do k.taunt = one - 0.4
	case .Dizzy: // over he goes, lies there, and gets up
		one, _ := again(u, 6)
		over := kid_ease(0, 0.45, one) * (1 - kid_ease(4.0, 4.3, one))
		k.mode = one < 4.2 ? .Dizzy : .Up
		k.since = one < 4.2 ? one : one - 4.2
		k.ground = one > 0.45
		k.rot = kid_turned({-1.5 * over, 0, 0.25 * over})
		mid := world.Vec3{0, math.lerp(KID_MIDDLE, f32(0.25), over) + 0.5 * kid_bump(one, 0, 0.2, 0.2, 0.45), 0}
		k.at += mid - s.rotate(k.rot, {0, KID_MIDDLE, 0})
		k.sore = 0.7
		k.hand = {0.52, 0.80, 0.05}
	case .Wet:
		k.mode, k.since, k.ground, k.empty = .Wet, u, false, true
		k.at.y = -0.45 + 0.05 * math.sin(u * 2)
	case .Falls:
		k.mode, k.since, k.ground, k.empty = .Falling, u, false, true
		k.v = {0, -9, 0}
		k.at.y = 0.55 + 0.05 * math.sin(u * 3)
		k.rot = kid_turned({0.5 + 0.1 * math.sin(u * 2), 0, 0.2 * math.sin(u * 1.4)})
	}
	q := kid_turned({0, face, 0})
	k.rot = q * k.rot
	k.yaw = face
	k.hand = k.at + s.rotate(k.rot, k.hand)
	k.grip = k.rot * k.grip
	return
}

@(private = "file")
kids_pose :: proc(w: ^world.World) {
	u := f32(w.tick) * world.DT
	for x in Show {
		d := &show.dolls[x]
		k := look_of(x, u)
		mine := show.at == int(x) + 1
		k.own = mine && show.eyes
		if k.own do k.yaw, k.pitch = w.view.yaw, w.view.pitch
		kid_pose(w, d, k)
		if t := world.get(w, show.clubs[x]); t != nil {
			world.place(t, k.hand, k.grip)
			t.unseen = show.bare
		}
		if show.bare do for id in d.part do world.get(w, id).unseen = true
		if k.own do w.view.at, w.view.far = k.at + s.rotate(k.rot, {0, KID_EYE, 0}), 0
		else if mine do w.view.at = x == .Walks ? k.at + {0, 0.75, 0} : place_of(x) + {0, 0.80, 0}
	}
	// For the plays: how far a hand or a boot is from the arm or leg it belongs to, at most, and the lowest sole
	apart, low: f32 = 0, 9
	for x in Show {
		d := &show.dolls[x]
		for two in ([?][2]Kid_Part{{.Fore_L, .Hand_L}, {.Fore_R, .Hand_R}, {.Shin_L, .Boot_L}, {.Shin_R, .Boot_R}, {.Head, .Cap}}) {
			a, b := world.get(w, d.part[two[0]]), world.get(w, d.part[two[1]])
			apart = max(apart, s.length(a.at - b.at))
		}
		if x != .Wet do for p in ([?]Kid_Part{.Boot_L, .Boot_R}) {
			b := world.get(w, d.part[p])
			low = min(low, b.at.y - KID_ANKLE * abs(s.rotate(b.rot, {0, 1, 0}).y))
		}
	}
	world.probe(w, "apart", apart)
	world.probe(w, "low", low)
	if show.at == 0 do w.view.at = {0.5, 0.75, 0}
}

@(private = "file")
kids_draw :: proc(w: ^world.World) {
	if fade := 1 - clamp(f32(w.tick) / world.TICK_HZ - 9, 0, 1); fade > 0 {
		world.say(w, {0, -0.90}, 0.034, "right drag to turn     wheel     A D from one to the next     E out of his eyes", color = {0.1, 0.1, 0.12, 0.85 * fade}, mid = true)
	}
	if show.at > 0 do world.say(w, {0, 0.88}, 0.04, "%s", fmt.tprint(Show(show.at - 1)), color = {0.1, 0.1, 0.12, 0.9}, mid = true)
}
