#+build !js
package game

import "base:runtime"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "core:testing"

import "prowess:world"

// Two whole brawls, a host's and a guest's, with a bad net between them. The brawl lives in two package variables, so whoever's turn it is gets
// his own put there.

@(private = "file")
Machine :: struct {
	w:     world.World,
	wire:  world.Wire,
	b:     Brawl,
	n:     Net_Game,
	input: world.Input,
}

@(private = "file")
Flying :: struct {
	to, at: int,
	l:      world.Letter,
}

@(private = "file")
turn_of :: proc(m: ^Machine) {
	brawl, net_game = m.b, m.n
	world.scene_tick(&m.w, &brawl_scene, m.input)
	m.b, m.n = brawl, net_game
	clear(&m.wire.inbox)
	clear(&m.w.words)
}

@(private = "file")
begin :: proc(m: ^Machine, seed: u64) {
	m.w.wire = &m.wire
	world.scene_begin(&m.w, &brawl_scene, seed)
	m.b, m.n = brawl, net_game
}

@(private = "file")
over_the_net :: proc(all: []^Machine, air: ^[dynamic]Flying, now: int) {
	for m, from in all {
		for l in m.wire.outbox {
			if !l.sure && rand.float32() < 0.05 do continue
			o := l
			o.peer = 1
			append(air, Flying{1 - from, now + 7 + int(rand.int31_max(3)), o}) // 60 ms, and up to 20 more
		}
		clear(&m.wire.outbox)
	}
	for i := 0; i < len(air); {
		if air[i].at <= now {
			append(&all[air[i].to].wire.inbox, air[i].l)
			ordered_remove(air, i)
		} else do i += 1
	}
}

@(test)
two_play_one_brawl :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator() // shapes and materials stay for as long as the program runs
	rand.reset(5)
	kept := brawl
	defer brawl = kept
	host, guest := new(Machine), new(Machine)
	air: [dynamic]Flying
	defer {
		for m in ([2]^Machine{host, guest}) {
			world.end(&m.w)
			delete(m.wire.inbox)
			delete(m.wire.outbox)
			delete(m.wire.note)
			free(m)
		}
		delete(air)
	}
	begin(host, 3)
	begin(guest, 4)
	all := [2]^Machine{host, guest}
	seen_blows, blows: int
	apart, count, far: f32
	for now in 0 ..< 45 * world.TICK_HZ {
		if now == 60 do host.wire.role = .Host // both hear only later what they are
		if now == 90 do guest.wire.role = .Guest
		if now == 120 {
			append(&host.wire.inbox, world.Letter{peer = 1, kind = .Came})
			append(&guest.wire.inbox, world.Letter{peer = 1, kind = .Came})
		}
		// the guest walks in circles and swings, the host as well
		for m, i in all {
			p := f32(now) * world.DT
			m.input.held = int(p * 0.7 + f32(i)) % 3 == 0 ? {.Forth, .Grab} : int(p) % 4 == 0 ? {.Left} : {}
			m.input.cursor += {0.03 * math.cos(p * (7 + f32(i))), 0.012 * math.sin(p * 9)}
			turn_of(m)
		}
		for e in guest.n.news[:guest.n.news_n] do if e.what == .Blow do seen_blows += 1
		blows = host.b.blows
		over_the_net(all[:], &air, now)
		if now < 240 do continue
		me := guest.b.me
		if !testing.expectf(t, me > 0, "after %d ticks the guest still sits nowhere", now) do return
		if !testing.expect(t, !guest.b.true_ && host.b.true_, "only one world may count") do return
		for i in 0 ..< SEATS do if host.b.kids[i].on && guest.b.kids[i].on && host.b.kids[i].mode == .Up && guest.b.kids[i].mode == .Up {
			d := linalg.length(world.get(&host.w, host.b.kids[i].body_id).at - world.get(&guest.w, guest.b.kids[i].body_id).at)
			apart, count, far = apart + d, count + 1, max(far, d)
		}
	}
	together := true
	for i in 0 ..< SEATS do together &= host.b.kids[i].on == guest.b.kids[i].on && abs(host.b.kids[i].score - guest.b.kids[i].score) <= 1
	testing.expect(t, together, "they do not agree on who is there, and what he has")
	testing.expectf(t, blows > 3, "only %d blows in all that time", blows)
	testing.expectf(t, abs(seen_blows - blows) <= 2, "%d blows, and the guest heard of %d", blows, seen_blows)
	testing.expectf(t, apart / max(count, 1) < 0.35, "they stand %.2f m apart on average, %.2f at most", apart / max(count, 1), far)
	testing.expect_value(t, guest.n.bad + host.n.bad, 0)
}
