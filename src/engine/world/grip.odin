package world

import "core:math"
import b3 "vendor:box3d"

import "prowess:shape"

// Somebody who holds something, and stands on his feet: what a game needs to make a person out of a body, without a word to Box3D.
//
// A grip is a hand that nothing can touch, and a spring from it to the origin of what it holds. The hand goes where the game says, the spring
// pulls only so hard, and some of the pull goes back into whoever the hand belongs to. A second, weaker spring turns the thing. So what is held
// lags, swings through and comes back, and still bumps into others and stops at walls. Hand is the same idea for a mouse.
Grip :: struct {
	who:   Id, // is pulled in his turn. {} for nobody
	what:  Id,
	at:    Vec3,
	body:  b3.BodyId,
	joint: b3.JointId,
}

// How it is held in this tick.
Hold :: struct {
	at:    Vec3, // where the hand is to be
	rot:   Quat, // and how what it holds is to be turned
	hz:    f32, // how tightly it follows the hand
	pull:  f32, // newtons, the hardest
	turn:  f32, // Hz, how soon it is turned. 0 lets it dangle
	twist: f32, // newton metres, the hardest
	calm:  f32, // 1: it is turned without swinging past. Less, and it swings
	back:  f32, // so much of the pull goes back into who holds it, 0..1
}

GRIP_JUMP :: f32(0.5) // m in one tick: more than that was no motion, but somebody who was put elsewhere

grip_make :: proc(w: ^World, who, what: Id) -> (g: Grip) {
	t := get(w, what)
	if t == nil do return
	bd := b3.DefaultBodyDef()
	bd.type = .kinematicBody
	bd.enableSleep = false
	bd.position, bd.rotation = t.at, t.rot
	g = {who = who, what = what, at = t.at, body = b3.CreateBody(w.id, bd)}
	jd := b3.DefaultMotorJointDef()
	jd.bodyIdA, jd.bodyIdB = g.body, t.body
	jd.localFrameA, jd.localFrameB = {{}, 1}, {{}, 1}
	g.joint = b3.CreateMotorJoint(w.id, jd)
	return
}

// Before what it holds is taken out of the world.
grip_take :: proc(w: ^World, g: ^Grip) {
	if g.what != {} && b3.Joint_IsValid(g.joint) do b3.DestroyJoint(g.joint, true)
	if g.what != {} && b3.Body_IsValid(g.body) do b3.DestroyBody(g.body)
	g^ = {}
}

// Once a tick, from Scene.tick.
grip_step :: proc(w: ^World, g: ^Grip, h: Hold) {
	t := get(w, g.what)
	if t == nil do return
	b3.MotorJoint_SetLinearHertz(g.joint, h.hz)
	b3.MotorJoint_SetLinearDampingRatio(g.joint, 1)
	b3.MotorJoint_SetMaxSpringForce(g.joint, h.pull)
	b3.MotorJoint_SetAngularHertz(g.joint, h.turn)
	b3.MotorJoint_SetAngularDampingRatio(g.joint, h.calm)
	b3.MotorJoint_SetMaxSpringTorque(g.joint, h.twist)
	if shape.length(h.at - g.at) > GRIP_JUMP {
		b3.Body_SetTransform(g.body, h.at, h.rot)
		b3.Body_SetLinearVelocity(g.body, {})
		b3.Body_SetAngularVelocity(g.body, {})
	} else do b3.Body_SetTargetTransform(g.body, {h.at, h.rot}, DT, true)
	g.at = h.at
	b3.Body_SetAwake(t.body, true)
	if who := get(w, g.who); who != nil && h.back > 0 {
		f := b3.Joint_GetConstraintForce(g.joint) // of the tick before
		b3.Body_ApplyForceToCenter(who.body, f * -h.back, true)
	}
}

// Turns a thing as a spring would: hz is how soon, calm 1 is without swinging past, most is the hardest, in rad/s2. The game says how strongly it
// turns and not with what force, so a long thing and a short one obey alike.
turn_to :: proc(t: ^Thing, rot: Quat, hz, calm, most: f32) {
	if !t.moves || t.ghost do return
	q := rot * conj(t.rot)
	if q.w < 0 do q = -q
	axis := Vec3{q.x, q.y, q.z}
	l := shape.length(axis)
	way := l > 1e-6 ? axis * (2 * math.atan2(l, q.w) / l) : 2 * axis
	k := math.TAU * hz
	a := way * k * k - b3.Body_GetAngularVelocity(t.body) * 2 * calm * k
	if n := shape.length(a); n > most do a *= most / n
	inertia := b3.Body_GetLocalRotationalInertia(t.body)
	b3.Body_ApplyTorque(t.body, shape.rotate(t.rot, inertia * shape.unturn(t.rot, a)), true)
}

// Pushes all of a thing alike, in newtons, for this tick. `push` does it at a place.
push_all :: proc(t: ^Thing, force: Vec3) {if t.moves && !t.ghost do b3.Body_ApplyForceToCenter(t.body, force, true)}

// Is there something under it to stand on, and which way is up from there? steep: how much of the way out has to point up, 0..1.
footing :: proc(t: ^Thing, steep: f32 = 0.55) -> (up: Vec3, ok: bool) {
	if !t.moves || t.ghost do return
	some: [8]b3.ContactData
	n := b3.Body_GetContactData(t.body, raw_data(&some), len(some))
	for &c in some[:n] {
		sign: f32 = b3.Shape_GetBody(c.shapeIdA) == t.body ? -1 : 1
		for &m in c.manifolds[:c.manifoldCount] do for p in m.points[:m.pointCount] do if p.separation < 0.01 {
			if out := m.normal * sign; out.y > max(steep, up.y) do up, ok = out, true
		}
	}
	return
}

// How well it slides, from now on: feet that walk hardly rub, somebody who lies there does.
slick :: proc(t: ^Thing, friction: f32) {
	if t.ghost do return
	some: [16]b3.ShapeId
	n := b3.Body_GetShapes(t.body, raw_data(&some), len(some))
	for s in some[:n] do if b3.Shape_GetFriction(s) != friction do b3.Shape_SetFriction(s, friction)
}

// The middle of its weight.
middle :: proc(t: ^Thing) -> Vec3 {return t.moves && !t.ghost ? b3.Body_GetWorldCenter(t.body) : t.at}

// How fast a place on it goes.
speed_at :: proc(t: ^Thing, at: Vec3) -> Vec3 {return speed(t) + shape.cross(spin(t), at - middle(t))}

// Where it is and how it goes, all of it and at once: for who is told so by another machine. Body_SetLinearVelocity means the middle of its weight.
set_motion :: proc(t: ^Thing, at: Vec3, rot: Quat, v, spin: Vec3) {
	t.at, t.rot = at, rot
	if t.ghost do return
	b3.Body_SetTransform(t.body, at, rot)
	if !t.moves do return
	b3.Body_SetLinearVelocity(t.body, v)
	b3.Body_SetAngularVelocity(t.body, spin)
	b3.Body_SetAwake(t.body, true)
}
