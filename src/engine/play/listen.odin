package play

import "prowess:sound"
import "prowess:world"

// The sound of a play, when somebody wants it.
Listen :: struct {
	mixer:   sound.Mixer,
	samples: [dynamic]f32,
}
listen: ^Listen

@(private)
hear :: proc(w: ^world.World) {
	if listen == nil do return
	listen.mixer.volume = 1
	sound.hear(&listen.mixer, w)
	n := len(listen.samples)
	resize(&listen.samples, n + sound.RATE / world.TICK_HZ * 2)
	sound.mix(&listen.mixer, listen.samples[n:])
}
