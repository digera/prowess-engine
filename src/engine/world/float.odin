package world

import "core:math"
import b3 "vendor:box3d"

import "prowess:sea"
import "prowess:shape"

// What floats, floats because of what it is made of. Water pushes up with the weight of the water that is not there because the thing is,
// and Box3D pulls down with the weight of the thing. The first comes from the volume of its shape, the second from the density of its
// material; nothing anywhere says "this one floats".

DRAG :: f32(1.6) // 1/s: how soon the water that a thing pushes out of the way slows it down
DRAG_FAST :: f32(1.1) // 1/m: and how much more if it is fast

@(private)
fill_of :: proc(w: ^World, s: shape.Shape) -> ^shape.Fill {
	if s not_in w.fills {
		f := new(shape.Fill)
		f^ = shape.fill(s)
		w.fills[s] = f
	}
	return w.fills[s]
}

@(private)
float :: proc(w: ^World) {
	if !w.sea.on do return
	sea.at(&w.sea, f64(w.tick) * f64(DT))
	top := w.sea.level // no crest is higher
	for o in w.sea.waves do top += 1.25 * o.high
	for &t in w.things do if t.on && t.moves && !t.ghost {
		t.wet = 0
		f := fill_of(w, t.shape)
		if f.count == 0 do continue
		part := f.volume * t.size * t.size * t.size / f32(f.count)
		thick := math.pow(part, 1.0 / 3)
		b := shape.bounds(t.shape)
		if t.at.y + shape.turned({b.lo * t.size, b.hi * t.size}, t.rot).lo.y - thick > top do continue // most of what is on land asks no wave
		mid := b3.Body_GetWorldCenter(t.body)
		v, o := b3.Body_GetLinearVelocity(t.body), b3.Body_GetAngularVelocity(t.body)
		force, twist: Vec3
		for q in f.at[:f.count] {
			p := t.at + shape.rotate(t.rot, q * t.size)
			y, stream := sea.flow(&w.sea, p.x, p.z)
			under := clamp((y - p.y) / thick + 0.5, 0, 1)
			if under <= 0 do continue
			t.wet += under / f32(f.count)
			r := p - mid
			rel := v + shape.cross(o, r) - stream
			water := w.sea.density * part * under
			push := Vec3{0, G * water, 0} - rel * Vec3{t.drag, 1, t.drag} * water * (DRAG + DRAG_FAST * shape.length(rel))
			force += push
			twist += shape.cross(r, push)
		}
		if t.wet <= 0 do continue
		b3.Body_ApplyForceToCenter(t.body, force, true)
		b3.Body_ApplyTorque(t.body, twist, true)
	}
}

// Pushes a thing at a place in the world, in newtons, for this tick.
push :: proc(t: ^Thing, force: Vec3, at: Vec3) {
	if t.moves && !t.ghost do b3.Body_ApplyForce(t.body, force, at, true)
}
