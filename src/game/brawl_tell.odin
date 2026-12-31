package game

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:mem"
import "core:strings"

import "prowess:world"

// The brawl for those who do not look at it: what `state` says in a play and in the browser's console, and what can be asked for with `expect`.
//
//     noodle.sore     .x .y .z .out .speed .fall .mode .since .sore .score .seat .bot .hurt .struck .yaw .hand_x .hand_y .ball
//     me.x            the same of the one whose eyes these are
//     net.guests      at the host. .bad: letters that were none
//     net.late        at the host: so many ticks the wants of the slowest guest are held back
//     net.owed        at a guest: metres that he still has to be put right by, all kids together
//     net.age         at a guest: ticks since the host was heard
//
// mode: 0 up, 1 dizzy, 2 wet, 3 falling

@(private = "file")
name_of :: proc(hue: int) -> string {return strings.to_lower(NAMES[hue], context.temp_allocator)}

brawl_ask :: proc(w: ^world.World, what: string) -> (v: f32, ok: bool) {
	who, _, part := strings.partition(what, ".")
	if part == "" do return
	b, n := &brawl, &net_game
	if who == "net" {
		switch part {
		case "guests": for g in n.guests do if g.peer != 0 do v += 1
		case "bad": v = f32(n.bad)
		case "late": for g in n.guests do if g.peer != 0 do v = max(v, f32(g.late - (w.tick - g.newest)))
		case "owed": for o in n.owed do v += linalg.length(o[0].at)
		case "age": v = f32(w.tick - n.told)
		case: return
		}
		return v, true
	}
	i := who == "me" ? b.me : -1
	if i < 0 do for k, at in b.kids do if k.on && name_of(k.hue) == who do i = at
	if i < 0 do return
	k := &b.kids[i]
	s := seat_get(w, i)
	switch part {
	case "x": v = s.body.at.x
	case "y": v = s.body.at.y
	case "z": v = s.body.at.z
	case "out": v = linalg.length(s.body.at.xz)
	case "speed": v = linalg.length(s.body.v)
	case "fall": v = -s.body.v.y
	case "mode": v = f32(int(s.mode))
	case "since": v = s.since
	case "sore": v = s.sore
	case "score": v = f32(s.score)
	case "seat": v = f32(i)
	case "bot": v = s.bot ? 1 : 0
	case "hurt": v = s.hurt
	case "struck": v = s.struck
	case "yaw": v = math.to_degrees(s.wants.yaw)
	case "hand_x": v = s.wants.cursor.x
	case "hand_y": v = s.wants.cursor.y
	case "ball":
		c := world.get(w, k.club_id)
		v = linalg.length(world.speed_at(c, c.at + linalg.mul(c.rot, world.Vec3{0, CLUB_FAR, 0})) - s.body.v)
	case: return
	}
	return v, true
}

brawl_say :: proc(w: ^world.World, out: ^strings.Builder) {
	b, n := &brawl, &net_game
	MODES := [Kid_Mode]string{.Up = "up", .Dizzy = "dizzy", .Wet = "wet", .Falling = "falling"}
	fmt.sbprintfln(out, "  %v, %s, %d blows, %d splashes", b.role, b.true_ ? "this world is true" : "the host's world is true", b.blows, b.splashes)
	for &k, i in b.kids do if k.on {
		s := seat_get(w, i)
		fmt.sbprintf(out, "  seat %d %-8s %-4s %-7s %4.1f s  sore %.2f  score %d  at %5.2f %5.2f %5.2f, %4.1f m/s  hand %5.2f %5.2f  ", i, name_of(k.hue), i == b.me ? "me" : k.bot ? "bot" : "", MODES[s.mode], s.since, s.sore, s.score, s.body.at.x, s.body.at.y, s.body.at.z, linalg.length(s.body.v), s.wants.cursor.x, s.wants.cursor.y)
		for a in s.wants.held do fmt.sbprintf(out, " %v", a)
		if k.hurt < 9 do fmt.sbprintf(out, "  struck %.1f s ago%s", k.hurt, k.by >= 0 ? fmt.tprintf(" by %s", name_of(b.kids[k.by].hue)) : "")
		fmt.sbprintln(out)
	}
	switch b.role {
	case .Alone:
	case .Host:
		for g in n.guests do if g.peer != 0 do fmt.sbprintfln(out, "  guest %d on seat %d: wants up to his tick %d, taken %d ticks later than they came, %d missed", g.peer, g.seat, g.newest, g.late - (w.tick - g.heard) - (g.heard - g.newest), g.missed)
	case .Guest:
		owed, _ := brawl_ask(w, "net.owed")
		fmt.sbprintfln(out, "  the host was at his tick %d, %d of ours ago; %.3f m still to be put right", n.heard, w.tick - n.told, owed)
	}
	if n.bad > 0 do fmt.sbprintfln(out, "  %d letters that were none", n.bad)
}

brawl_own :: proc(n: int) -> []u8 {
	switch n {
	case 0: return mem.ptr_to_bytes(&brawl)
	case 1: return mem.ptr_to_bytes(&net_game)
	}
	return nil
}
