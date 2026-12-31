package sound

import "core:math"

import "prowess:shape"
import "prowess:world"

BLOWS_A_TICK :: 10

// Lets everything ring that was struck in the last tick.
hear :: proc(m: ^Mixer, w: ^world.World) {
	e := world.eye(w.view)
	count := 0
	for h in w.hits {
		if count >= BLOWS_A_TICK do break
		at, _ := world.seen(e, h.at)
		far := shape.length(h.at - e.at)
		for id, side in ([2]world.Id{h.a, h.b}) {
			t := world.get(w, id)
			if t == nil do continue
			of := shape.materials[h.of[side]]
			b := shape.bounds(t.shape)
			d := (b.hi - b.lo) * t.size
			size := clamp((d.x + d.y + d.z) / 3, 0.02, 4)
			// what stands fast and is struck by something small does not ring as if it were struck by its like
			part := t.moves ? f32(1) : 0.30
			loud := clamp((h.speed - 0.1) * 0.14, 0, 0.8) * part / (1 + far * 0.15)
			if loud < 0.003 do continue
			strike(m, {pitch = of.pitch / size, ring = of.ring * math.sqrt(size), loud = loud, hard = clamp(h.speed * 0.2, 0, 1), side = clamp(at.x, -1, 1)})
			count += 1
		}
	}
}
