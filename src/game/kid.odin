package game

import "core:math/linalg"

import s "prowess:shape"
import "prowess:world"

// A kid, as he is drawn: ghosts, one for each stiff piece of him, put where they belong once a tick. What is known of him is Kid_Look, and
// everything else follows from it and from what his body did a moment ago: his walk from the ground he covers, the wobble of his head from how
// he is pushed about, his face from all of it. So whoever shows him, host or guest, need only say what Kid_Look asks.
//
//   kid_body.odin    his shapes, cloth and colours
//   kid_moves.odin   how he stands, walks, flies, lies and swims
//   kid_face.odin    what his face does, and what is loose on him
//   kids.odin        a scene to look at him in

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
	empty:    bool, // he holds nothing: then hand and grip are not looked at
	mode:     Kid_Mode,
	since:    f32, // seconds in this mode
	hurt:     f32, // seconds since he was last struck; big if never
	struck:   f32, // seconds since he last struck somebody
	sore:     f32, // 0 fresh .. 1 and more: how battered he is
	ground:   bool, // he stands on something
	up:       world.Vec3, // and which way is up from there: his boots go by it. Nothing for level ground
	taunt:    f32, // seconds into making fun of the others, 0 if he does not
	says:     f32, // 0..1, how far his mouth is open because he talks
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
	on:      bool,
	hue:     int,
	part:    [Kid_Part]world.Id,
	using m: Kid_Memory,
}

kid_put :: proc(w: ^world.World, hue: int) -> (d: Doll) {
	kid_make()
	d = {on = true, hue = hue % HUES}
	// One of each piece, too small and too deep down to be seen: so the GPU knows them all from the first picture on, and no star or crown
	// that comes later has to be compiled while they play.
	spare :: "spare kid"
	there := false
	for &t in w.things do if t.on && t.name == spare do there = true
	if !there do for p in Kid_Part do _ = world.put(w, {name = spare, shape = kid_shapes[p], at = {0, -80, 0}, size = 0.01, ghost = true})

	for p in Kid_Part do d.part[p] = world.put(w, {name = "kid", shape = kid_shapes[p], moves = true, ghost = true, unseen = true})
	h := KID_HUES[d.hue]
	dye :: proc(w: ^world.World, d: ^Doll, a, b: u32, parts: ..Kid_Part) {
		for p in parts do world.get(w, d.part[p]).look = {f32(a), f32(b), 0, 0}
	}
	dye(w, &d, h.skin, 0, .Ear_L, .Ear_R, .Cheek_L, .Cheek_R, .Hand_L, .Hand_R)
	dye(w, &d, h.hair, 0, .Brow_L, .Brow_R)
	dye(w, &d, h.cap, h.scarf, .Cap)
	dye(w, &d, h.scarf, h.spots, .Tail)
	dye(w, &d, h.coat, h.cap, .Chest, .Skirt_L, .Skirt_R, .Upper_L, .Upper_R, .Sleeve_R, .Fore_L, .Fore_R)
	dye(w, &d, h.legs, h.scarf, .Thigh_L, .Thigh_R, .Shin_L, .Shin_R)
	dye(w, &d, h.boots, h.scarf, .Boot_L, .Boot_R)
	dye(w, &d, h.scarf, h.spots, .Scarf)
	d.dice = u32(hue + 1) * 0x9E3779B9
	d.blink_in = 1
	return
}

kid_take :: proc(w: ^world.World, d: ^Doll) {
	if d.on do for id in d.part do world.take(w, id)
	d^ = {}
}

// From Scene.pose, once a tick.
kid_pose :: proc(w: ^world.World, d: ^Doll, k: Kid_Look) {
	if !d.on || world.get(w, d.part[.Head]) == nil do return
	k := k
	if k.rot == 0 do k.rot = 1
	if k.grip == 0 do k.grip = 1
	if k.up == {} do k.up = {0, 1, 0}
	kid_feel(d, k)
	r := kid_rig(d, k)
	kid_hang(w, d, k, r)
	d.fresh = false
}

// A piece of him, from the frame of his body to where it is in the world. far: he was put somewhere else altogether.
@(private)
kid_place :: proc(w: ^world.World, d: ^Doll, k: Kid_Look, p: Kid_Part, at: world.Vec3, rot: world.Quat, seen := true, size: f32 = 1) {
	t := world.get(w, d.part[p])
	there, turned := k.at + s.rotate(k.rot, at), linalg.normalize(k.rot * rot)
	if t.unseen || d.far do world.move_to(t, there, turned)
	else do world.place(t, there, turned)
	t.unseen, t.size = !seen, size
}
