#+build !js
package world

import "core:testing"

import "prowess:sea"
import "prowess:shape"

@(private = "file")
run :: proc(w: ^World, seconds: f32) {
	for _ in 0 ..< int(seconds * TICK_HZ) do step(w)
}

@(test)
things_rest_on_what_is_seen :: proc(t: ^testing.T) {
	w: World
	begin(&w)
	defer end(&w)
	// one floor is a hull, and the other a mesh, since it has a hole in it
	_ = put(&w, {name = "floor", shape = shape.box({5, 0.5, 5}), at = {0, -0.5, 0}})
	_ = put(&w, {name = "holed", shape = shape.cut(shape.box({5, 0.5, 5}), shape.move(shape.cylinder(0.5, 2), {4, 0, 4})), at = {20, -0.5, 0}})
	for x in ([2]f32{0, 20}) {
		ball := put(&w, {name = "ball", shape = shape.paint(shape.sphere(0.1), shape.SILVER), at = {x, 0.3, 0}, moves = true})
		box := put(&w, {name = "box", shape = shape.paint(shape.box(0.1), shape.WOOD), at = {x + 1, 0.3, 0}, moves = true})
		run(&w, 4)
		for id in ([2]Id{ball, box}) {
			gap := get(&w, id).at.y - 0.1
			testing.expectf(t, abs(gap) < 0.0025, "%s at %.0f rests %.2f mm off the floor", get(&w, id).name, x, gap * 1000)
		}
	}
}

@(test)
nothing_falls_through_a_bowl :: proc(t: ^testing.T) {
	w: World
	begin(&w)
	defer end(&w)
	_ = put(&w, {name = "bowl", shape = shape.bowl(1.5, 0, 0.09), at = {0, 2, 0}})
	balls: [24]Id
	for &b, i in balls do b = put(&w, {name = "ball", shape = shape.paint(shape.sphere(1), shape.GOLD), size = 0.05 + 0.02 * f32(i % 12), at = {chance(&w, -0.5, 0.5), 2.2 + 0.4 * f32(i), chance(&w, -0.5, 0.5)}, speed = {0, -8, 0}, moves = true})
	for _ in 0 ..< 6 * TICK_HZ {
		step(&w)
		for b in balls { // over the rim is fair, through the wall is not
			o := get(&w, b)
			was, now := o.was - {0, 2, 0}, o.at - {0, 2, 0}
			through := was.y < -0.1 && shape.length(was) < 1.5 && shape.length(now) > 1.5
			testing.expectf(t, !through, "one of size %.2f went through it at %v", o.size, o.at)
		}
	}
}

// Archimedes: in still water a thing lies as deep as it is dense.
@(test)
what_floats_follows_from_what_it_is_made_of :: proc(t: ^testing.T) {
	w: World
	begin(&w)
	defer end(&w)
	w.sea = sea.make_sea(0, 10, 0, 0)
	light := shape.material({name = "light", density = 1025 * 0.25})
	half := shape.material({name = "half", density = 1025 * 0.5})
	a := put(&w, {name = "light", shape = shape.paint(shape.box({0.4, 0.2, 0.4}), light), at = {0, 0.2, 0}, moves = true})
	b := put(&w, {name = "half", shape = shape.paint(shape.sphere(0.3), half), at = {3, 0.2, 0}, moves = true})
	c := put(&w, {name = "silver", shape = shape.paint(shape.sphere(0.1), shape.SILVER), at = {6, 0.2, 0}, moves = true})
	run(&w, 12)
	testing.expectf(t, abs(get(&w, a).wet - 0.25) < 0.02, "a quarter should be under, %.3f is", get(&w, a).wet)
	testing.expectf(t, abs(get(&w, a).at.y - 0.1) < 0.02, "it should stand 0.1 over the water, it stands %.3f", get(&w, a).at.y)
	testing.expectf(t, abs(get(&w, b).wet - 0.5) < 0.02, "half should be under, %.3f is", get(&w, b).wet)
	testing.expectf(t, get(&w, c).at.y < -5, "silver should sink, it is at %.2f", get(&w, c).at.y)
}

@(test)
the_same_twice :: proc(t: ^testing.T) {
	once :: proc() -> u64 {
		w: World
		begin(&w, 5)
		defer end(&w)
		w.sea = sea.make_sea(0, 9, 1, 30)
		for i in 0 ..< 20 do _ = put(&w, {name = "box", shape = shape.paint(shape.box({0.2, 0.1, 0.15}, 0.02), shape.WOOD), at = {chance(&w), 0.3 * f32(i), chance(&w)}, moves = true})
		for _ in 0 ..< 600 do step(&w)
		return fingerprint(&w)
	}
	testing.expect_value(t, once(), once())
}

@(test)
a_thing_that_is_gone_is_gone :: proc(t: ^testing.T) {
	w: World
	begin(&w)
	defer end(&w)
	a := put(&w, {name = "a", shape = shape.sphere(0.1), moves = true})
	take(&w, a)
	b := put(&w, {name = "b", shape = shape.sphere(0.1), moves = true})
	testing.expect(t, get(&w, a) == nil, "the place is taken by another, and still the old one is found")
	testing.expect(t, get(&w, b) != nil && get(&w, b).name == "b")
	take(&w, a)
	testing.expect(t, get(&w, b) != nil, "taking what is gone took another")
}

// The tick is 8 ms long, and ears hear a tenth of that: a hit says when it was.
@(test)
a_hit_knows_its_time :: proc(t: ^testing.T) {
	for gap in ([?]f32{0.1006, 0.1040, 0.1075}) { // seconds until they meet
		w: World
		begin(&w)
		defer end(&w)
		ball := shape.paint(shape.sphere(0.1), shape.SILVER)
		_ = put(&w, {name = "a", shape = ball, moves = true, at = {-0.1 - 1.5 * gap, 60, 0}, speed = {1.5, 0, 0}})
		_ = put(&w, {name = "b", shape = ball, moves = true, at = {0.1 + 1.5 * gap, 60, 0}, speed = {-1.5, 0, 0}})
		for len(w.hits) == 0 && w.tick < 60 do step(&w)
		if !testing.expect(t, len(w.hits) == 1) do return
		at := f32(w.tick - 1) * DT + w.hits[0].late
		testing.expectf(t, abs(at - gap) < 2e-4, "they met at %.5f s, and it says %.5f", gap, at)
	}
}
