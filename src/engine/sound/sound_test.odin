package sound

import "core:testing"

@(test)
it_rings_and_then_it_is_silent :: proc(t: ^testing.T) {
	m := new(Mixer)
	defer free(m)
	m.volume = 1
	for i in 0 ..< 40 do strike(m, {pitch = 200 + 40 * f32(i), ring = 0.5, loud = 0.8, hard = 1})
	out := make([]f32, RATE * 2)
	defer delete(out)
	mix(m, out)
	most: f32
	for x in out do most = max(most, abs(x))
	testing.expectf(t, most > 0.2 && most < 1, "the loudest is %.3f", most)
	mix(m, out)
	for x in out[RATE:] do testing.expect(t, abs(x) < 0.001)
}
