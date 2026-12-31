#+build !js
package game

import "core:log"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "core:testing"

import "prowess:world"

// The letters of a brawl, without a brawl: a flat world in which kids go where they want to go, and a net with weather in it.

@(private = "file")
Fake :: struct {
	w:     world.World,
	wire:  world.Wire,
	n:     Net_Game,
	seats: [SEATS]Seat,
	loose: [4]Motion,
	me:    int, // whose wants are `want`
	want:  Wants,
}

@(private = "file")
fakes: [2]^Fake

@(private = "file")
of :: proc(w: ^world.World) -> ^Fake {return w == &fakes[0].w ? fakes[0] : fakes[1]}

@(private = "file")
HOOKS :: Net_Hooks {
	join = proc(w: ^world.World, hue: int, bot: bool) -> int {
		f := of(w)
		for &s, i in f.seats do if !s.on || (s.bot && !bot && i == SEATS - 1) {
			s = {on = true, bot = bot, hue = hue, hurt = 99, struck = 99, body = {rot = 1, at = {f32(i), 0, 0}}, club = {rot = 1, at = {f32(i), 1, 0}}}
			return i
		}
		return -1
	},
	leave = proc(w: ^world.World, i: int) {of(w).seats[i] = {}},
	get = proc(w: ^world.World, i: int) -> Seat {return of(w).seats[i]},
	put = proc(w: ^world.World, i: int, to: Seat) {of(w).seats[i] = to},
	know = proc(w: ^world.World, i: int, to: Seat) {
		s := &of(w).seats[i]
		body, club := s.body, s.club
		s^ = to
		s.body, s.club = body, club
	},
	nudge = proc(w: ^world.World, i: int, body, club: Motion) {
		s := &of(w).seats[i]
		s.body, s.club = add(s.body, body), add(s.club, club)
	},
	loose_count = proc() -> int {return 4},
	loose_get = proc(w: ^world.World, i: int) -> Motion {return of(w).loose[i]},
	loose_put = proc(w: ^world.World, i: int, to: Motion) {of(w).loose[i] = to},
	loose_nudge = proc(w: ^world.World, i: int, by: Motion) {of(w).loose[i] = add(of(w).loose[i], by)},
	me = proc(w: ^world.World, i: int, yaw: f32) {of(w).me = i},
}

@(private = "file")
add :: proc(m, by: Motion) -> Motion {return {m.at + by.at, m.v + by.v, linalg.normalize(by.rot * m.rot), m.spin + by.spin}}

@(private = "file")
about_up :: proc(a: f32) -> world.Quat {return linalg.quaternion_angle_axis_f32(a, {0, 1, 0})}

// Two worlds, the host's first.
@(private = "file")
fakes_begin :: proc() {
	for &f, i in fakes {
		f = new(Fake)
		f.w.wire = &f.wire
		f.w.seed = u64(i) + 7
		f.wire.role = i == 0 ? .Host : .Guest
		f.w.tick = i * 1234 // nobody's clock is anybody else's
		f.me = -1
		for &l, k in f.loose do l = {at = {f32(k), 0.2, 3}, rot = 1}
		net_begin(&f.n, HOOKS, f.wire.role)
	}
	fakes[0].me = HOOKS.join(&fakes[0].w, 0, false)
}

@(private = "file")
fakes_end :: proc() {
	for f in fakes {
		delete(f.wire.inbox)
		delete(f.wire.outbox)
		delete(f.wire.note)
		free(f)
	}
}

@(private = "file")
tick :: proc(f: ^Fake) {
	net_hear(&f.w, &f.n)
	if f.me >= 0 do f.seats[f.me].wants = f.want
	net_tell(&f.w, &f.n)
	clear(&f.wire.inbox)
	for &s in f.seats do if s.on {
		s.since, s.hurt, s.struck = s.since + world.DT, min(s.hurt + world.DT, 99), min(s.struck + world.DT, 99)
		b, c := &s.body, &s.club
		fwd := world.Vec3{-math.sin(s.wants.yaw), 0, -math.cos(s.wants.yaw)}
		to := .Forth in s.wants.held && s.mode == .Up ? fwd * 4.5 : {}
		if b.at.y <= 0 && b.v.y <= 0 {
			b.at.y = 0
			b.v += (to - b.v) * 0.12
			b.v.y = 0
			if s.mode == .Dizzy && s.since > 1 do s.mode, s.since = .Up, 0
		} else do b.v.y -= world.G * world.DT
		b.at += b.v * world.DT
		b.rot = linalg.quaternion_slerp(b.rot, about_up(s.wants.yaw), 0.15)
		// a cudgel on a soft spring
		hold := b.at + world.Vec3{s.wants.cursor.x, 1 + s.wants.cursor.y, 0} + fwd * 0.5
		c.v += ((hold - c.at) * 200 - (c.v - b.v) * 12) * world.DT
		c.at += c.v * world.DT
		c.rot = b.rot
	}
	f.w.tick += 1
}

@(private = "file")
Weather :: struct {
	lag, jitter: f32, // s
	loss:        f32, // 0..1
}

@(private = "file")
Under_Way :: struct {
	to:   int,
	at:   int, // the tick it is there
	l:    world.Letter,
}

@(private = "file")
Net_Of :: struct {
	air:  [dynamic]Under_Way,
	now:  int,
	sure: [2]int, // in order: none is there before the one that was sent earlier
	most: int, // bytes
	sent: int,
}

@(private = "file")
step :: proc(net: ^Net_Of, wx: Weather) {
	for f, from in fakes {
		for l in f.wire.outbox {
			net.most, net.sent = max(net.most, l.size), net.sent + l.size
			late := wx.lag + rand.float32() * wx.jitter
			for rand.float32() < wx.loss {
				if !l.sure do late = -1
				if !l.sure do break
				late += 2 * wx.lag + 0.05
			}
			if late < 0 do continue
			u := Under_Way{1 - from, net.now + int(late * world.TICK_HZ), l}
			u.l.peer = 1 // each is the first one the other knows of
			if l.sure {
				u.at = max(u.at, net.sure[from])
				net.sure[from] = u.at
			}
			append(&net.air, u)
		}
		clear(&f.wire.outbox)
	}
	for i := 0; i < len(net.air); {
		if net.air[i].at > net.now {
			i += 1
			continue
		}
		append(&fakes[net.air[i].to].wire.inbox, net.air[i].l)
		ordered_remove(&net.air, i)
	}
	for f in fakes do tick(f)
	net.now += 1
}

@(private = "file")
meet :: proc() {for f in fakes do append(&f.wire.inbox, world.Letter{peer = 1, kind = .Came})}

@(private = "file")
any_motion :: proc() -> Motion {
	v :: proc(most: f32) -> world.Vec3 {return {rand.float32_range(-most, most), rand.float32_range(-most, most), rand.float32_range(-most, most)}}
	return {v(60), v(20), linalg.normalize(linalg.quaternion_angle_axis_f32(rand.float32_range(-3, 3), linalg.normalize(v(1)))), v(60)}
}

@(private = "file")
any_wants :: proc() -> Wants {
	return {{.Forth, .Grab}, rand.float32_range(-9, 9), rand.float32_range(-1, 1), {rand.float32_range(-0.45, 0.45), rand.float32_range(-0.45, 0.45)}}
}

@(private = "file")
any_world :: proc() -> (l: World_Letter) {
	l.tick, l.loose_n = 4711, 4
	for &s, i in l.seats {
		s = {true, i % 2 == 0, i, any_wants(), any_motion(), any_motion(), Kid_Mode(i % 4), rand.float32_range(0, 12), rand.float32_range(0, 3), i * 100, rand.float32_range(0, 6), 99}
		l.heard[i] = {i % 3 != 0, 60000 + i}
	}
	for &m in l.loose[:4] do m = any_motion()
	return
}

@(private = "file")
near_motion :: proc(a, b: Motion) -> bool {
	d := [3]f32{linalg.length(a.at - b.at) / STEP_AT, linalg.length(a.v - b.v) / STEP_V, linalg.length(a.spin - b.spin) / STEP_SPIN}
	turn := abs(linalg.dot(transmute([4]f32)a.rot, transmute([4]f32)b.rot))
	return d.x < 1 && d.y < 1 && d.z < 1 && turn > 0.999999
}

@(test)
a_letter_says_what_was_put_into_it :: proc(t: ^testing.T) {
	rand.reset(1)
	buf: [world.LETTER_MOST]u8
	for _ in 0 ..< 200 {
		l := any_world()
		data := world_pack(buf[:], l)
		testing.expect_value(t, len(data), 680)
		r, ok := world_unpack(data)
		testing.expect(t, ok && r.tick == l.tick && r.loose_n == 4)
		for a, i in l.seats {
			b := r.seats[i]
			testing.expect(t, b.on && a.bot == b.bot && a.hue == b.hue && a.mode == b.mode && a.score == b.score && a.wants.held == b.wants.held && l.heard[i] == r.heard[i])
			testing.expectf(t, near_motion(a.body, b.body) && near_motion(a.club, b.club), "%v came as %v", a.body, b.body)
			testing.expect(t, abs(math.remainder(a.wants.yaw - b.wants.yaw, math.TAU)) < 1e-3 && linalg.length(a.wants.cursor - b.wants.cursor) < 1e-3)
			testing.expect(t, abs(a.since - b.since) <= STEP_SINCE && abs(a.sore - b.sore) <= STEP_SORE && abs(a.hurt - b.hurt) <= STEP_BLOW && b.struck > 6)
		}
	}
	// what is no number at all, or far too big, does not come through
	l := World_Letter{tick = 1}
	nan := math.nan_f32()
	l.seats[3] = {on = true, body = {at = {nan, 1e30, -1e30}, rot = 1}, club = {rot = 1}, wants = {yaw = nan, cursor = {math.inf_f32(1), nan}}}
	r, ok := world_unpack(world_pack(buf[:], l))
	testing.expect(t, ok && r.seats[3].body.at.x == 0 && abs(r.seats[3].body.at.y - 64) < 0.1 && r.seats[3].wants.cursor.x < 3 && r.seats[3].wants.yaw == 0)

	w := Wants_Letter{tick = 99, count = WANTS_AGAIN_IN_TEST}
	for &a in w.wants do a = any_wants()
	r2, ok2 := wants_unpack(wants_pack(buf[:], w))
	testing.expect(t, ok2 && r2.tick == 99 && r2.count == w.count && abs(r2.wants[7].pitch - w.wants[7].pitch) < 1e-3)
	r3, ok3 := welcome_unpack(welcome_pack(buf[:], {5, 0xFEDC_BA98_7654_3210}))
	testing.expect(t, ok3 && r3 == {5, 0xFEDC_BA98_7654_3210})
}
@(private = "file")
WANTS_AGAIN_IN_TEST :: 8

@(private = "file")
sound_ :: proc(f: ^Fake) -> bool {
	for s in f.seats do if s.on {
		sum := linalg.length(s.body.at) + linalg.length(s.club.v) + linalg.length(transmute([4]f32)s.body.rot) + s.wants.yaw + s.since
		if sum - sum != 0 || s.hue < 0 || s.hue >= HUES do return false
	}
	return true
}

@(test)
rubbish_does_no_harm :: proc(t: ^testing.T) {
	rand.reset(2)
	fakes_begin()
	defer fakes_end()
	net: Net_Of
	defer delete(net.air)
	meet()
	for _ in 0 ..< 60 do step(&net, {})
	testing.expect(t, fakes[1].n.me == 1 && fakes[0].n.bad == 0 && fakes[1].n.bad == 0)

	buf: [world.LETTER_MOST]u8
	good := [?][]u8{world_pack(buf[:700], any_world()), welcome_pack(buf[700:], {2, 3}), wants_pack(buf[800:], {tick = 500, count = 8}), hello_pack(buf[1000:])}
	for whole, i in good do for n in 0 ..< len(whole) {
		_, a := world_unpack(whole[:n])
		_, b := welcome_unpack(whole[:n])
		_, c := wants_unpack(whole[:n])
		testing.expectf(t, !a && !b && !c && !hello_unpack(whole[:n]), "%d of the %d bytes of letter %d were taken for one", n, len(whole), i)
	}
	// a tick that would be less than nothing where an int is short
	far := good[2]
	keep := far[5]
	far[5] = 0x80
	_, ok := wants_unpack(far)
	testing.expect(t, !ok)
	far[5] = keep
	dropped := 0
	for round in 0 ..< 60000 {
		l := world.Letter{peer = world.Peer(rand.int_max(3)), size = rand.int_max(world.LETTER_MOST + 1)}
		if round % 4 == 0 do for &b in l.data[:l.size] do b = u8(rand.uint32())
		else {
			from := good[rand.int_max(3)]
			copy(l.data[:], from)
			l.size = len(from)
			for _ in 0 ..< 1 + rand.int_max(4) do l.data[rand.int_max(l.size)] = u8(rand.uint32())
			if round % 4 == 1 do l.size = rand.int_max(l.size)
		}
		if round % 1000 == 0 do l.size = round % 2000 == 0 ? -5 : 1 << 40 // not even who carries it is trusted with that
		for f in fakes do append(&f.wire.inbox, l)
		for f in fakes do tick(f)
		for f in fakes do clear(&f.wire.outbox)
		if !sound_(fakes[0]) || !sound_(fakes[1]) {
			testing.expectf(t, false, "letter %d broke a world", round)
			return
		}
		dropped = fakes[0].n.bad + fakes[1].n.bad
	}
	testing.expectf(t, dropped > 40000, "%d were dropped", dropped)
}

// The guest walks about, turns, stands and swings; the host as well.
@(test)
a_guest_is_where_the_host_has_him :: proc(t: ^testing.T) {
	rand.reset(3)
	fakes_begin()
	defer fakes_end()
	net: Net_Of
	defer delete(net.air)
	WX :: Weather{0.060, 0.020, 0.05}
	host, guest := fakes[0], fakes[1]
	meet()
	was: [512][3]world.Vec3 // where the guest had himself, his cudgel and the host, by his own tick
	worst, sum, worst_club: f32
	worst_other: f32
	count := 0
	for i in 0 ..< 30 * world.TICK_HZ {
		if i % 70 == 0 do guest.want = {rand.float32() < 0.8 ? {.Forth} : {}, guest.want.yaw + rand.float32_range(-1.5, 1.5), 0, {rand.float32_range(-0.4, 0.4), rand.float32_range(-0.4, 0.4)}}
		if i % 240 == 0 do host.want = {{.Forth}, host.want.yaw + 2.2, 0, {}}
		me := guest.n.me
		if me >= 0 do was[guest.w.tick % 512] = {guest.seats[me].body.at, guest.seats[me].club.at, guest.seats[0].body.at}
		at := host.w.tick - host.n.guests[0].late
		if i > 2 * world.TICK_HZ {
			d := linalg.length(host.seats[me].body.at - was[at % 512][0])
			worst, sum, count = max(worst, d), sum + d, count + 1
			worst_club = max(worst_club, linalg.length(host.seats[me].club.at - was[at % 512][1]))
			if i % 240 > 60 do worst_other = max(worst_other, linalg.length(host.seats[0].body.at - was[at % 512][2]))
		}
		step(&net, WX)
	}
	testing.expectf(t, worst < 0.08 && sum / f32(count) < 0.02, "the guest was up to %.0f mm off, %.0f on average", worst * 1000, sum / f32(count) * 1000)
	testing.expectf(t, worst_club < 0.15, "his cudgel up to %.0f mm", worst_club * 1000)
	// half a second after he has turned. Nobody can know before that he will
	testing.expectf(t, worst_other < 0.10, "the host, who walks straight on, is shown up to %.0f mm off", worst_other * 1000)
	testing.expectf(t, net.most <= world.LETTER_MOST && host.n.bad == 0 && guest.n.bad == 0, "%d bytes at most, %d and %d bad", net.most, host.n.bad, guest.n.bad)
	log.infof("walking: %.0f mm at most, %.1f on average, cudgel %.0f, the other %.0f; wants are %d ticks old when they are taken; %d bytes at most, %.1f kB/s", worst * 1000, sum / f32(count) * 1000, worst_club * 1000, worst_other * 1000, host.n.guests[0].late - (host.w.tick - guest.w.tick), net.most, f32(net.sent) / 30e3)

	// and once all stand still, all is where it is
	host.want.held, guest.want.held = {}, {}
	for _ in 0 ..< 2 * world.TICK_HZ do step(&net, WX)
	for s, i in host.seats {
		o := guest.seats[i]
		testing.expect(t, s.on == o.on && s.hue == o.hue && s.bot == o.bot)
		if s.on do testing.expectf(t, linalg.length(s.body.at - o.body.at) < 0.01, "kid %d stands %.0f mm off", i, linalg.length(s.body.at - o.body.at) * 1000)
	}
}

@(test)
a_struck_guest_flies :: proc(t: ^testing.T) {
	rand.reset(4)
	fakes_begin()
	defer fakes_end()
	net: Net_Of
	defer delete(net.air)
	WX :: Weather{0.060, 0.020, 0.05}
	host, guest := fakes[0], fakes[1]
	meet()
	for _ in 0 ..< 2 * world.TICK_HZ do step(&net, WX)
	me := guest.n.me
	k := &host.seats[me]
	k.mode, k.since, k.hurt, k.body.v = .Dizzy, 0, 0, {6, 4, 0}
	k.score = 3
	host.seats[0].struck = 0
	blows, points, first := 0, 0, -1
	for i in 0 ..< world.TICK_HZ {
		step(&net, WX)
		for e in guest.n.news[:guest.n.news_n] {
			if e.what == .Blow {
				blows += 1
				testing.expect(t, e.who == me && e.by == 0)
				if first < 0 do first = i
				testing.expect(t, guest.seats[me].mode == .Dizzy && guest.seats[me].body.v.x > 5 && guest.seats[me].hurt < 0.3)
			}
			if e.what == .Point do points += 1
		}
	}
	testing.expectf(t, blows == 1 && points == 1, "%d blows and %d points", blows, points)
	testing.expectf(t, first > 0 && first < 24, "he heard of it after %d ticks", first)
	for _ in 0 ..< 2 * world.TICK_HZ do step(&net, WX)
	d := linalg.length(guest.seats[me].body.at - host.seats[me].body.at)
	testing.expectf(t, d < 0.01 && host.seats[me].body.at.x > 3 && guest.seats[me].mode == .Up, "he lies %.0f mm off", d * 1000)
}

@(test)
people_come_and_go_and_come_back :: proc(t: ^testing.T) {
	rand.reset(5)
	fakes_begin()
	defer fakes_end()
	net: Net_Of
	defer delete(net.air)
	host, guest := fakes[0], fakes[1]
	kids :: proc(f: ^Fake) -> (people, bots: int) {
		for s in f.seats do if s.on do if s.bot do bots += 1
		else do people += 1
		return
	}
	some :: proc(net: ^Net_Of, ticks: int) {for _ in 0 ..< ticks do step(net, {0.03, 0.01, 0.05})}
	meet()
	some(&net, 120)
	people, idle := kids(host)
	testing.expect(t, people == 2 && idle == 1 && guest.n.me == 1)

	// six more, who never say a word, and one who finds no place
	for p in 2 ..= 8 do append(&host.wire.inbox, world.Letter{peer = world.Peer(p), kind = .Came})
	some(&net, 2)
	people, idle = kids(host)
	testing.expectf(t, people == 8 && idle == 0, "%d people, %d bots", people, idle)
	for p in 2 ..= 8 do append(&host.wire.inbox, world.Letter{peer = world.Peer(p), kind = .Left})
	some(&net, 60)
	people, idle = kids(host)
	testing.expect(t, people == 2 && idle == 1)
	people, idle = kids(guest)
	testing.expect(t, people == 2 && idle == 1)

	// the guest's scene begins from anew, and nobody has told the host
	guest.seats, guest.me = {}, -1
	guest.w.tick = 0
	net_begin(&guest.n, HOOKS)
	some(&net, 240)
	testing.expect(t, guest.n.me == 1 && guest.me == 1 && guest.seats[0].on)

	// and then the host's
	host.seats = {}
	host.w.tick = 0
	net_begin(&host.n, HOOKS)
	host.me = HOOKS.join(&host.w, 0, false)
	some(&net, 240)
	people, _ = kids(host)
	testing.expect(t, people == 2 && guest.n.me == 1)
	guest.want = {held = {.Forth}}
	x := guest.seats[1].body.at.z
	some(&net, 240)
	testing.expect(t, guest.seats[1].body.at.z < x - 5 && abs(guest.seats[1].body.at.z - host.seats[1].body.at.z) < 0.6)

	// the host falls silent
	testing.expect(t, guest.wire.note == "")
	for _ in 0 ..< 150 {
		clear(&host.wire.outbox)
		tick(guest)
	}
	testing.expect(t, guest.wire.note == NOTE_SILENT)
	some(&net, 60)
	testing.expect(t, guest.wire.note == "")
	// he leaves, and his last word comes in the same tick
	last := world.Letter{peer = world.HOST}
	last.size = len(world_pack(last.data[:], {tick = host.w.tick + 9}))
	append(&guest.wire.inbox, last, world.Letter{peer = world.HOST, kind = .Left})
	append(&host.wire.inbox, world.Letter{peer = 1, kind = .Left})
	tick(guest)
	tick(host)
	people, idle = kids(host)
	testing.expect(t, people == 1 && idle == 2 && guest.n.me == -1)
}

// A page that is still open from before, and one that was loaded after the letters have changed: both have to hear of it.
@(test)
two_versions_say_so :: proc(t: ^testing.T) {
	fakes_begin()
	defer fakes_end()
	net: Net_Of
	defer delete(net.air)
	host, guest := fakes[0], fakes[1]
	meet()
	for _ in 0 ..< 200 {
		for f in fakes do for &l in f.wire.outbox do l.data[1] += 1 // which version wrote it
		step(&net, {})
	}
	testing.expect(t, guest.n.me == -1 && guest.wire.note == NOTE_OTHER)
	testing.expect(t, host.wire.note == NOTE_OLD)
	append(&host.wire.inbox, world.Letter{peer = 1, kind = .Left})
	tick(host)
	testing.expect(t, host.wire.note == "")
}
