package play

import "core:strings"

import "prowess:world"

// A play in which several take part: one host, and guests, each with a world of his own, as on machines that are far apart. Between them is a
// net with weather in it. All of it runs in one program and in one go, so a brawl between two people is tested as fast as a bowl of balls, and
// comes out the same every time. How it is to play over the real net is a matter for web/test.

Weather :: struct {
	lag, jitter: int, // ticks one way, and up to so many more
	loss:        f32, // 0..1. What is sure to come is only late then
}

@(private)
Machine :: struct {
	name:  string,
	w:     ^world.World,
	wire:  world.Wire,
	input: world.Input,
	aims:  world.Id,
	hits:  int,
	own:   [dynamic][]u8, // what the scene keeps outside of the world, while it is another's turn
	gone:  bool,
	last:  [2]int, // when the last sure letter arrives, to the host and from him: none may overtake another
	sent:  int, // bytes, by him
}

@(private)
Flying :: struct {
	to, at: int, // the machine, and the tick it is there
	l:      world.Letter,
}

@(private)
Net :: struct {
	all:     [dynamic]Machine, // the host is the first. Empty as long as one plays alone
	on:      int, // whose turn it is: what is said in the play is for him
	now:     int, // ticks since the first guest came
	air:     [dynamic]Flying,
	weather: Weather,
	dice:    u64,
	lost:    int,
}

@(private)
chance_of :: proc(n: ^Net) -> f32 { // the same every time
	n.dice = n.dice * 6364136223846793005 + 1442695040888963407
	return f32(n.dice >> 40) / f32(1 << 24)
}

// From now on it is his world that counts, with all that the scene keeps beside it.
@(private)
turn_to :: proc(p: ^Player, i: int) {
	n := &p.net
	if len(n.all) == 0 || i == n.on do return
	swap :: proc(p: ^Player, m: ^Machine, away: bool) {
		if p.scene.own == nil do return
		for k := 0;; k += 1 {
			live := p.scene.own(k)
			if live == nil do return
			if k == len(m.own) do append(&m.own, make([]u8, len(live)))
			if away do copy(m.own[k], live)
			else do copy(live, m.own[k])
		}
	}
	was, is := &n.all[n.on], &n.all[i]
	was.input, was.aims, was.hits = p.input, p.aims, p.hits
	swap(p, was, true)
	p.w, p.input, p.aims, p.hits = is.w, is.input, is.aims, is.hits
	if len(is.own) > 0 do swap(p, is, false)
	n.on = i
}

// Somebody joins. The first time, whoever was alone becomes the host.
@(private)
guest_comes :: proc(p: ^Player) {
	n := &p.net
	if len(n.all) == 0 {
		append(&n.all, Machine{name = "host", w = p.w})
		n.dice = p.w.seed
	}
	i := len(n.all)
	reserve(&n.all, 16) // wires are pointed at
	append(&n.all, Machine{name = i == 1 ? "guest" : strings.clone(strings.concatenate({"guest:", digit(i - 1)}, context.temp_allocator)), w = new(world.World)})
	host, g := &n.all[0], &n.all[i]
	host.wire.role, host.w.wire = .Host, &host.wire
	g.wire.role, g.w.wire = .Guest, &g.wire
	turn_to(p, i)
	world.scene_begin(g.w, p.scene, host.w.seed + u64(i))
	append(&n.air, Flying{0, n.now + n.weather.lag, {peer = world.Peer(i), kind = .Came}}, Flying{i, n.now + n.weather.lag, {peer = world.HOST, kind = .Came}})
	for &l in host.last do l = max(l, n.now + n.weather.lag)
	for &l in g.last do l = n.now + n.weather.lag
}

@(private)
digit :: proc(i: int) -> string {
	b := make([]u8, 1, context.temp_allocator)
	b[0] = '0' + u8(i)
	return string(b)
}

@(private)
guest_goes :: proc(p: ^Player, i: int) {
	n := &p.net
	n.all[i].gone = true
	for k := 0; k < len(n.air); { // a line that is closed brings nothing any more
		if n.air[k].to == 0 && n.air[k].l.peer == world.Peer(i) do ordered_remove(&n.air, k)
		else do k += 1
	}
	append(&n.air, Flying{0, n.now + n.weather.lag, {peer = world.Peer(i), kind = .Left}})
	turn_to(p, 0)
}

@(private)
machine :: proc(p: ^Player, name: string) -> int {
	for m, i in p.net.all do if m.name == name && !m.gone do return i
	return -1
}

// After every tick of all of them.
@(private)
carry :: proc(p: ^Player) {
	n := &p.net
	n.now += 1
	for &m, from in n.all {
		clear(&m.wire.inbox)
		for l in m.wire.outbox do for to in 1 ..< len(n.all) {
			if from == 0 ? (l.peer != world.EVERYBODY && int(l.peer) != to) : from != to do continue // guests speak to the host alone
			m.sent += l.size
			late := n.weather.lag + int(chance_of(n) * f32(n.weather.jitter + 1))
			lost := chance_of(n) < n.weather.loss
			if lost && !l.sure {
				n.lost += 1
				continue
			}
			g := &n.all[to]
			at := n.now + late + (lost ? 2 * n.weather.lag + 12 : 0) // sent once more, as soon as it was missed
			if l.sure {
				at = max(at, g.last[from == 0 ? 1 : 0])
				g.last[from == 0 ? 1 : 0] = at
			}
			o := l
			o.peer = from == 0 ? world.HOST : world.Peer(from)
			append(&n.air, Flying{from == 0 ? to : 0, at, o})
		}
		clear(&m.wire.outbox)
	}
	for i := 0; i < len(n.air); {
		if n.air[i].at > n.now {
			i += 1
			continue
		}
		if !n.all[n.air[i].to].gone do append(&n.all[n.air[i].to].wire.inbox, n.air[i].l)
		ordered_remove(&n.air, i)
	}
}

@(private)
net_end :: proc(p: ^Player) {
	n := &p.net
	if len(n.all) > 0 do turn_to(p, 0)
	for &m, i in n.all {
		if i > 0 {
			world.end(m.w)
			free(m.w)
			if i > 1 do delete(m.name)
		}
		delete(m.wire.inbox)
		delete(m.wire.outbox)
		delete(m.wire.note)
		for o in m.own do delete(o)
		delete(m.own)
	}
	if len(n.all) > 0 do p.w.wire = nil
	delete(n.all)
	delete(n.air)
}

// All worlds in one number.
@(private)
net_print :: proc(p: ^Player) -> (h: u64) {
	if len(p.net.all) == 0 do return world.fingerprint(p.w)
	for m in p.net.all {
		h = h * 0x100000001b3 ~ world.fingerprint(m.w)
	}
	return
}
