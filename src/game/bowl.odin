package game

import "core:math"

import s "prowess:shape"
import "prowess:world"

// Silver balls in a deep bowl. Take hold of one and throw it at the others.

BOWL_R :: f32(1.5)
BOWL_WALL :: f32(0.09)
BOWL_UP :: BOWL_R + 0.12 // its middle over the floor
BALLS :: 120
BALLS_MOST :: 260
BALL_SMALL, BALL_BIG :: f32(0.10), f32(0.25)
GONE :: f32(9) // so far out, a ball comes back from above

bowl := world.Scene {
	name  = "bowl",
	about = "silver balls in a deep bowl, to grab and to throw",
	begin = bowl_begin,
	tick  = bowl_tick,
	draw  = bowl_draw,
}

@(private = "file")
ball: s.Shape
@(private = "file")
missing: int // so many are still to come

@(private = "file")
bowl_begin :: proc(w: ^world.World) {
	_ = world.put(w, {name = "floor", shape = s.paint(s.box({30, 0.5, 30}), s.STONE), at = {0, -0.5, 0}})
	// one shell on a foot that flows into it, and a rim of gold
	body := s.melt(0.12, s.bowl(BOWL_R, 0, BOWL_WALL), s.move(s.cylinder(0.62, 0.07, 0.03), {0, -BOWL_R - 0.05, 0}))
	rim := s.torus(BOWL_R, BOWL_WALL * 0.56)
	_ = world.put(w, {name = "bowl", shape = s.join(s.paint(body, s.GLAZE), s.paint(rim, s.GOLD)), at = {0, BOWL_UP, 0}})
	ball = s.paint(s.sphere(1), s.SILVER)
	missing = BALLS - 1
	pour(w, 0.9) // the first one now: the GPU learns its shape while the scene begins, and not in the middle of it
	w.view = {at = {0, 1.18, 0}, yaw = 0.62, pitch = 0.70, far = 5.2, fov = 0.68}
}

// One more ball, this far over the rim.
@(private = "file")
pour :: proc(w: ^world.World, up: f32) {
	// many small ones and a few big ones
	k := world.chance(w)
	size := BALL_SMALL + (BALL_BIG - BALL_SMALL) * k * k
	_ = world.put(w, {name = "ball", shape = ball, size = size, moves = true, at = above(w, up)})
}

@(private = "file")
above :: proc(w: ^world.World, up: f32) -> world.Vec3 {
	r := BOWL_R * 0.45 * math.sqrt(world.chance(w))
	x, z := world.chance(w, -1, 1), world.chance(w, -1, 1)
	l := max(math.sqrt(x * x + z * z), 0.01)
	return {r * x / l, BOWL_UP + up, r * z / l}
}

@(private = "file")
bowl_tick :: proc(w: ^world.World) {
	world.orbit(w, near = 2.4, far = 14)
	if world.pressed(w, .Reset) {
		for &t in w.things do if t.on && t.name == "ball" do world.take(w, t.id)
		missing = BALLS
	}
	if missing > 0 && w.tick % 4 == 0 {
		pour(w, 0.9)
		missing -= 1
	}
	balls, inside := 0, 0
	for &t in w.things do if t.on && t.name == "ball" {
		balls += 1
		d := t.at - {0, BOWL_UP, 0}
		if s.length(d) < BOWL_R + 0.2 do inside += 1
		if s.length(d) > GONE || t.at.y < -1 do world.move_to(&t, above(w, 1.5))
	}
	if world.down(w, .More) && w.tick % 6 == 0 && balls < BALLS_MOST do pour(w, 1.2)
	world.probe(w, "balls", f32(balls))
	world.probe(w, "inside", f32(inside))
}

@(private = "file")
bowl_draw :: proc(w: ^world.World) {
	if fade := 1 - clamp(f32(w.tick) / world.TICK_HZ - 9, 0, 1); fade > 0 {
		world.say(w, {0, -0.90}, 0.034, "drag to throw     right drag to look     wheel for near and far     Space for more     R again", color = {1, 1, 1, 0.75 * fade}, mid = true)
	}
}
