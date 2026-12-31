package sound

import "core:math"
import "core:slice"
import "core:sync"

import "prowess:shape"
import "prowess:world"

SOUNDS_A_TICK :: 32 // the loudest of them
// Two silver balls of 20 cm touch for one thousandth of a second, and what one hears is a thud. This much of it makes a clack. It is taste:
// 1 is the truth, less is crisper
HARD :: f32(0.25)
LEAN :: f32(14) // 1/s for each that leans on it: a ball in the air rings, one in a heap clacks
LOUD :: f32(5) // so that one good blow is heard well, and a hundred at once still are below the limit most of the time

// Lets everything ring that was struck in the last tick.
hear :: proc(m: ^Mixer, w: ^world.World) {
	sync.atomic_store_explicit(&m.walls, w.sky == .Studio ? 1 : 0.1, .Relaxed)
	e := world.eye(w.view)
	all := make([dynamic]Blow, 0, len(w.hits) * 2)
	defer delete(all)
	for h in w.hits {
		two := [2]^world.Thing{world.get(w, h.a), world.get(w, h.b)}
		if two[0] == nil || two[1] == nil do continue
		of := [2]shape.Material{shape.materials[h.of[0]], shape.materials[h.of[1]]}
		voice := [2]Voice{voice_of(two[0], of[0]), voice_of(two[1], of[1])}
		// how much of it weighs against the other, and how round they are where they meet: what stands fast is a wall
		heavy, bent, gives: f32
		for t, i in two {
			if t.moves do heavy, bent = heavy + 1 / world.mass(t), bent + 1 / voice[i].radius
			gives += 1 / stiff(of[i])
		}
		if heavy == 0 do continue
		mass := 1 / heavy
		// Hertz, 1882: how long two round things touch. The harder they meet, the shorter
		touch := HARD * 2.87 * math.pow(mass * mass * bent * gives * gives / h.speed, 0.2)
		push := mass * h.speed * (1 + max(of[0].bounce, of[1].bounce))
		// a hundred times as fast is far more than a hundred times as loud. Some of that is held back, or one would never hear the soft ones
		push *= math.pow(h.speed, -0.35)
		for t, i in two {
			d := t.at - e.at
			far := max(shape.length(d), 0.1)
			way := h.way * (i == 0 ? 1 : -1) // from its middle to where it was struck
			place := shape.unturn(t.rot, h.at - t.at)
			held := LEAN * f32(max(world.touching(t) - 1, 0))
			if w.hand.holds == t.id do held += 4 * LEAN // skin
			append(&all, Blow {
				who = u64(t.id.at) | u64(t.id.gen) << 16 | u64(h.of[i]) << 32,
				voice = voice[i],
				// The two are thrown apart, so one pushes the air where the other pulls, and at one moment nothing would be left of it. But
				// one of them is farther off, and is heard later: half a thousandth of a second that makes a thud into a click
				hour = f64(w.tick - 1) * f64(world.DT) + f64(h.late + (far - shape.length(h.at - e.at)) / AIR),
				push = push / weight(t, of[i], voice[i]),
				touch = touch,
				face = -shape.dot(way, d) / far,
				turn = math.atan2(place.z, place.x),
				rim = clamp(math.sqrt(place.x * place.x + place.z * place.z) / max(shape.length(place) - place.y, 1e-3), 0, 1),
				held = held,
				near = LOUD / (1 + 0.25 * far),
				side = clamp(1.8 * shape.dot(d, e.right) / far, -1, 1),
				send = LOUD / (2 + 0.08 * far), // what comes from the walls is as loud everywhere
			})
		}
	}
	if len(all) > SOUNDS_A_TICK do slice.sort_by(all[:], proc(a, b: Blow) -> bool {return a.push * a.voice.radius * a.near > b.push * b.voice.radius * b.near})
	for b in all[:min(len(all), SOUNDS_A_TICK)] do strike(m, b)
}

@(private)
voice_of :: proc(t: ^world.Thing, of: shape.Material) -> (v: Voice) {
	b := shape.bounds(t.shape)
	d := (b.hi - b.lo) * t.size
	size := clamp((d.x + d.y + d.z) / 3, 0.02, 4)
	v = {hz = of.pitch / size, fade = of.ring * math.sqrt(size), radius = size / 2, knocks = t.moves}
	if _, ball := shape.is_ball(t.shape); ball do v.kind, v.hz = .Round, 4 * v.hz
	else if shape.has(t.shape, .Bowl) do v.kind = .Hollow
	return
}

// kg. Of what stands fast, about.
@(private)
weight :: proc(t: ^world.Thing, of: shape.Material, v: Voice) -> f32 {
	if t.moves do return world.mass(t)
	return of.density * 4.19 * v.radius * v.radius * v.radius * (v.kind == .Hollow ? 0.15 : 1)
}

// Pa: how little it gives. Nobody has to say it: what a ball of it weighs and how high it rings leave only one answer.
@(private)
stiff :: proc(of: shape.Material) -> f32 {
	shear := math.PI * 4 * of.pitch / 2.654 // m/s, how fast it shakes: the first tone of the ball in bell.odin, the other way round
	return 2.7 * of.density * shear * shear / 0.87
}
