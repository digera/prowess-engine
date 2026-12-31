package sound

import "core:math"

// The walls around. A sound without any is one that is made by a machine, however good it is: ears know no such place. Eight delays, each as
// long as a way through the room and back, and what comes out of them all goes back into all of them, so that after a moment nobody can count
// the echoes any more (Jot, 1991).

WAYS :: 8
AGAIN :: f32(0.75) // seconds until the room is 60 dB down
SOFT :: f32(0.42) // what the walls swallow of the high tones, 0..1
WET :: f32(0.22)

// Samples, and all of them primes: else some echoes fall onto each other, and that is a tone.
@(private, rodata)
WAY := [WAYS]int{797, 953, 1103, 1277, 1433, 1601, 1789, 1997}
// Two that smear a blow before it gets there
@(private, rodata)
SMEAR := [2]int{113, 337}

@(private)
Room :: struct {
	way:    [WAYS][2048]f32,
	smear:  [2][512]f32,
	low:    [WAYS]f32,
	deep:   f32,
	at:     int,
}

@(private)
walls :: proc "contextless" (r: ^Room, send: ^[CHUNK]f32, out: ^[CHUNK][2]f32, much: f32) {
	keep: [WAYS]f32
	for n, i in WAY do keep[i] = math.pow(10, -3 * f32(n) / (AGAIN * RATE)) * 0.35355339 // over the root of eight: see below
	for i in 0 ..< CHUNK {
		x := send[i] + TINY
		// what is very deep stays out of it, or it booms
		r.deep += (x - r.deep) * 0.02
		x -= r.deep
		for n, k in SMEAR {
			was := r.smear[k][(r.at - n) & 511]
			new := x + 0.6 * was
			r.smear[k][r.at & 511] = new
			x = was - 0.6 * new
		}
		v: [WAYS]f32
		for n, k in WAY {
			r.low[k] += (r.way[k][(r.at - n) & 2047] - r.low[k]) * (1 - SOFT)
			v[k] = r.low[k]
		}
		out[i] += {v[0] - v[2] + v[4] - v[6], v[1] - v[3] + v[5] - v[7]} * WET * much
		for &a, k in v do a *= keep[k]
		// every one with every other, and nothing gets lost (Hadamard)
		for half := 1; half < WAYS; half *= 2 {
			for a in 0 ..< WAYS do if a & half == 0 do v[a], v[a + half] = v[a] + v[a + half], v[a] - v[a + half]
		}
		for k in 0 ..< WAYS do r.way[k][r.at & 2047] = v[k] + (k & 1 == 0 ? x : -x)
		r.at += 1
	}
}
