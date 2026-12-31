package play

import "prowess:sound"
import "prowess:world"

// The sound of a play, when somebody wants it: a file, or a play that asks how loud it is.
Listen :: struct {
	mixer:   sound.Mixer,
	samples: [dynamic]f32,
	loud:    f32, // the most there was in the last tick
}
listen: ^Listen

@(private)
hear :: proc(l: ^Listen, w: ^world.World) {
	if l == nil do return
	l.mixer.volume = 1
	sound.hear(&l.mixer, w)
	n := len(l.samples)
	resize(&l.samples, n + sound.RATE / world.TICK_HZ * 2)
	sound.mix(&l.mixer, l.samples[n:])
	l.loud = 0
	for x in l.samples[n:] do l.loud = max(l.loud, abs(x))
}
