package sound

import "core:math"
import "core:simd"

// A thing that rings is a row of springs. Each of them is a point that goes round and in, one complex number, turned a little further with
// every sample. A blow does not start a sound: it pushes the springs, with the force that two such things have on each other, for as long as
// they touch. All the rest follows from that.
//
//   Struck hard, things touch for a shorter time, and a short push has more high tones in it: a hard blow is brighter, not only louder.
//   Struck while it still rings, a thing goes on from there. No sound is cut off by the next one.
//   Something large gives way for longer, and is deeper in its knock and in its ring.
//
// The first spring is no ring at all. A ball that is thrown back pushes air ahead of it, and that is most of the clack one hears. The formula
// for it (a sphere that is jerked, far away from it) is s / (s*s + 2us + 2u*u), with u the speed of sound over the radius: which is a spring
// as well, only one that is spent before it has gone round once. So it is one more in the row.

BELLS :: 96 // things that sound at once
PUSHES :: 256
SPRINGS :: 16 // the knock, and seven tones of two springs each. The last one is idle
TONES :: 7
EARS :: 32 // samples: so much later the sound from the side can reach the far ear, 0.6 ms
AIR :: f32(343) // m/s
// 400 dB down. What fades away must not end in the smallest numbers there are: a processor takes a hundred times as long for those
TINY :: f32(1e-20)

// By what a thing is, it has another row of tones. None of them is a chord: that is why metal sounds like metal and not like a flute.
Kind :: enum u8 {
	Lump, // whatever it is, more or less
	Round, // a solid ball. Worked out, not chosen: see below
	Hollow, // a bowl or a bell, n * (n*n - 1) / sqrt(n*n + 1) for n = 2, 3, 4...
}

// Round: the free oscillations of an elastic sphere (Lamb, 1882), for something that gets thinner by 0.37 of what it is pulled longer, which
// is silver. They are where the determinant of its boundary is 0, and there are no others: 2.654, 3.664, 3.963, 5.091, 5.190, 6.147, 6.223
// times the speed of its shear waves over its radius. The first is the one that makes it long and flat in turn, like an egg.
@(private, rodata)
RATIO := [Kind][TONES]f32 {
	.Lump   = {1, 1.504, 2.177, 2.941, 4.13, 5.42, 6.81},
	.Round  = {1, 1.381, 1.493, 1.918, 1.956, 2.316, 2.345},
	.Hollow = {1, 2.828, 5.424, 8.771, 12.87, 17.67, 23.38},
}
// Into how many waves the tone parts the thing on its way round.
@(private, rodata)
WAVES := [Kind][TONES]int {
	.Lump   = {1, 2, 2, 3, 3, 4, 5},
	.Round  = {2, 1, 3, 4, 2, 5, 0},
	.Hollow = {2, 3, 4, 5, 6, 7, 8},
}
// How loud the ring is beside the knock. This one is taste.
@(private, rodata)
RING := [Kind]f32 {
	.Lump   = 0.4,
	.Round  = 1.7,
	.Hollow = 0.08,
}

// What rings, and how.
Voice :: struct {
	kind:   Kind,
	hz:     f32, // its deepest tone
	fade:   f32, // seconds until that is 60 dB down, if nothing touches it
	radius: f32, // metres
	knocks: bool, // it is thrown back, and does not stand fast
}

// One blow, for one of the two that it struck.
Blow :: struct {
	who:   u64, // the same thing rings on, and does not begin again
	voice: Voice,
	hour:  f64, // seconds, on the game's clock
	push:  f32, // m/s that it gets from it
	touch: f32, // seconds that they stay together
	face:  f32, // is it struck on the side that we are on, 1, or on the far one, -1
	turn:  f32, // where on its girth, radians
	rim:   f32, // how far up a bowl, 0 at the bottom, 1 where it stands upright
	held:  f32, // 1/s: what is leaned on is silent sooner
	near:  f32, // 0..1, by how far away it is
	side:  f32, // -1 left, 1 right
	send:  f32, // how much of it goes to the walls
}

@(private)
Row :: #simd[SPRINGS]f32

@(private)
Bell :: struct {
	on:           bool,
	who:          u64,
	voice:        Voice,
	re, im:       Row, // where each spring is
	co, si:       Row, // and how far it gets in one sample
	gain, goal:   [2]f32, // for each ear, now, and where it glides to
	late:         [2]int, // samples, for each ear
	send:         f32,
	level:        f32, // about how loud it still is
	waits:        int, // pushes on their way to it
}

// A blow, while it lasts.
@(private)
Push :: struct {
	on:   bool,
	bell: int,
	wait: f32, // samples until it begins. Not a whole number
	long: f32, // samples that it takes
	size: Row, // for each spring
}

@(private)
begin :: proc "contextless" (m: ^Mixer, b: Blow, wait: f32) {
	slot := -1
	for &p, i in m.pushes do if !p.on {
		slot = i
		break
	}
	if slot < 0 do return
	// the bell that it is, or one that is silent, or the one that is missed least
	loud := b.push * b.voice.radius * b.near
	at, least := -1, max(f32)
	for &v, i in m.bells {
		if v.on && v.who == b.who {
			at = i
			break
		}
		level := v.on ? (v.waits > 0 ? max(f32) : v.level) : -1
		if level < least do at, least = i, level
	}
	if at < 0 do return
	v := &m.bells[at]
	ear := [2]f32{math.sqrt(0.5 - 0.42 * b.side), math.sqrt(0.5 + 0.42 * b.side)} * b.near * b.voice.radius
	if !v.on || v.who != b.who {
		if v.on && v.level > loud do return
		v^ = {on = true, who = b.who, voice = b.voice, gain = ear}
	}
	if v.level < 1e-3 && v.waits == 0 do v.late = {int(max(b.side, 0) * (EARS - 1)), int(max(-b.side, 0) * (EARS - 1))}
	v.goal, v.send = ear, b.send * b.voice.radius
	tune(v, b.held)
	v.waits += 1
	m.pushes[slot] = {on = true, bell = at, wait = wait, long = max(b.touch * RATE, 4), size = aimed(b)}
	m.heard += 1
}

// How fast each spring goes round, and how fast it comes to rest.
@(private)
tune :: proc "contextless" (v: ^Bell, held: f32) {
	co, si: [SPRINGS]f32
	set :: proc "contextless" (co, si: ^f32, hz, fade: f32) {
		s, c := math.sincos(math.TAU * hz / RATE)
		k := math.exp(-fade / RATE)
		co^, si^ = c * k, s * k
	}
	u := AIR / v.voice.radius
	set(&co[0], &si[0], u / math.TAU, u)
	// No ball is quite round, and so every tone is two that are nearly the same. They drift apart and together again: that is the shimmer
	// of real metal. How far apart is each ball's own, and stays.
	own := v.who * 0x9E3779B97F4A7C15
	for r, i in RATIO[v.voice.kind] {
		own = own ~ (own >> 29) * 0xBF58476D1CE4E5B9
		apart := 0.0004 + 0.0012 * f32(own >> 48) / 65536
		hz := v.voice.hz * r
		if hz > RATE * 0.45 do continue // nobody hears it, and it would come back as another
		// metal loses about as much each time round, so high tones are gone first
		fade := 6.9 / v.voice.fade * math.pow(r, 0.8) + held
		set(&co[1 + 2 * i], &si[1 + 2 * i], hz * (1 - apart), fade)
		set(&co[2 + 2 * i], &si[2 + 2 * i], hz * (1 + apart), fade * 1.15)
	}
	v.co, v.si = simd.from_array(co), simd.from_array(si)
}

// What each spring gets of a blow: it depends on where the thing is struck, and on where we stand.
@(private)
aimed :: proc "contextless" (b: Blow) -> Row {
	size: [SPRINGS]f32
	// it is loudest before and behind the way it is thrown, and silent to the sides; but some comes round by the floor
	if b.voice.knocks do size[0] = b.push * (b.face < 0 ? -1 : 1) * math.sqrt(0.2 + 0.8 * b.face * b.face)
	for n, i in WAVES[b.voice.kind] {
		if b.voice.hz * RATIO[b.voice.kind][i] > RATE * 0.45 do continue
		way := f32(1)
		#partial switch b.voice.kind {
		case .Round: way = 0.25 + 0.75 * legendre(n, b.face)
		case .Hollow: way = math.pow(b.rim, f32(n)) // Rayleigh: at the bottom a bell cannot be rung, however hard one tries
		}
		s, c := math.sincos(f32(n) * b.turn)
		size[1 + 2 * i] = b.push * RING[b.voice.kind] * way * (n == 0 ? 0.7 : c)
		size[2 + 2 * i] = b.push * RING[b.voice.kind] * way * (n == 0 ? 0.7 : s)
	}
	return simd.from_array(size)
}

// How far a ball that swings in n waves stands out, by the angle from where it was struck.
@(private)
legendre :: proc "contextless" (n: int, x: f32) -> f32 {
	was, is := f32(1), x
	if n == 0 do return 1
	for k in 1 ..< n do was, is = is, (f32(2 * k + 1) * x * is - f32(k) * was) / f32(k + 1)
	return is
}

// One chunk of one bell.
@(private)
swing :: proc "contextless" (m: ^Mixer, v: ^Bell, which: int, send: ^[CHUNK]f32) {
	@(static, rodata)
	KNOCK := [SPRINGS]f32{0 = 1}
	force: [CHUNK]Row
	pushed := false
	if v.waits > 0 do for &p in m.pushes do if p.on && p.bell == which {
		// Hertz: the force of two round things on each other goes up and down like this. Up a little sooner than down, since they lose
		// something on the way; were both the same, there would be tones that a blow of just this length cannot wake. 0.5745 is its sum
		each := 1 / (0.5745 * p.long)
		for i in max(int(p.wait), 0) ..< min(int(p.wait + p.long) + 1, CHUNK) {
			t := (f32(i) - p.wait) / p.long
			if t <= 0 || t >= 1 do continue
			up := math.sin(math.PI * math.pow(t, 0.8))
			force[i] += p.size * Row(up * math.sqrt(up) * each)
			pushed = true
		}
		p.wait -= CHUNK
		if p.wait + p.long <= 0 {
			p.on = false
			v.waits -= 1
		}
	}
	re, im := v.re, v.im
	knock := simd.from_array(KNOCK)
	step := (v.goal - v.gain) / CHUNK
	for i in 0 ..< CHUNK {
		re, im = re * v.co - im * v.si + TINY, re * v.si + im * v.co
		if pushed {
			re += force[i]
			im += force[i] * knock
		}
		x := simd.reduce_add_bisect(re - im * knock)
		v.gain += step
		m.dry[i + v.late.x].x += x * v.gain.x
		m.dry[i + v.late.y].y += x * v.gain.y
		send[i] += x * v.send
	}
	v.re, v.im = re, im
	v.level = simd.reduce_add_bisect(simd.abs(re) + simd.abs(im)) * (v.gain.x + v.gain.y)
	if v.waits == 0 && v.level < 1e-5 do v.on = false
}
