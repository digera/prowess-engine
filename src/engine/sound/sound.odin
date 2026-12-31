// What is struck rings. No sound is a file: each is worked out from what a thing is made of and how big it is, the same two things that say
// how it looks and what it weighs.
package sound

import "core:math"
import "core:sync"

RATE :: 48000
VOICES :: 64
PARTS :: 5

// One blow, as the world saw it.
Blow :: struct {
	pitch: f32, // Hz
	ring:  f32, // seconds
	loud:  f32, // 0..1
	hard:  f32, // 0..1: a hard blow has more of the high parts in it
	side:  f32, // -1 left, 1 right
}

Voice :: struct {
	on:         bool,
	level:      f32, // about how loud it still is
	re, im:     [PARTS]f32, // each part is a point that goes round, and in
	co, si:     [PARTS]f32,
	left, right: f32,
	click:      f32, // the knock itself, before it rings
}

Mixer :: struct {
	voices: [VOICES]Voice,
	// blows on their way from the game to the sound card, which asks from a thread of its own
	ring:   [256]Blow,
	put:    u32,
	got:    u32,
	volume: f32,
	noise:  u32,
}

// How a round lump and how a hollow shell ring, more or less: parts that are in no chord with each other.
@(private, rodata)
RATIO := [PARTS]f32{1, 1.504, 2.177, 2.941, 4.13}

strike :: proc "contextless" (m: ^Mixer, b: Blow) {
	put := sync.atomic_load_explicit(&m.put, .Relaxed)
	if put - sync.atomic_load_explicit(&m.got, .Acquire) >= len(m.ring) do return // nobody would tell them apart anyway
	m.ring[put % len(m.ring)] = b
	sync.atomic_store_explicit(&m.put, put + 1, .Release)
}

@(private)
start :: proc "contextless" (m: ^Mixer, b: Blow) {
	best := 0
	for &v, i in m.voices {
		if !v.on {
			best = i
			break
		}
		if v.level < m.voices[best].level do best = i
	}
	v := &m.voices[best]
	if v.on && v.level > b.loud do return
	v^ = {on = true, level = b.loud, click = b.loud * 0.5}
	v.left, v.right = math.sqrt(0.5 - 0.35 * b.side), math.sqrt(0.5 + 0.35 * b.side)
	for ratio, i in RATIO {
		hz := b.pitch * ratio
		if hz > RATE * 0.42 do continue
		// higher parts fade sooner
		fade := math.exp(-6.9 * (1 + 0.9 * f32(i)) / (max(b.ring, 0.01) * RATE))
		s, c := math.sincos(math.TAU * hz / RATE)
		v.co[i], v.si[i] = c * fade, s * fade
		v.im[i] = 0
		v.re[i] = b.loud * math.pow(0.35 + 0.5 * b.hard, f32(i)) * 0.5
	}
}

// Fills out with left and right, one after the other.
mix :: proc "contextless" (m: ^Mixer, out: []f32) {
	for {
		got := sync.atomic_load_explicit(&m.got, .Relaxed)
		if got == sync.atomic_load_explicit(&m.put, .Acquire) do break
		start(m, m.ring[got % len(m.ring)])
		sync.atomic_store_explicit(&m.got, got + 1, .Release)
	}
	for &x in out do x = 0
	n := len(out) / 2
	for &v in m.voices do if v.on {
		for i in 0 ..< n {
			sum: f32
			for k in 0 ..< PARTS {
				re := v.re[k] * v.co[k] - v.im[k] * v.si[k]
				v.im[k] = v.re[k] * v.si[k] + v.im[k] * v.co[k]
				v.re[k] = re
				sum += v.im[k]
			}
			if v.click > 1e-4 {
				m.noise = m.noise * 1664525 + 1013904223
				sum += v.click * (f32(m.noise >> 8) / f32(1 << 23) - 1)
				v.click *= 0.94
			}
			out[i * 2] += sum * v.left
			out[i * 2 + 1] += sum * v.right
		}
		v.level = 0
		for k in 0 ..< PARTS do v.level += abs(v.re[k]) + abs(v.im[k])
		if v.level < 2e-4 do v.on = false
	}
	volume := sync.atomic_load_explicit(&m.volume, .Relaxed)
	for &x in out {
		y := x * volume
		x = y / (1 + abs(y)) // many at once get dense, not broken
	}
}
