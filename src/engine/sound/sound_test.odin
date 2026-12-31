#+build !js
package sound

import "core:math"
import "core:testing"

import "prowess:shape"
import "prowess:world"

// A silver ball of 20 cm.
@(private = "file")
BALL :: Voice{kind = .Round, hz = 6600, fade = 1, radius = 0.1, knocks = true}

@(private = "file")
listen :: proc(seconds: f32, blows: ..Blow) -> []f32 {
	m := new(Mixer)
	defer free(m)
	m.volume = 1
	m.level = 1
	for b in blows do strike(m, b)
	out := make([]f32, int(RATE * seconds) * 2)
	mix(m, out)
	return out
}

// How much of a tone is in it, from one moment to another.
@(private = "file")
tone :: proc(out: []f32, hz, from, to: f32) -> f32 {
	a, b := int(from * RATE), int(to * RATE)
	re, im: f32
	for i in a ..< b {
		s, c := math.sincos(math.TAU * hz * f32(i - a) / RATE)
		fade := 0.5 - 0.5 * math.cos(math.TAU * f32(i - a) / f32(b - a))
		re, im = re + out[i * 2] * c * fade, im + out[i * 2] * s * fade
	}
	return math.sqrt(re * re + im * im) / f32(b - a)
}

// However many there are, it is never broken, and in the end there is silence.
@(test)
many_at_once_are_not_broken :: proc(t: ^testing.T) {
	m := new(Mixer)
	defer free(m)
	m.volume, m.walls = 1, 1
	for i in 0 ..< 300 do strike(m, {who = u64(i), voice = BALL, push = 5, touch = 3e-4, face = 1, near = 1, send = 0.5, hour = f64(i) * 1e-4})
	out := make([]f32, RATE * 6)
	defer delete(out)
	mix(m, out)
	most: f32
	for x in out do most = max(most, abs(x))
	testing.expectf(t, most > 0.5 && most <= CEILING + 1e-4, "the loudest is %.4f", most)
	for x in out[RATE * 5:] do if abs(x) > 1e-4 {
		testing.expectf(t, false, "it is still not silent: %f", x)
		break
	}
	for b in m.bells do testing.expect(t, !b.on || b.level < 1e-3)
}

// It rings where an elastic sphere does, and between those tones there is nothing.
@(test)
a_ball_has_the_tones_of_a_ball :: proc(t: ^testing.T) {
	out := listen(0.5, Blow{voice = BALL, push = 1, touch = 1e-4, face = 0.9, turn = 0.4, near = 1})
	defer delete(out)
	between := tone(out, 7600, 0.05, 0.3)
	for r in RATIO[.Round][:3] {
		is := max(tone(out, 6600 * r * 0.999, 0.05, 0.3), tone(out, 6600 * r * 1.001, 0.05, 0.3))
		testing.expectf(t, is > 20 * between, "%.0f Hz: %.2e, and beside it %.2e", 6600 * r, is, between)
	}
}

// A hard blow is not a soft one that is louder.
@(test)
harder_is_brighter :: proc(t: ^testing.T) {
	was := max(f32)
	for touch in ([?]f32{1.5e-4, 3e-4, 6e-4}) {
		out := listen(0.1, Blow{voice = BALL, push = 1, touch = touch, face = 1, near = 1})
		defer delete(out)
		knock: f32
		for x in out do knock = max(knock, abs(x))
		bright := tone(out, 6600, 0.02, 0.09) / knock
		testing.expectf(t, bright < was / 2, "%.2f ms: %.2e, and before %.2e", touch * 1000, bright, was)
		was = bright
	}
}

// Two blows of one lump of ticks are as far apart as they were in the game, and not on the same sample.
@(test)
blows_keep_their_time :: proc(t: ^testing.T) {
	one := Blow{who = 1, voice = BALL, push = 1, touch = 2e-4, face = 1, near = 1, held = 2000}
	two := one
	two.who, two.hour = 2, 0.0137
	out := listen(0.1, one, two)
	defer delete(out)
	first, second := -1, -1
	for i in 0 ..< len(out) / 2 do if abs(out[i * 2]) > 0.02 {
		if first < 0 do first = i
		else if second < 0 && i > first + 400 do second = i
	}
	testing.expectf(t, abs(f32(second - first) - 0.0137 * RATE) <= 1.5, "%d and %d", first, second)
}

// All of it from the world: a big ball is deeper than a small one, and one that others lean on is silent sooner.
@(test)
the_world_says_how_it_sounds :: proc(t: ^testing.T) {
	w := new(world.World)
	defer free(w)
	world.begin(w)
	defer world.end(w)
	ball := shape.paint(shape.sphere(1), shape.SILVER)
	_ = world.put(w, {name = "small", shape = ball, size = 0.1, moves = true, at = {-0.12, 5, 0}, speed = {3, 0, 0}})
	_ = world.put(w, {name = "big", shape = ball, size = 0.2, moves = true, at = {0.22, 5, 0}})
	m := new(Mixer)
	defer free(m)
	for _ in 0 ..< 10 {
		world.step(w)
		hear(m, w)
	}
	testing.expect(t, m.put >= 2, "nobody heard that they met")
	small, big := m.ring[0], m.ring[1]
	if small.voice.radius > big.voice.radius do small, big = big, small
	testing.expectf(t, abs(small.voice.hz / big.voice.hz - 2) < 0.01, "%.0f and %.0f Hz", small.voice.hz, big.voice.hz)
	testing.expect(t, abs(small.voice.hz - 6600) < 100)
	testing.expectf(t, small.push > 7 * big.push, "it is thrown back by %.2f, the heavy one by %.2f", small.push, big.push)
	testing.expectf(t, small.touch > 1e-4 && small.touch < 1e-3, "they touch for %.5f s", small.touch)
	testing.expect(t, small.held == 0)
}
