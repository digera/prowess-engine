package world

import "core:math"
import b3 "vendor:box3d"

import "prowess:shape"

// All that a player does reaches the world through this, once a tick, whether a mouse says it or a play. Nothing in a game reads a
// device. That is why every session can be written down, and every test plays as a player does.
Input :: struct {
	cursor: Vec2, // from the middle of the picture, in halves of its height: y 1 is the top
	turn:   Vec2, // of the view, radians
	zoom:   f32, // in clicks of a wheel, in is positive
	held:   bit_set[Act;u32],
}

// What a player can do. Which keys do it is in main/window.odin; what it does is the game's affair.
Act :: enum u32 {
	Grab,
	More,
	Reset,
	Slow,
	Left,
	Right,
	Forth,
	Back,
	Jump,
	Use,
	Bots, // with them, or without
}

down :: proc(w: ^World, a: Act) -> bool {return a in w.input.held}
pressed :: proc(w: ^World, a: Act) -> bool {return a in w.input.held && a not_in w.before.held}
released :: proc(w: ^World, a: Act) -> bool {return a not_in w.input.held && a in w.before.held}
// How far the cursor went in this tick.
slide :: proc(w: ^World) -> Vec2 {return w.tick == 0 ? {} : w.input.cursor - w.before.cursor}

// Where the picture is seen from. It is part of the world, since what a cursor is on depends on it.
View :: struct {
	at:         Vec3, // looked at
	yaw, pitch: f32,
	far:        f32, // from there
	fov:        f32, // up and down, radians
	roll:       f32, // to the right, radians: for somebody who is knocked over
}

Eye :: struct {
	at, right, up, fwd: Vec3,
	tan:                f32, // of half the fov
}

eye :: proc "contextless" (v: View) -> (e: Eye) {
	sy, cy := math.sincos(v.yaw)
	sp, cp := math.sincos(v.pitch)
	e.fwd = {-sy * cp, -sp, -cy * cp}
	e.right = {cy, 0, -sy}
	e.up = shape.cross(e.right, e.fwd)
	if v.roll != 0 {
		sr, cr := math.sincos(v.roll)
		e.right, e.up = e.right * cr - e.up * sr, e.up * cr + e.right * sr
	}
	e.at = v.at - e.fwd * v.far
	e.tan = math.tan(v.fov / 2)
	return
}

// Where it is seen from between the last tick and this one. Things are drawn there, and an eye that walks has to be as smooth as they are.
view_between :: proc "contextless" (w: ^World, share: f32) -> (v: View) {
	v = w.view
	v.at += (w.view_was.at - v.at) * (1 - share)
	v.yaw += (w.view_was.yaw - v.yaw) * (1 - share)
	v.pitch += (w.view_was.pitch - v.pitch) * (1 - share)
	v.roll += (w.view_was.roll - v.roll) * (1 - share)
	v.far += (w.view_was.far - v.far) * (1 - share)
	return
}

// The way out through a point of the picture, one metre deep.
through :: proc "contextless" (e: Eye, c: Vec2) -> Vec3 {return e.fwd + (e.right * c.x + e.up * c.y) * e.tan}

// Where in the picture a place is.
seen :: proc "contextless" (e: Eye, p: Vec3) -> (c: Vec2, deep: f32) {
	d := p - e.at
	deep = shape.dot(d, e.fwd)
	if deep <= 1e-3 do return
	return {shape.dot(d, e.right), shape.dot(d, e.up)} / (deep * e.tan), deep
}

// Round what is looked at, nearer and farther. Call it from a scene's tick if that is the camera it wants.
orbit :: proc(w: ^World, near: f32 = 1.5, far: f32 = 12, low: f32 = 0.05, high: f32 = 1.45) {
	v := &w.view
	v.yaw += w.input.turn.x
	v.pitch = clamp(v.pitch + w.input.turn.y, low, high)
	if w.hand.holds == {} do v.far = clamp(v.far * math.pow(0.9, w.input.zoom), near, far)
}

// A hand that takes hold of things. It is a body of its own that goes where the cursor is, and a spring from it to the thing. The spring
// can only pull so hard, so a thing in the hand still bumps into others and does not go through walls, and when it is let go it keeps the
// speed it had: that is all there is to throwing.
Hand :: struct {
	body:  b3.BodyId,
	joint: b3.JointId,
	holds: Id,
	deep:  f32, // metres into the picture
	at:    Vec3,
	over:  Id, // what it would take hold of
	off:   bool, // a scene that has other uses for the button
}

HAND_HZ :: f32(7) // how tightly it follows
HAND_G :: f32(60) // the hardest pull, in times the weight of what it holds
THROW_MOST :: f32(9) // m/s
REACH :: f32(60)
FINGER :: f32(0.03) // m

@(private)
hand_begin :: proc(w: ^World) {
	bd := b3.DefaultBodyDef()
	bd.type = .kinematicBody
	bd.enableSleep = false
	w.hand.body = b3.CreateBody(w.id, bd)
}

@(private)
hand_step :: proc(w: ^World) {
	h := &w.hand
	if h.off do return
	e := eye(w.view)
	way := through(e, w.input.cursor)
	t := get(w, h.holds)
	if t == nil do h.holds = {}
	if t != nil && !down(w, .Grab) {
		hand_open(w)
		t = nil
	}
	if t == nil {
		h.over = {}
		if r, ok := ray(w, e.at, way * REACH, FINGER); ok && moves(w, r.id) {
			h.over = r.id
			if pressed(w, .Grab) do hand_close(w, r, e)
		}
		return
	}
	h.deep = clamp(h.deep * (1 + 0.06 * w.input.zoom), 0.5, REACH)
	to := e.at + way * h.deep
	to.y = max(to.y, w.lowest)
	h.at = to
	b3.Body_SetTargetTransform(h.body, {to, 1}, DT, true)
	b3.Body_SetAwake(t.body, true)
}

@(private)
hand_close :: proc(w: ^World, r: Ray, e: Eye) {
	h := &w.hand
	t := get(w, r.id)
	h.holds, h.deep, h.at = r.id, shape.dot(r.at - e.at, e.fwd), r.at
	b3.Body_SetTransform(h.body, r.at, 1)
	b3.Body_SetLinearVelocity(h.body, {})
	jd := b3.DefaultMotorJointDef()
	jd.bodyIdA, jd.bodyIdB = h.body, t.body
	jd.localFrameA = {{}, 1}
	jd.localFrameB = {shape.unturn(t.rot, r.at - t.at), conj(t.rot)}
	m := mass(t)
	jd.linearHertz, jd.linearDampingRatio, jd.maxSpringForce = HAND_HZ, 0.8, HAND_G * G * m
	jd.maxVelocityTorque = 0.4 * G * m * t.size * 0.1 // a loose grip: it swings a little and settles
	h.joint = b3.CreateMotorJoint(w.id, jd)
}

@(private)
hand_open :: proc(w: ^World) {
	h := &w.hand
	if b3.Joint_IsValid(h.joint) do b3.DestroyJoint(h.joint, true)
	if t := get(w, h.holds); t != nil {
		v := speed(t)
		if l := shape.length(v); l > THROW_MOST do set_speed(t, v * (THROW_MOST / l))
	}
	h.joint, h.holds = {}, {}
}
