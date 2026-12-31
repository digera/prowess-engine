package game

import s "prowess:shape"
import "prowess:world"

// A kid, as he is drawn. This is a stand-in: a capsule. What he is asked for stays the same.

HUES :: 8 // so many kids that can be told apart

// Everything the picture of him follows from. He is asked for anew each tick, and nothing of it is remembered by who asks.
Kid_Look :: struct {
	at:       world.Vec3, // between his feet, where he stands. On the ground if he is on it
	rot:      world.Quat, // of his body: 1 is upright, looking along -z. Turned over when he tumbles. The yaw is in it
	v:        world.Vec3, // m/s
	yaw:      f32, // where he looks, radians: as in world.View
	pitch:    f32,
	hand:     world.Vec3, // where in the world his right hand is, on the handle
	grip:     world.Quat, // and how what he holds is turned: its handle runs along its own y
	mode:     Kid_Mode,
	since:    f32, // seconds in this mode
	hurt:     f32, // seconds since he was last struck; big if never
	struck:   f32, // seconds since he last struck somebody
	sore:     f32, // 0 fresh .. 1 and more: how battered he is
	ground:   bool, // he stands on something
	taunt:    f32, // seconds into making fun of the others, 0 if he does not
	crown:    bool, // he leads
	own:      bool, // it is his eyes that the picture is seen from: no head then, but arms, legs and coat
}

Kid_Mode :: enum u8 {
	Up, // on his feet, or jumping
	Dizzy, // knocked off them
	Wet, // in the sea, waving
	Falling, // back from the sky
}

Doll :: struct {
	on:   bool,
	hue:  int,
	part: world.Id,
}

@(private = "file")
stand_in: s.Shape

// Shapes and materials, once. Call it when a scene begins.
kid_make :: proc() {
	if stand_in == 0 do stand_in = s.paint(s.capsule({0, 0.26, 0}, {0, 1.14, 0}, 0.26), s.CHALK)
}

kid_put :: proc(w: ^world.World, hue: int) -> (d: Doll) {
	d = {on = true, hue = hue % HUES}
	d.part = world.put(w, {name = "kid", shape = stand_in, moves = true, ghost = true})
	return
}

kid_take :: proc(w: ^world.World, d: ^Doll) {
	if d.on do world.take(w, d.part)
	d^ = {}
}

// From Scene.pose, once a tick.
kid_pose :: proc(w: ^world.World, d: ^Doll, k: Kid_Look) {
	t := world.get(w, d.part)
	if t == nil do return
	world.place(t, k.at, k.rot)
	t.unseen = k.own
}
