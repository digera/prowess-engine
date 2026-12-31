package main

import "core:sync"

import "prowess:sound"

LOUDNESS :: f32(0.8)

mixer: ^sound.Mixer
hearing: bool // before the first press a page may not make a sound, and what nobody hears is not kept for later
wave: [2048][2]f32

@(export)
hear :: proc "c" (on: b32) {hearing = bool(on)}

mute :: proc "contextless" () {sync.atomic_store_explicit(&mixer.volume, mixer.volume > 0 ? 0 : LOUDNESS, .Relaxed)}

// The next so many samples, at most len(wave), left and right one after the other.
@(export)
mix :: proc "c" (count: i32) -> rawptr {
	context = ctx
	n := clamp(int(count), 0, len(wave))
	sound.mix(mixer, ([^]f32)(&wave)[:n * 2])
	return &wave
}
