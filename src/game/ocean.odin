package game

import "core:math"

import "prowess:sea"
import s "prowess:shape"
import "prowess:world"

// A small ship on a big sea, and things that float with it, or do not. Which ones do is nowhere written down: wood is lighter than water and
// silver is not. The idea, and how the water is painted, come from Pirate Ocean by Andrew DiZenzo.

ocean := world.Scene {
	name  = "ocean",
	about = "a ship to steer and things to throw into the sea; what floats follows from what it is made of",
	begin = ocean_begin,
	tick  = ocean_tick,
	draw  = ocean_draw,
}

SAIL_PUSH :: f32(1.1) // m/s2 with the sails full
RUDDER :: f32(0.55) // the same, sideways at the stern

@(private = "file")
Cargo :: struct {
	name:  string,
	shape: s.Shape,
	size:  f32,
}
@(private = "file")
cargo: [5]Cargo
@(private = "file")
ship_id: world.Id
@(private = "file")
ship_shape: s.Shape
@(private = "file")
next: int
@(private = "file")
tar, cloth, red, iron, gilt, painted: s.Material_Id

@(private = "file")
materials :: proc() {
	if painted != 0 do return
	tar = s.material({name = "tarred oak", color = {0.105, 0.050, 0.024}, other = {0.060, 0.028, 0.014}, pattern = .Rings, scale = 0.05, rough = 0.42, density = 330, bounce = 0.15, friction = 0.6, roll = 0.02, pitch = 150, ring = 0.12})
	cloth = s.material({name = "cloth", color = {0.80, 0.74, 0.62}, rough = 0.95, density = 40, bounce = 0.1, friction = 0.7, roll = 0.02, pitch = 90, ring = 0.03})
	red = s.material({name = "red paint", color = {0.52, 0.035, 0.022}, rough = 0.3, density = 420, bounce = 0.4, friction = 0.4, roll = 0.02, pitch = 190, ring = 0.2})
	iron = s.material({name = "iron", color = {0.10, 0.10, 0.11}, rough = 0.5, density = 7800, bounce = 0.2, friction = 0.5, roll = 0.01, pitch = 300, ring = 0.8})
	gilt = s.material({name = "gilt", color = {1.0, 0.71, 0.29}, metal = 1, rough = 0.2, density = 700, bounce = 0.2, friction = 0.4, roll = 0.01, pitch = 200, ring = 0.2})
	painted = s.material({name = "white paint", color = {0.80, 0.80, 0.76}, rough = 0.25, density = 420, bounce = 0.4, friction = 0.4, roll = 0.02, pitch = 190, ring = 0.2})
}

// Bow toward +x. Every part is convex, so all of it can be thrown about.
@(private = "file")
ship :: proc() -> s.Shape {
	// where two big balls overlap is a leaf, and a box takes the top and the bottom off it: a hull
	leaf := s.common(s.move(s.sphere(2.81), {0, 0, 2.25}), s.move(s.sphere(2.81), {0, 0, -2.25}), s.box({1.75, 0.42, 0.8}))
	hull := s.move(s.paint(leaf, tar), {0, 0.02, 0})
	// what keeps her upright is iron, low down. Leave it out and she lies on her side
	keel := s.paint(s.move(s.box({0.95, 0.075, 0.05}, 0.02), {-0.05, -0.45, 0}), iron)
	deck := s.paint(s.move(s.box({0.36, 0.17, 0.30}, 0.03), {-1.08, 0.56, 0}), tar)
	trim := s.paint(s.join(s.move(s.box({0.40, 0.025, 0.34}, 0.012), {-1.08, 0.74, 0}), s.move(s.box({0.03, 0.05, 0.31}, 0.01), {-1.46, 0.60, 0})), gilt)
	rails := s.paint(s.join(s.move(s.box({0.62, 0.05, 0.022}, 0.01), {-0.05, 0.48, 0.47}), s.move(s.box({0.62, 0.05, 0.022}, 0.01), {-0.05, 0.48, -0.47})), red)
	body := s.join(hull, keel, deck, trim, rails)

	mast :: proc(x, tall: f32) -> s.Shape {return s.capsule({x, 0.3, 0}, {x, tall, 0}, 0.028)}
	yard :: proc(x, y, half: f32) -> s.Shape {return s.capsule({x, y, -half}, {x, y, half}, 0.018)}
	masts := s.paint(s.join(mast(0.72, 1.95), mast(-0.08, 2.35), mast(-0.98, 1.85), s.capsule({1.35, 0.36, 0}, {2.10, 0.66, 0}, 0.024)), s.WOOD)
	yards := s.paint(s.join(yard(0.76, 1.62, 0.52), yard(-0.04, 1.98, 0.62), yard(-0.04, 1.30, 0.72), yard(-0.94, 1.58, 0.42), yard(0.76, 1.08, 0.60)), s.WOOD)
	// a sail is a thin slice of a big ball: full of wind
	sail :: proc(x, y, high, wide: f32) -> s.Shape {
		full := s.common(s.move(s.sphere(1.6), {-1.45, 0, 0}), s.box({0.4, high, wide}, 0.02), s.move(s.box({0.09, 2, 2}), {0.14, 0, 0}))
		return s.move(full, {x - 0.03, y, 0})
	}
	sails := s.paint(s.join(sail(0.76, 1.35, 0.25, 0.50), sail(-0.04, 1.64, 0.31, 0.60), sail(-0.94, 1.34, 0.22, 0.40), sail(-0.04, 1.02, 0.25, 0.66)), cloth)
	flag := s.paint(s.move(s.box({0.13, 0.07, 0.008}), {-0.24, 2.27, 0}), red)
	return s.join(body, masts, yards, sails, flag)
}

@(private = "file")
ocean_begin :: proc(w: ^world.World) {
	materials()
	w.sky = .Day
	w.sea = sea.make_sea(level = 0, longest = 17, rough = 1, way = 20)
	w.lowest = -1.5
	_ = world.put(w, {name = "bottom", shape = s.paint(s.box({200, 0.5, 200}), s.STONE), at = {0, -14, 0}})
	ship_shape = ship()
	ship_id = world.put(w, {name = "ship", shape = ship_shape, at = {0, 0.4, 0}, moves = true, drag = 0.22})
	hoops := s.paint(s.join(s.move(s.torus(0.222, 0.010), {0, 0.18, 0}), s.move(s.torus(0.222, 0.010), {0, -0.18, 0})), iron)
	buoy := s.join(
		s.paint(s.sphere(0.30), red),
		s.paint(s.cylinder(0.315, 0.05, 0.02), painted),
		s.paint(s.capsule({0, 0.2, 0}, {0, 0.72, 0}, 0.025), painted),
		s.paint(s.move(s.sphere(0.075), {0, 0.78, 0}), s.LAMP),
		s.paint(s.move(s.cylinder(0.09, 0.035, 0.01), {0, -0.33, 0}), iron),
	)
	cargo = {
		{"barrel", s.join(s.paint(s.cylinder(0.22, 0.32, 0.03), s.WOOD), hoops), 1},
		{"ball", s.paint(s.sphere(1), s.SILVER), 0.17},
		{"crate", s.paint(s.box({0.24, 0.24, 0.24}, 0.025), s.WOOD), 1},
		{"buoy", buoy, 1},
		{"ring", s.join(s.paint(s.torus(0.26, 0.085), painted), s.paint(s.move(s.box({0.05, 0.095, 0.095}, 0.03), {0.26, 0, 0}), red), s.paint(s.move(s.box({0.05, 0.095, 0.095}, 0.03), {-0.26, 0, 0}), red)), 1},
	}
	for c, i in cargo { // one of each now, so that the GPU knows them
		a := f32(i) * 1.1 + 0.5
		_ = world.put(w, {name = c.name, shape = c.shape, size = c.size, moves = true, at = {2.6 * math.cos(a), 0.9, 2.6 * math.sin(a)}})
	}
	next = 0
	w.view = {at = {0, 0.7, 0}, yaw = -0.45, pitch = 0.21, far = 6.4, fov = 0.80}
}

@(private = "file")
ocean_tick :: proc(w: ^world.World) {
	world.orbit(w, near = 3, far = 40, low = 0.07)
	if world.pressed(w, .Reset) {
		for &t in w.things do if t.on && t.moves do world.take(w, t.id)
		ship_id = world.put(w, {name = "ship", shape = ship_shape, at = {0, 0.4, 0}, moves = true, drag = 0.22})
	}
	if world.pressed(w, .More) {
		c := cargo[next % len(cargo)]
		next += 1
		_ = world.put(w, {name = c.name, shape = c.shape, size = c.size, moves = true, at = w.view.at + {world.chance(w, -1, 1), 3.4, world.chance(w, -1, 1)}, spin = {world.chance(w, -2, 2), 0, world.chance(w, -2, 2)}})
	}
	ship := world.get(w, ship_id)
	if ship == nil do return
	// The sails push where they are and the rudder where it is. That she leans and swings is left to the water.
	bow := s.rotate(ship.rot, {1, 0, 0})
	beam := s.rotate(ship.rot, {0, 0, 1})
	m := world.mass(ship) * min(ship.wet * 3, 1)
	sail := (world.down(w, .Forth) ? f32(1) : 0.35) - (world.down(w, .Back) ? f32(0.6) : 0)
	helm := (world.down(w, .Right) ? f32(1) : 0) - (world.down(w, .Left) ? f32(1) : 0)
	world.push(ship, bow * m * SAIL_PUSH * sail, ship.at + s.rotate(ship.rot, {0, 0.2, 0}))
	way := clamp(s.dot(world.speed(ship), bow), 0.3, 1.5)
	world.push(ship, -beam * m * RUDDER * helm * way, ship.at + s.rotate(ship.rot, {-1.3, 0, 0}))
	// what goes along the keel slips through the water, what goes across it does not
	across := s.dot(world.speed(ship), beam)
	world.push(ship, -beam * m * across * 1.2, ship.at)
	if w.hand.holds != ship_id do w.view.at += ({ship.at.x, 0.7 + 0.3 * ship.at.y, ship.at.z} - w.view.at) * 0.03
	world.probe(w, "upright", s.rotate(ship.rot, {0, 1, 0}).y)
	world.probe(w, "way", s.dot(world.speed(ship), bow))
}

@(private = "file")
ocean_draw :: proc(w: ^world.World) {
	if fade := 1 - clamp(f32(w.tick) / world.TICK_HZ - 11, 0, 1); fade > 0 {
		world.say(w, {0, -0.90}, 0.034, "W A S D to sail     drag to throw     right drag to look     Space for cargo     R again", color = {1, 1, 1, 0.85 * fade}, mid = true)
	}
}
