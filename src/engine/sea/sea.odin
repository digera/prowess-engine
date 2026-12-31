// The sea. One table of waves, and everybody reads it: the shader that draws the water (render/shaders/sea.wgsl) and `height`, which carries
// what floats. So a thing always rides the wave that is seen under it.
//
// That rule, and most of what makes the water look like water, is learned from Pirate Ocean by Andrew DiZenzo (MIT, see THIRD_PARTY.md).
// There a wave moves drops of water round in circles, which suits a mesh. Here the picture is made of lines of sight, and what a line asks is
// how high the water stands at a place. So these waves are written as that, with crests that are narrower than the troughs, and the answer is
// exact on both sides, without a search.
package sea

import "core:math"

Vec2 :: [2]f32
Vec3 :: [3]f32

WAVES :: 18
G :: 9.81

// The same four numbers go to the GPU.
Wave :: struct {
	run:    Vec2, // the way it goes, times radians a metre
	high:   f32, // metres, from its middle to its crest, about
	phase:  f32, // of now
}

Sea :: struct {
	on:      bool,
	level:   f32, // y of the water when it is calm
	density: f32, // kg/m3
	waves:   [WAVES]Wave, // from the longest to the shortest
}

// longest: metres from crest to crest of the biggest. rough: 1 is a fresh breeze. way: where the wind blows to, in degrees.
make_sea :: proc "contextless" (level, longest, rough, way: f32) -> (s: Sea) {
	s = {on = true, level = level, density = 1025}
	dice := u32(7)
	chance :: proc "contextless" (dice: ^u32) -> f32 {
		dice^ = u32(u64(dice^) * 16807 % 2147483647)
		return f32(dice^) / 2147483647
	}
	long := longest
	for &w in s.waves {
		// their ways differ widely: so crests are short, meet, and leave gaps, and never lie in rows
		a := math.to_radians(way + 150 * (chance(&dice) - 0.5))
		k := math.TAU / long
		w = {{math.cos(a), math.sin(a)} * k, long * 0.0085 * rough * (0.6 + 0.8 * chance(&dice)), 0}
		long *= 0.80
	}
	at(&s, 0)
	return
}

// Lets it be so many seconds. In deep water long waves run faster than short ones.
at :: proc "contextless" (s: ^Sea, t: f64) {
	for &w in s.waves {
		k := math.sqrt(f64(w.run.x) * f64(w.run.x) + f64(w.run.y) * f64(w.run.y))
		w.phase = f32(math.mod(math.sqrt(G * k) * t, math.TAU))
	}
}

// How high the water stands there.
height :: proc "contextless" (s: ^Sea, x, z: f32) -> f32 {
	y := s.level
	for w in s.waves {
		c := 0.5 + 0.5 * math.sin(w.run.x * x + w.run.y * z - w.phase)
		y += 2 * w.high * (c * c - 0.375)
	}
	return y
}

// How high it stands, and how fast the water there moves: up and down with the surface, forth on the crest and back in the trough.
flow :: proc "contextless" (s: ^Sea, x, z: f32) -> (y: f32, v: Vec3) {
	y = s.level
	for w in s.waves {
		sn, cs := math.sincos(w.run.x * x + w.run.y * z - w.phase)
		c := 0.5 + 0.5 * sn
		y += 2 * w.high * (c * c - 0.375)
		k := math.sqrt(w.run.x * w.run.x + w.run.y * w.run.y)
		speed := math.sqrt(G * k)
		v.y -= 2 * w.high * c * cs * speed
		v.xz += w.run / k * (w.high * speed * sn)
	}
	return
}
