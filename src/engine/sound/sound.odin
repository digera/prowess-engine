// What is struck rings. No sound is a file: each is worked out from what a thing is made of, how big it is and how it was struck, the same
// things that say how it looks, what it weighs and where it flies.
//
// How a sound is made here, from the blow to the ear:
//
//   hits.odin    what the world says about a blow: how fast, how heavy, for how long the two touched, where, and who else leans on them
//   bell.odin    a thing that rings, as a row of springs. The blow pushes them for as long as it lasts, and then they swing out
//   room.odin    the walls around: what comes back from them
//   sound.odin   the hour and the queue between the game and the sound card, the sum of it all, and the limit (this file)
//
// Nothing is thrown dice for. Two blows sound different because they are different, and the same play sounds the same twice.
package sound

import "core:math"
import "core:sync"

RATE :: 48000
CHUNK :: 64 // so many samples are made at a time, 1.3 ms
LAG :: 0.012 // seconds that a blow waits: pictures and the sound card come in lumps, and this is what evens them out. Sound needs as long for 4 m
CEILING :: f32(0.89) // the loudest there is, 1 dB under what a file can hold
LET_GO :: f32(0.12) // seconds until the limit has forgotten something loud

Mixer :: struct {
	volume: f32, // 0..1, set from outside
	walls:  f32, // 0 in the open, 1 in a room, set from outside
	heard:  u32, // blows that got a sound so far
	// blows on their way from the game to the sound card, which asks from a thread of its own
	ring:   [512]Blow,
	put:    u32,
	got:    u32,
	// from here on it is the sound card's alone
	now:    int, // samples made
	zero:   f64, // the sample at which the game's clock was at 0
	bells:  [BELLS]Bell,
	pushes: [PUSHES]Push,
	room:   Room,
	dry:    [CHUNK + EARS][2]f32, // a little longer: the far ear hears it later
	next:   [CHUNK][2]f32, // made, but not let through before the one after it is known
	out:    [CHUNK][2]f32,
	left:   int, // of out, still to be given away
	need:   f32, // what next has to be multiplied with, to stay under the ceiling
	gain:   f32, // and what is multiplied with now
	level:  f32, // the volume, as it glides
}

strike :: proc "contextless" (m: ^Mixer, b: Blow) {
	put := sync.atomic_load_explicit(&m.put, .Relaxed)
	if put - sync.atomic_load_explicit(&m.got, .Acquire) >= len(m.ring) do return // nobody would tell them apart anyway
	m.ring[put % len(m.ring)] = b
	sync.atomic_store_explicit(&m.put, put + 1, .Release)
}

// Fills out with left and right, one after the other.
mix :: proc "contextless" (m: ^Mixer, out: []f32) {
	for i in 0 ..< len(out) / 2 {
		if m.left == 0 {
			chunk(m)
			m.left = CHUNK
		}
		s := m.out[CHUNK - m.left]
		out[i * 2], out[i * 2 + 1] = s.x, s.y
		m.left -= 1
	}
}

@(private)
chunk :: proc "contextless" (m: ^Mixer) {
	if m.now == 0 do m.need, m.gain = 1, 1
	for {
		got := sync.atomic_load_explicit(&m.got, .Relaxed)
		if got == sync.atomic_load_explicit(&m.put, .Acquire) do break
		b := m.ring[got % len(m.ring)]
		sync.atomic_store_explicit(&m.got, got + 1, .Release)
		begin(m, b, wait(m, b.hour))
	}
	made: [CHUNK][2]f32
	copy(m.dry[:EARS], m.dry[CHUNK:])
	for &d in m.dry[EARS:] do d = 0
	send: [CHUNK]f32
	for &b, i in m.bells do if b.on do swing(m, &b, i, &send)
	for i in 0 ..< CHUNK do made[i] = m.dry[i]
	walls(&m.room, &send, &made, sync.atomic_load_explicit(&m.walls, .Relaxed))
	limit(m, &made)
	m.now += CHUNK
}

// In how many samples a blow is due. The game makes its ticks in lumps, one or five to a picture, but every blow knows when in the game it
// was. So blows keep the distance they had, to a part of a sample, and a heap of balls rattles instead of humming at 120 Hz.
@(private)
wait :: proc "contextless" (m: ^Mixer, at: f64) -> f32 {
	due := m.zero + at * RATE - f64(m.now)
	if due < 0 || due > 4 * LAG * RATE { // the game stood still, or runs slower, or began anew: set the clock by it
		m.zero += LAG * RATE - due
		due = LAG * RATE
	}
	return f32(due)
}

// Turns it down before something too loud comes, and not after: a blow keeps its edge, and nothing is ever bent or cut off.
@(private)
limit :: proc "contextless" (m: ^Mixer, made: ^[CHUNK][2]f32) {
	peak := f32(1e-9)
	for s in made do peak = max(peak, abs(s.x), abs(s.y))
	need := min(1, CEILING / peak)
	// at both of its ends a chunk is as quiet as it has to be, so it is in between
	risen := 1 - (1 - m.gain) * math.exp(-CHUNK / (LET_GO * RATE))
	to := min(m.need, need, risen)
	volume := clamp(sync.atomic_load_explicit(&m.volume, .Relaxed), 0, 1)
	for i in 0 ..< CHUNK {
		k := f32(i + 1) / CHUNK
		m.out[i] = m.next[i] * (m.gain + (to - m.gain) * k) * (m.level + (volume - m.level) * k)
	}
	m.gain, m.level = to, volume
	m.next, m.need = made^, need
}
