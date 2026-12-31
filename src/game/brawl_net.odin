package game

import "core:math"
import "core:math/linalg"
import "core:strings"

import "prowess:world"

// What the machines of a brawl tell each other. The host's world is the true one. A guest tells him his wants, 60 times a second, and the
// host tells everybody how everything is, 40 times a second.
//
// A guest does not wait for that. He runs the whole world himself, and moves himself in it at once. When he hears what the host made of the
// same wants, that is about a tenth of a second old; so he looks up where he had himself then, and what differs he puts right where he
// is now:
//
//     guest  tick 100: wants, and where I was      ...  tick 114: "at your 100 you were 3 cm farther left" -> 3 cm to the left, over 0.1 s
//     host             tick 507: the wants of 100 count from here  -> tells of 507
//
// For that both have to mean the same moment. So the host does not take wants as they come, once two in a tick and then none, but in the
// order they were wanted, a tick for a tick, and as few ticks late as the net allows: Guest_At.late.
//
// The others he cannot foresee. They are as they were told, brought on by their speed to about now, and he moves toward that.
//
// Who carries letters is told in world/wire.odin. From here only two calls go to the game, both from its tick: net_hear first of all, and
// net_tell last of all.

NET_VERSION :: u8(1) // goes up whenever a letter changes. The two must be the same
NET_KIDS :: 3 // so many are there at least, or bots come
NET_LOOSE_MOST :: 8

@(private = "file")
TELL_EVERY :: 3 // ticks: 40 times a second
@(private = "file")
WANTS_EVERY :: 2 // ticks: 60 times a second
@(private = "file")
WANTS_AGAIN :: 8 // ticks in one letter, so three in a row may be lost
@(private = "file")
HELLO_EVERY :: 60 // ticks
@(private = "file")
LATE_LOOK :: 240 // ticks: if a guest's wants were there too early for so long, they are taken a tick sooner from then on
@(private = "file")
MISSED_MOST :: 6 // ticks in that time without wants of his, before they are taken a tick later
@(private = "file")
LATE_MOST :: 60 // ticks: more in hand than that is no weather, one of the two stood still. From anew
@(private = "file")
DUMB :: 60 // ticks: if no wants come for so long, he wants nothing
@(private = "file")
SILENT :: 120 // ticks without a word from the host until it is said
@(private = "file")
PAST :: 128 // ticks: how far back a guest remembers where he was
@(private = "file")
SOON :: f32(0.045) // s: in which most of a difference is put right, so that after a tenth of a second nearly nothing is left
@(private = "file")
FAR :: f32(1.2) // m: whoever is so far off is put there at once
@(private = "file")
LEAD_MOST :: f32(0.2) // s: nobody's speed is worth more than that
@(private = "file")
HELD :: bit_set[world.Act;u32]{.Grab, .Left, .Right, .Forth, .Back, .Jump, .Use} // what a kid has a use for

// What is asked of brawl.odin. Behind a struct, so that a test can put two worlds into one program.
Net_Hooks :: struct {
	join:        proc(w: ^world.World, hue: int, bot: bool) -> int, // -1: full
	leave:       proc(w: ^world.World, i: int),
	get:         proc(w: ^world.World, i: int) -> Seat,
	put:         proc(w: ^world.World, i: int, to: Seat), // all of him, at once
	know:        proc(w: ^world.World, i: int, to: Seat), // all of him but where he is and how he moves
	nudge:       proc(w: ^world.World, i: int, body, club: Motion), // adds. rot is a turn that comes from the left
	loose_count: proc() -> int,
	loose_get:   proc(w: ^world.World, i: int) -> Motion,
	loose_put:   proc(w: ^world.World, i: int, to: Motion),
	loose_nudge: proc(w: ^world.World, i: int, by: Motion),
	me:          proc(w: ^world.World, i: int, yaw: f32), // from now on it is his eyes that this screen looks through
}

// What a guest hears of that he could not have seen coming. For who makes the noise: the host's own cudgels ring by themselves, but here
// maybe none has touched anybody. It is there from net_hear to the next one.
Net_News :: struct {
	what: enum u8 {
		Blow, // who was struck, by whom
		Splash,
		Point, // who got one
	},
	who:  int,
	by:   int, // -1 if nobody knows
}

Net_Game :: struct {
	hooks:  Net_Hooks,
	role:   world.Role, // what it was a tick ago
	bad:    int, // letters that were none. For the curious
	no_bots: bool, // the host wants to be alone with his guests
	// of a host
	guests: [SEATS - 1]Guest_At,
	// of a guest
	me:     int, // -1 until the host has said it
	heard:  int, // the host's tick of the newest world that came
	told:   int, // and our own tick then
	quiet:  bool, // it was said that he is silent
	lost:   bool, // the host speaks, but has not said who we are
	wants:  [WANTS_AGAIN]Wants, // of the last ticks, by tick
	begun:  int, // the tick from which on they are ours
	past:   [PAST]Past,
	last:   [SEATS]Seat, // as the host told them
	owed:   [SEATS][2]Motion, // body and cudgel: what is still to be put right
	owed_l: [NET_LOOSE_MOST]Motion,
	news:   [SEATS * 3]Net_News,
	news_n: int,
}

@(private = "file")
Past :: struct {
	tick: int, // -1: nothing
	of:   [2]Motion,
}

Guest_At :: struct {
	peer:   world.Peer, // 0 is a free place
	seat:   int,
	wants:  [64]Wants, // by his tick
	any:    bool, // has said something
	first:  int, // the oldest of his ticks that is in there
	newest: int,
	heard:  int, // our tick when that came
	late:   int, // so many ticks his are behind ours: at our tick t his wants of t - late count
	spare:  int, // the fewest ticks that were in hand
	missed: int, // and in how many there were none
	looked: int, // our tick since when
}

NOTE_SILENT :: "the host is silent"
NOTE_OTHER :: "the host plays another version. Load the page again, both of you"
NOTE_OLD :: "somebody came with another version. Load the page again, both of you"

// The one who carries the letters writes there as well, and each clears away what the other wrote. So it is a copy, and never the constant.
@(private = "file")
note :: proc(w: ^world.World, text: string) {
	delete(w.wire.note)
	w.wire.note = strings.clone(text)
}

// What to do at the beginning of a tick: everything that came.
net_hear :: proc(w: ^world.World, n: ^Net_Game) {
	n.news_n = 0
	role := w.wire == nil ? world.Role.Alone : w.wire.role
	if role != n.role do net_begin(n, n.hooks, role)
	if role == .Alone do return
	if role == .Host {
		for &l in w.wire.inbox do host_hear(w, n, &l)
		for &g in n.guests do if g.peer != 0 do guest_wants(w, n, &g)
		return
	}
	newest: World_Letter
	for &l in w.wire.inbox do guest_hear(w, n, &l, &newest)
	if newest.tick > 0 do guest_world(w, n, &newest)
	guest_mend(w, n)
	guest_silent(w, n)
	if n.me >= 0 {
		s := n.hooks.get(w, n.me)
		if s.on do n.past[w.tick % PAST] = {w.tick, {s.body, s.club}}
	}
}

// And at its end: what the others have to know.
net_tell :: proc(w: ^world.World, n: ^Net_Game) {
	buf: [world.LETTER_MOST]u8
	switch n.role {
	case .Alone:
	case .Host:
		if w.tick % TELL_EVERY != 0 || w.tick == 0 do return
		some := false
		for g in n.guests do some |= g.peer != 0
		if some do world.post(w, world.EVERYBODY, world_pack(buf[:], host_world(w, n)))
	case .Guest:
		if n.me < 0 {
			// he tells how everything is, but not who we are: that was said before this scene began
			if n.lost && w.tick % HELLO_EVERY == 0 do world.post(w, world.HOST, hello_pack(buf[:]), sure = true)
			return
		}
		n.wants[w.tick % WANTS_AGAIN] = n.hooks.get(w, n.me).wants
		if w.tick % WANTS_EVERY != 0 do return
		l := Wants_Letter{tick = w.tick, count = min(WANTS_AGAIN, w.tick - n.begun + 1)}
		for i in 0 ..< l.count do l.wants[i] = n.wants[(w.tick - i) % WANTS_AGAIN]
		world.post(w, world.HOST, wants_pack(buf[:], l))
	}
}

// From anew, in a scene that has just begun.
net_begin :: proc(n: ^Net_Game, hooks: Net_Hooks, role: world.Role = .Alone) {
	n^ = {hooks = hooks, role = role, me = -1, no_bots = n.no_bots}
	for &p in n.past do p.tick = -1
}

// ---- the host

@(private = "file")
host_hear :: proc(w: ^world.World, n: ^Net_Game, l: ^world.Letter) {
	g: ^Guest_At
	for &o in n.guests do if o.peer == l.peer && o.peer != 0 do g = &o
	switch l.kind {
	case .Came:
		if g == nil do _ = guest_new(w, n, l.peer)
	case .Left:
		if w.wire.note == NOTE_OLD do note(w, "")
		if g == nil do return
		n.hooks.leave(w, g.seat)
		g^ = {}
		bots(w, n)
	case .Word:
		data := l.data[:clamp(l.size, 0, len(l.data))]
		m, ok := wants_unpack(data)
		hello := !ok && hello_unpack(data)
		if !ok && !hello {
			n.bad += 1
			if other_version(data) && w.wire.note == "" do note(w, NOTE_OLD) // most likely it is the host's page that is still open from before
			return
		}
		// one of the two scenes began from anew, and they still think they know each other
		if g == nil do g = guest_new(w, n, l.peer)
		else if hello do guest_welcome(w, g)
		if hello || g == nil do return
		// his clock went back: he began from anew
		if g.any && m.tick < g.newest - LATE_LOOK do g.any = false
		if !g.any {
			g.any = true
			g.first, g.newest = m.tick - m.count + 1, m.tick - m.count
			g.late, g.missed, g.spare, g.looked = w.tick - m.tick + 3, 0, LATE_MOST, w.tick
		}
		if m.tick <= g.newest do return // an old one, and all that is in it is known
		if m.tick - m.count > g.newest do for t in max(g.newest + 1, m.tick - len(g.wants)) ..= m.tick - m.count {
			g.wants[t % len(g.wants)] = m.wants[m.count - 1] // so many were lost: he has wanted about the same, most likely
		}
		for i in 0 ..< m.count do if t := m.tick - i; t > g.newest do g.wants[t % len(g.wants)] = m.wants[i]
		g.newest, g.heard = m.tick, w.tick
		g.first = max(g.first, g.newest - len(g.wants) + 1)
	}
}

@(private = "file")
guest_new :: proc(w: ^world.World, n: ^Net_Game, peer: world.Peer) -> ^Guest_At {
	if peer == 0 do return nil
	for &g in n.guests do if g.peer == 0 {
		seat := n.hooks.join(w, hue_free(w, n), false)
		if seat < 0 do return nil
		g = {peer = peer, seat = seat}
		bots(w, n)
		guest_welcome(w, &g)
		return &g
	}
	return nil // whoever carries the letters lets no more in than there are places
}

@(private = "file")
guest_welcome :: proc(w: ^world.World, g: ^Guest_At) {
	buf: [world.LETTER_MOST]u8
	world.post(w, g.peer, welcome_pack(buf[:], {g.seat, w.seed}), sure = true)
}

// What a guest wants in this tick.
@(private = "file")
guest_wants :: proc(w: ^world.World, n: ^Net_Game, g: ^Guest_At) {
	if !g.any do return
	spare := g.newest - (w.tick - g.late)
	if spare > LATE_MOST do g.late, spare = w.tick - g.newest + 1, 1
	g.spare = min(g.spare, max(spare, 0))
	if spare < 0 {
		// there is none for this tick, and the last one counts on. Now and then that is a lost letter, and no matter. If it happens often, or
		// goes on, all of his are taken later from now on
		g.missed += 1
		if g.missed > MISSED_MOST || spare < -MISSED_MOST {
			g.late += spare < -MISSED_MOST ? -spare : 1
			g.missed, g.spare, g.looked = 0, LATE_MOST, w.tick
		}
	} else if w.tick - g.looked >= LATE_LOOK {
		if g.spare > 1 do g.late -= g.spare > 8 ? g.spare - 1 : 1
		g.missed, g.spare, g.looked = 0, LATE_MOST, w.tick
	}
	s := n.hooks.get(w, g.seat)
	s.wants = g.wants[clamp(w.tick - g.late, g.first, g.newest) % len(g.wants)]
	if w.tick - g.heard > DUMB do s.wants.held = {}
	n.hooks.know(w, g.seat, s)
}

@(private = "file")
host_world :: proc(w: ^world.World, n: ^Net_Game) -> (l: World_Letter) {
	l.tick = w.tick
	for i in 0 ..< SEATS do l.seats[i] = n.hooks.get(w, i)
	for g in n.guests do if g.peer != 0 && g.any do l.heard[g.seat] = {true, w.tick - g.late}
	l.loose_n = min(n.hooks.loose_count(), NET_LOOSE_MOST)
	for i in 0 ..< l.loose_n do l.loose[i] = n.hooks.loose_get(w, i)
	return
}

// Bots fill up, and go when people come. Or all of them go, if the host wants none.
bots :: proc(w: ^world.World, n: ^Net_Game) {
	count, last := 0, -1
	for i in 0 ..< SEATS do if s := n.hooks.get(w, i); s.on {
		count += 1
		if s.bot do last = i
	}
	least := n.no_bots ? 0 : NET_KIDS
	if count > least && last >= 0 {
		n.hooks.leave(w, last)
		bots(w, n)
	} else if count < least && n.hooks.join(w, hue_free(w, n), true) >= 0 do bots(w, n)
}

@(private = "file")
hue_free :: proc(w: ^world.World, n: ^Net_Game) -> int {
	worn: bit_set[0 ..< HUES]
	for i in 0 ..< SEATS do if s := n.hooks.get(w, i); s.on && s.hue >= 0 && s.hue < HUES do worn += {s.hue}
	for h in 0 ..< HUES do if h not_in worn do return h
	return 0
}

// ---- a guest

@(private = "file")
guest_hear :: proc(w: ^world.World, n: ^Net_Game, l: ^world.Letter, newest: ^World_Letter) {
	data := l.data[:clamp(l.size, 0, len(l.data))]
	if l.peer != world.HOST do return
	switch l.kind {
	case .Came: // his world begins from anew with every host
		net_begin(n, n.hooks, .Guest)
		n.told = w.tick
		newest^ = {}
	case .Left:
		n.me = -1
		newest^ = {} // it may have come in the same tick, and we are nobody in it any more
		stand_still(w, n)
	case .Word:
		if m, ok := welcome_unpack(data); ok {
			net_begin(n, n.hooks, .Guest) // his ticks may count from the beginning again
			n.me, n.begun, n.told = m.seat, w.tick, w.tick
			w.seed = m.seed
			newest^ = {}
			return
		}
		if m, ok := world_unpack(data); ok {
			n.lost = n.me < 0
			// one that was overtaken is of no use any more
			if n.me >= 0 && m.tick > n.heard && m.tick > newest.tick do newest^ = m
			return
		}
		n.bad += 1
		if !other_version(data) do return
		n.lost = n.me < 0 // so he says hello, and the host hears of it
		if w.wire.note == "" do note(w, NOTE_OTHER)
	}
}

@(private = "file")
guest_world :: proc(w: ^world.World, n: ^Net_Game, l: ^World_Letter) {
	passed := n.heard == 0 ? 0 : f32(l.tick - n.heard) * world.DT
	n.heard, n.told = l.tick, w.tick
	// which of our ticks that was. Only the lower half of the number is sent
	mine := l.heard[n.me]
	at := w.tick - int(u16(w.tick) - u16(mine.tick))
	lead := mine.ok ? clamp(f32(w.tick - at) * world.DT, 0, LEAD_MOST) : 0.1
	for i in 0 ..< SEATS {
		s := l.seats[i]
		old := n.last[i]
		n.last[i] = s
		here := n.hooks.get(w, i)
		if !s.on {
			if here.on do n.hooks.leave(w, i)
			continue
		}
		if !here.on || here.hue != s.hue || here.bot != s.bot || !old.on {
			// what befell him before we came is no news
			s.hurt, s.struck = 99, 99
			n.hooks.put(w, i, s)
			n.owed[i] = NOTHING
			if i == n.me {
				forget(n)
				n.hooks.me(w, i, s.wants.yaw)
			}
			continue
		}

		// Seconds since a blow only ever grow, unless there was a new one
		blow := s.hurt < 1 && s.hurt < old.hurt + passed - 0.1
		hit := s.struck < 1 && s.struck < old.struck + passed - 0.1
		if blow {
			by := -1
			for o, k in l.seats do if k != i && o.on && o.struck < 1 && abs(o.struck - s.hurt) < 0.06 do by = k
			tell_news(n, {.Blow, i, by})
		}
		if s.mode == .Wet && old.mode != .Wet do tell_news(n, {.Splash, i, -1})
		if s.score > old.score do tell_news(n, {.Point, i, -1})

		to := s
		// what counts up by itself counts on here, or it would stutter
		if !blow do to.hurt = here.hurt
		if !hit do to.struck = here.struck
		if s.mode == here.mode && abs(s.since - here.since) < 0.3 do to.since = here.since
		if i == n.me do to.wants = here.wants // nobody knows them better

		to.body = bring_on(s.body, lead, here.body.at.y)
		// A cudgel goes round in circles, and its speed says little of where it will be. It stays with him, and the wants swing it
		to.club.at = to.body.at + (s.club.at - s.body.at)
		owed := [2]Motion{differ(to.body, here.body), differ(to.club, here.club)}
		if p := n.past[max(at, 0) % PAST]; i == n.me && mine.ok && p.tick == at do owed = own(differ(s.body, p.of[0]), differ(s.club, p.of[1]), s.mode)

		if blow || linalg.length(owed[0].at) > FAR {
			n.hooks.put(w, i, to)
			n.owed[i] = NOTHING
			if i == n.me do forget(n) // where he thought he was has nothing to do with it any more
			continue
		}
		n.hooks.know(w, i, to)
		n.owed[i] = owed
	}
	for i in 0 ..< min(l.loose_n, n.hooks.loose_count(), NET_LOOSE_MOST) {
		here := n.hooks.loose_get(w, i)
		to := bring_on(l.loose[i], lead, here.at.y)
		n.owed_l[i] = differ(to, here)
		if linalg.length(n.owed_l[i].at) > FAR {
			n.hooks.loose_put(w, i, to)
			n.owed_l[i] = {rot = 1}
		}
	}
}

// What a guest owes himself. On his feet he is led by springs, and so is his cudgel always: they go to where his wants say, here as there, and
// a difference in them dies out by itself. What is known of it is a tenth of a second old, and whoever pushes a spring by what it did so
// long ago makes it swing higher and higher. So of that only a little is put right, and no speed. Where he stands no spring knows.
@(private = "file")
own :: proc(body, club: Motion, mode: Kid_Mode) -> (r: [2]Motion) {
	LITTLE :: f32(0.25)
	little :: proc(m: Motion) -> Motion {return {at = m.at * LITTLE, rot = linalg.quaternion_slerp(world.Quat(1), m.rot, LITTLE)}}
	r = {body, little(club)}
	if mode == .Up do r[0] = {at = body.at, rot = little(body).rot}
	return
}

// A part of what is owed, in every tick. What is put right now counts as if it had always been so: else the next letter, which speaks of a
// time before it, would ask for the same again.
@(private = "file")
guest_mend :: proc(w: ^world.World, n: ^Net_Game) {
	if n.heard == 0 do return
	share := 1 - math.exp(-world.DT / SOON)
	for i in 0 ..< SEATS {
		part := [2]Motion{some_of(&n.owed[i][0], share), some_of(&n.owed[i][1], share)}
		if part[0].rot == 0 && part[1].rot == 0 do continue
		for &p in part do if p.rot == 0 do p.rot = 1
		n.hooks.nudge(w, i, part[0], part[1])
		if i == n.me do for &p in n.past do if p.tick >= 0 do for k in 0 ..< 2 do p.of[k] = added(p.of[k], part[k])
	}
	for i in 0 ..< min(n.hooks.loose_count(), NET_LOOSE_MOST) {
		if p := some_of(&n.owed_l[i], share); p.rot != 0 do n.hooks.loose_nudge(w, i, p)
	}
}

@(private = "file")
guest_silent :: proc(w: ^world.World, n: ^Net_Game) {
	silent := n.me >= 0 && w.tick - n.told > SILENT
	if silent && !n.quiet {
		stand_still(w, n)
		if w.wire.note == "" do note(w, NOTE_SILENT)
	}
	if !silent && w.wire.note == NOTE_SILENT do note(w, "")
	n.quiet = silent
}

// Nobody goes on into the sea only because we no longer hear that he has stopped.
@(private = "file")
stand_still :: proc(w: ^world.World, n: ^Net_Game) {
	n.owed = NOTHING
	n.owed_l = Motion{rot = 1}
	for i in 0 ..< SEATS do if s := n.hooks.get(w, i); s.on && n.last[i].on && i != n.me {
		s.wants.held = {}
		n.hooks.know(w, i, s)
	}
}

@(private = "file")
forget :: proc(n: ^Net_Game) {for &p in n.past do p.tick = -1}

@(private = "file")
tell_news :: proc(n: ^Net_Game, what: Net_News) {
	n.news[n.news_n] = what
	n.news_n += 1
}

// ---- differences

@(private = "file")
NOTHING :: [2]Motion{{rot = 1}, {rot = 1}}

@(private = "file")
differ :: proc(to, from: Motion) -> Motion {
	turn := to.rot * conj(from.rot)
	if real(turn) < 0 do turn = -turn // the short way round
	return {to.at - from.at, to.v - from.v, turn, to.spin - from.spin}
}

@(private = "file")
added :: proc(m, by: Motion) -> Motion {return {m.at + by.at, m.v + by.v, linalg.normalize(by.rot * m.rot), m.spin + by.spin}}

// Takes its share away. rot is 0 if it is too little to disturb anything that lies still for it: less than a letter can say.
@(private = "file")
some_of :: proc(owed: ^Motion, share: f32) -> (part: Motion) {
	if owed.rot == 0 do owed.rot = 1
	if linalg.length(owed.at) < 0.003 && linalg.length(owed.v) < 0.02 && linalg.length(owed.spin) < 0.05 && real(owed.rot) > 0.99999 do return
	part = {owed.at * share, owed.v * share, linalg.quaternion_slerp(world.Quat(1), owed.rot, share), owed.spin * share}
	owed.at -= part.at
	owed.v -= part.v
	owed.spin -= part.spin
	owed.rot = linalg.normalize(owed.rot * conj(part.rot))
	return
}

// As he would be so many seconds later if nothing came in his way. Never lower than where he was seen, there or here: under that there may be ground.
@(private = "file")
bring_on :: proc(m: Motion, seconds, here: f32) -> (r: Motion) {
	r = m
	r.at += m.v * seconds
	if abs(m.v.y) > 1.5 { // in the air
		r.at.y -= world.G * seconds * seconds / 2
		r.v.y -= world.G * seconds
	}
	if low := min(m.at.y, here); r.at.y < low do r.at.y, r.v.y = low, m.v.y
	if fast := linalg.length(m.spin); fast > 0.01 {
		r.rot = linalg.normalize(linalg.quaternion_angle_axis(min(fast * seconds, 1), m.spin / fast) * m.rot)
	}
	return
}

// ---- letters. Everything in them is whole numbers, so none can be infinite or nothing at all; and one that is not exactly as long as it
// says, or names what is not there, counts as never sent.

Welcome_Letter :: struct {
	seat: int,
	seed: u64,
}

Wants_Letter :: struct {
	tick:  int, // the guest's, of the first of them
	count: int,
	wants: [WANTS_AGAIN]Wants, // and each one a tick older than the one before it
}

World_Letter :: struct {
	tick:    int, // the host's
	seats:   [SEATS]Seat,
	heard:   [SEATS]Heard,
	loose_n: int,
	loose:   [NET_LOOSE_MOST]Motion,
}

// The tick of a guest that this is the state of, by his own count. Its lower 16 bits, once it was sent.
Heard :: struct {
	ok:   bool,
	tick: int,
}

@(private = "file")
Kind :: enum u8 {
	None,
	Welcome,
	Wants,
	World,
	Hello,
}

// The step of each kind of number. What does not fit is as big as fits
STEP_AT :: f32(1.0 / 512) // m: about 2 mm, up to 64 m
STEP_V :: f32(1.0 / 512) // m/s
STEP_SPIN :: f32(1.0 / 256) // rad/s
STEP_ROT :: f32(1.0 / 32767)
STEP_ANGLE :: f32(math.PI / 32768) // rad
STEP_SINCE :: f32(1.0 / 20) // s, up to 12
STEP_BLOW :: f32(1.0 / 40) // s, up to 6
STEP_SORE :: f32(1.0 / 64)

@(private = "file")
Pack :: struct {
	data: []u8,
	at:   int,
	bad:  bool,
}

@(private = "file")
put_u :: proc(p: ^Pack, v: u64, bytes: int) {
	for i in 0 ..< bytes {
		p.data[p.at] = u8(v >> uint(8 * i))
		p.at += 1
	}
}
@(private = "file")
get_u :: proc(p: ^Pack, bytes: int) -> (v: u64) {
	if p.at + bytes > len(p.data) {
		p.bad = true
		return 0
	}
	for i in 0 ..< bytes do v |= u64(p.data[p.at + i]) << uint(8 * i)
	p.at += bytes
	return
}
// In a browser an int has only 32 bits: a tick that somebody made up could be less than nothing there.
@(private = "file")
get_tick :: proc(p: ^Pack) -> int {
	v := get_u(p, 4)
	if v > 1 << 30 do p.bad = true // 100 days
	return p.bad ? 0 : int(v)
}
@(private = "file")
put_f :: proc(p: ^Pack, v, step: f32) {
	q := v / step
	if !(abs(q) <= 32767) do q = q > 0 ? 32767 : q < 0 ? -32767 : 0 // and nothing at all is 0
	put_u(p, u64(u16(i16(math.round(q)))), 2)
}
@(private = "file")
get_f :: proc(p: ^Pack, step: f32) -> f32 {return f32(i16(u16(get_u(p, 2)))) * step}
@(private = "file")
put_small :: proc(p: ^Pack, v, step: f32) {put_u(p, u64(v > 0 ? min(math.round(v / step), 255) : 0), 1)}
@(private = "file")
get_small :: proc(p: ^Pack, step: f32) -> f32 {return f32(get_u(p, 1)) * step}

@(private = "file")
put_wants :: proc(p: ^Pack, a: Wants) {
	put_u(p, u64(transmute(u32)(a.held & HELD)), 2)
	put_f(p, math.remainder(a.yaw, math.TAU), STEP_ANGLE)
	put_f(p, a.pitch, STEP_ANGLE)
	for v in a.cursor do put_f(p, v, 1.0 / 16384)
}
@(private = "file")
get_wants :: proc(p: ^Pack) -> (a: Wants) {
	a.held = transmute(bit_set[world.Act;u32])u32(get_u(p, 2)) & HELD
	a.yaw = get_f(p, STEP_ANGLE)
	a.pitch = get_f(p, STEP_ANGLE)
	for &v in a.cursor do v = get_f(p, 1.0 / 16384)
	return
}

@(private = "file")
put_motion :: proc(p: ^Pack, m: Motion) {
	for v in m.at do put_f(p, v, STEP_AT)
	for v in m.v do put_f(p, v, STEP_V)
	q := transmute([4]f32)m.rot
	for v in q do put_f(p, v, STEP_ROT)
	for v in m.spin do put_f(p, v, STEP_SPIN)
}
@(private = "file")
get_motion :: proc(p: ^Pack) -> (m: Motion) {
	for &v in m.at do v = get_f(p, STEP_AT)
	for &v in m.v do v = get_f(p, STEP_V)
	q: [4]f32
	for &v in q do v = get_f(p, STEP_ROT)
	for &v in m.spin do v = get_f(p, STEP_SPIN)
	long := linalg.length(q)
	if long < 0.5 || long > 1.5 {
		p.bad = true
		return
	}
	m.rot = transmute(world.Quat)(q / long)
	return
}

@(private = "file")
head :: proc(p: ^Pack, k: Kind) {
	put_u(p, u64(k), 1)
	put_u(p, u64(NET_VERSION), 1)
}
@(private = "file")
is_head :: proc(p: ^Pack, k: Kind) -> bool {
	kind, version := get_u(p, 1), get_u(p, 1)
	return !p.bad && kind == u64(k) && version == u64(NET_VERSION)
}
// Every letter of every version begins with what it is, and which version wrote it.
@(private = "file")
other_version :: proc(data: []u8) -> bool {return len(data) > 1 && data[1] != NET_VERSION}
@(private = "file")
whole :: proc(p: Pack) -> bool {return !p.bad && p.at == len(p.data)}

welcome_pack :: proc(buf: []u8, l: Welcome_Letter) -> []u8 {
	p := Pack{data = buf}
	head(&p, .Welcome)
	put_u(&p, u64(l.seat), 1)
	put_u(&p, l.seed, 8)
	return buf[:p.at]
}
welcome_unpack :: proc(data: []u8) -> (l: Welcome_Letter, ok: bool) {
	p := Pack{data = data}
	if !is_head(&p, .Welcome) do return
	l.seat = int(get_u(&p, 1))
	l.seed = get_u(&p, 8)
	return l, whole(p) && l.seat < SEATS
}

hello_pack :: proc(buf: []u8) -> []u8 {
	p := Pack{data = buf}
	head(&p, .Hello)
	return buf[:p.at]
}
hello_unpack :: proc(data: []u8) -> bool {
	p := Pack{data = data}
	return is_head(&p, .Hello) && whole(p)
}

wants_pack :: proc(buf: []u8, l: Wants_Letter) -> []u8 {
	p := Pack{data = buf}
	head(&p, .Wants)
	put_u(&p, u64(l.tick), 4)
	put_u(&p, u64(l.count), 1)
	for i in 0 ..< l.count do put_wants(&p, l.wants[i])
	return buf[:p.at]
}
wants_unpack :: proc(data: []u8) -> (l: Wants_Letter, ok: bool) {
	p := Pack{data = data}
	if !is_head(&p, .Wants) do return
	l.tick = get_tick(&p)
	l.count = int(get_u(&p, 1))
	if p.bad || l.count < 1 || l.count > WANTS_AGAIN || l.tick - l.count + 1 < 0 do return
	for i in 0 ..< l.count do l.wants[i] = get_wants(&p)
	return l, whole(p)
}

// 680 bytes with eight kids and four loose things.
world_pack :: proc(buf: []u8, l: World_Letter) -> []u8 {
	p := Pack{data = buf}
	head(&p, .World)
	put_u(&p, u64(l.tick), 4)
	on: u64
	for s, i in l.seats do if s.on do on |= 1 << uint(i)
	put_u(&p, on, 1)
	put_u(&p, u64(l.loose_n), 1)
	for s, i in l.seats do if s.on {
		put_u(&p, u64(s.bot ? 1 : 0) | u64(l.heard[i].ok ? 2 : 0) | u64(s.mode) << 2 | u64(s.hue) << 4, 1)
		put_u(&p, u64(u16(l.heard[i].tick)), 2)
		put_wants(&p, s.wants)
		put_small(&p, s.since, STEP_SINCE)
		put_small(&p, s.sore, STEP_SORE)
		put_u(&p, u64(clamp(s.score, 0, 65535)), 2)
		put_small(&p, s.hurt, STEP_BLOW)
		put_small(&p, s.struck, STEP_BLOW)
		put_motion(&p, s.body)
		put_motion(&p, s.club)
	}
	for i in 0 ..< l.loose_n do put_motion(&p, l.loose[i])
	return buf[:p.at]
}
world_unpack :: proc(data: []u8) -> (l: World_Letter, ok: bool) {
	p := Pack{data = data}
	if !is_head(&p, .World) do return
	l.tick = get_tick(&p)
	on := get_u(&p, 1)
	l.loose_n = int(get_u(&p, 1))
	if p.bad || l.tick < 1 || l.loose_n > NET_LOOSE_MOST do return
	for &s, i in l.seats do if on & (1 << uint(i)) != 0 {
		flags := get_u(&p, 1)
		s.on, s.bot, l.heard[i].ok = true, flags & 1 != 0, flags & 2 != 0
		s.mode = Kid_Mode(flags >> 2 & 3) // there are four
		s.hue = int(flags >> 4)
		if s.hue >= HUES do return
		l.heard[i].tick = int(get_u(&p, 2))
		s.wants = get_wants(&p)
		s.since = get_small(&p, STEP_SINCE)
		s.sore = get_small(&p, STEP_SORE)
		s.score = int(get_u(&p, 2))
		s.hurt = get_small(&p, STEP_BLOW)
		s.struck = get_small(&p, STEP_BLOW)
		s.body = get_motion(&p)
		s.club = get_motion(&p)
		if p.bad do return
	}
	for i in 0 ..< l.loose_n do l.loose[i] = get_motion(&p)
	return l, whole(p)
}
