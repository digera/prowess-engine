package game

import "core:math"

import s "prowess:shape"
import "prowess:world"

// Somebody to play with while nobody is there. A bot has no powers: he fills the wants of his seat, as a person does with a mouse and four keys, and
// the rest is up to the same body and the same cudgel. He is not meant to win. He is slow to turn, swings too early, forgets the edge now and
// then, and has to make fun of whoever he hit.

BOT_NEAR :: f32(1.25) // m: from here he can reach somebody
BOT_EDGE :: f32(4.4) // m from the middle: farther out he begins to mind

Brain :: struct {
	doing: enum u8 {
		Walk,
		Wind, // the hand goes back
		Swing,
		Rest,
	},
	left:  f32, // s of it
	last:  f32, // s it was to take
	foe:   int,
	think: f32, // s until he looks round again
	off:   f32, // rad: so much he aims beside
	round: f32, // -1..1: which way he circles
	rash:  bool, // does not see the edge
	from:  world.Vec2, // of the swing, and where to
	to:    world.Vec2,
	stuck: f32, // s that he walks and gets nowhere
	jump:  f32, // s that he holds the key
	tease: bool, // the last blow is still to be laughed at
}

// In practice: he gets up, comes back to where he can be hit, and holds still.
SPAR :: f32(1.35) // m before the eyes of whoever practises
bot_spar :: proc(w: ^world.World, i: int) {
	k := &brawl.kids[i]
	k.wants.held, k.wants.cursor = {}, {}
	if k.mode != .Up || brawl.me < 0 || brawl.kids[brawl.me].mode != .Up do return
	t, me := world.get(w, k.body_id), world.get(w, brawl.kids[brawl.me].body_id)
	f := world.Vec3{-math.sin(brawl.yaw), 0, -math.cos(brawl.yaw)}
	d := me.at + f * SPAR - t.at
	d.y = 0
	far := s.length(d)
	k.wants.yaw = brawl.yaw + math.PI // face to face
	if far < 0.12 do return
	if s.length(me.at - t.at) < far && far > 1.2 * SPAR do d += world.Vec3{-f.z, 0, f.x} * 0.8 // round him, not through him
	if far < 0.5 && int(k.since * 12) % 3 != 0 do return // the last steps are small ones
	k.wants.held = walk_to(k.wants.yaw, d / far)
}

// Which keys take somebody there who looks here.
@(private = "file")
walk_to :: proc(yaw: f32, way: world.Vec3) -> (held: bit_set[world.Act;u32]) {
	f := world.Vec3{-math.sin(yaw), 0, -math.cos(yaw)}
	ahead, aside := s.dot(way, f), s.dot(way, {-f.z, 0, f.x})
	if ahead > 0.35 do held += {.Forth}
	if ahead < -0.35 do held += {.Back}
	if aside > 0.35 do held += {.Right}
	if aside < -0.35 do held += {.Left}
	return
}

bot_think :: proc(w: ^world.World, i: int) {
	k := &brawl.kids[i]
	b := &k.brain
	a := &k.wants
	DT :: world.DT
	a.held = {}
	if k.mode != .Up {
		a.cursor *= 1 - 6 * DT
		b.doing, b.left = .Rest, 0.25
		return
	}
	t := world.get(w, k.body_id)
	b.think -= DT
	b.left -= DT
	if b.think <= 0 {
		b.think = world.chance(w, 0.5, 1.1)
		b.foe = -1
		least := f32(99)
		for &o, n in brawl.kids do if o.on && n != i && o.mode == .Up && o.safe <= 0 {
			d := s.length(world.get(w, o.body_id).at - t.at) + world.chance(w, 0, 1.5)
			d -= 0.28 * min(o.hurt, 12) + (o.bot ? 0 : 0.8) // whoever had it easy for long, and people before bots
			if d < least do b.foe, least = n, d
		}
		b.round = world.chance(w, -1, 1)
		b.rash = world.chance(w) < 0.10
		b.off = world.chance(w, -0.22, 0.22)
	}
	// where to: to the other one, or home
	d := -t.at
	seen := b.foe >= 0 && brawl.kids[b.foe].on && brawl.kids[b.foe].mode != .Wet && brawl.kids[b.foe].mode != .Falling
	if seen do d = world.get(w, brawl.kids[b.foe].body_id).at - t.at
	spared := seen && (brawl.kids[b.foe].mode != .Up || brawl.kids[b.foe].safe > 0) // he lies there, or has only just got up: that is no fun
	d.y = 0
	far := s.length(d)
	out := math.sqrt(t.at.x * t.at.x + t.at.z * t.at.z)
	if far > 0.05 {
		to := math.atan2(-d.x, -d.z) + b.off
		turn := math.mod(to - a.yaw + 5 * math.PI, math.TAU) - math.PI
		a.yaw += clamp(turn * 7, -4.5, 4.5) * DT
	}
	a.pitch += (0.08 - a.pitch) * 3 * DT

	// where his feet go
	step := far > 0.05 ? d / max(far, 0.05) : {}
	walk: world.Vec3
	if !seen do walk = out > 1.2 ? step : {}
	else if far > (spared ? 2.2 : BOT_NEAR) do walk = step
	else if far < (spared ? 1.8 : 0.8) do walk = -step
	if seen && far < 3 do walk += world.Vec3{-step.z, 0, step.x} * b.round * 0.7
	if out > BOT_EDGE && !b.rash {
		home := world.Vec3{-t.at.x, 0, -t.at.z} / out
		if s.dot(walk, home) < 0.2 do walk = far < 1.6 && out < BOT_EDGE + 0.5 ? {} : home
	}
	if s.length(walk) > 0.3 {
		a.held += walk_to(a.yaw, walk)
		b.stuck = s.length(world.speed(t)) < 0.6 ? b.stuck + DT : 0
		if b.stuck > 0.5 do b.stuck, b.jump, b.round = 0, 0.12, -b.round
	}
	b.jump -= DT
	if b.jump < -2 && world.chance(w) < 0.15 * DT do b.jump = 0.1
	if b.jump > 0 do a.held += {.Jump}

	// his hand
	switch b.doing {
	case .Walk:
		a.cursor *= 1 - 5 * DT
		if seen && !spared && far < 1.9 && b.left <= 0 {
			b.doing = .Wind
			b.last = world.chance(w, 0.28, 0.6)
			b.left = b.last
			side: f32 = world.chance(w) < 0.6 ? 1 : -1
			b.from = {side * 0.43, world.chance(w, -0.05, 0.12)}
			b.to = {-side * 0.43, world.chance(w, -0.14, 0.02)}
			if world.chance(w) < 0.25 do b.from, b.to = {0.10, 0.43}, {-0.05, -0.42} // from above
		}
	case .Wind:
		a.cursor += (b.from - a.cursor) * min(9 * DT, 1)
		if b.left <= 0 {
			b.doing = .Swing
			b.last = world.chance(w, 0.09, 0.17)
			b.left = b.last
		}
	case .Swing:
		a.held += {.Grab}
		a.cursor = b.from + (b.to - b.from) * clamp(1 - b.left / b.last, 0, 1)
		if b.left <= -0.18 { // and he follows through
			b.doing = .Rest
			b.left = world.chance(w, 0.5, 1.3)
			b.tease = world.chance(w) < 0.6
		}
	case .Rest:
		a.cursor *= 1 - 5 * DT
		if b.tease && k.struck < 0.8 {
			a.held += {.Use}
			b.tease = false
			b.left += 0.9
		}
		if b.left <= 0 do b.doing, b.left = .Walk, world.chance(w, 0, 0.4)
	}
	if l := s.length2(a.cursor); l > RIM do a.cursor *= RIM / l
}
