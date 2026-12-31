package game

import "core:math"
import "core:math/linalg"

import "prowess:sea"
import s "prowess:shape"
import "prowess:world"

// The brawl. Kids on an island hit each other into the sea with buoys on a stick.
//
// Everything a kid does follows from the wants in his seat: which keys, where he looks, and where in the picture his hand is to be. Those of the
// one at this screen come from w.input, those of a bot from brawl_bot.odin, and those of somebody far away from brawl_net.odin; from there on
// all are alike. The body is Box3D's: a capsule that a spring keeps upright, pushed about at will, and a cudgel that hangs on a spring in his hand.
//
// brawl.true_ says whether this world is the one that counts. In one that does not, kids walk, swing and bump all the same, so that it
// looks right until the host has spoken, but nobody is knocked over, scores, drowns or comes back by himself.

brawl_scene := world.Scene {
	name  = "brawl",
	about = "kids with buoys on sticks knock each other off an island: flip the mouse to swing",
	begin = brawl_begin,
	tick  = brawl_tick,
	pose  = brawl_pose,
	draw  = brawl_draw,
	tell  = brawl_say,
	ask   = brawl_ask,
	own   = brawl_own,
	grabs = true,
}

// The cursor
RIM :: f32(0.45) // how far from the middle the hand goes, in halves of the picture's height. Past that it is the view that turns
RIM_SOFT :: f32(0.385) // and from here on more and more of it
FOG :: RIM - RIM_SOFT // the cursor on the screen is so big: when it touches the rim that one sees, the view begins to turn, and not before
FLICK :: [2]f32{4, 9} // halves of the height a second: from where on a move of the mouse is more and more a blow, and turns the view no more
FLICK_LONG :: [2]f32{0.14, 0.28} // s: but who pushes on for so long wants to turn round after all
OWED_MOST :: f32(1.5) // halves of the height
IDLE :: f32(0.6) // s without a move of the mouse, and the cursor begins to drift back to the middle
FOV :: f32(1.2) // rad, up and down
PITCH_MOST :: f32(1.15) // rad

// The kid
EYE :: f32(1.15) // m over his feet
KID_KG :: f32(35)
KID_R :: f32(0.26) // m
BODY_TALL :: f32(1.40) // m
KID_SOAKS :: f32(0.20) // the capsule is wider than the kid in it: only so much of it does the water lift
WALK :: f32(4.5) // m/s
WALK_PUSH :: f32(45) // m/s2, the hardest his feet can do
AIR_PUSH :: f32(7) // and in the air
JUMP :: f32(4.65) // m/s: one metre high

// The cudgel, from where the hand is: its handle runs along y
CLUB_FAR :: f32(0.82) // m to the middle of the ball
CLUB_BALL :: f32(0.20) // m, its radius

// The blow
BLOW_LEAST :: f32(2.5) // m/s, toward each other. Less than that is only a nudge
BLOW_SWUNG :: f32(5) // m/s, of the cudgel past its own kid. Less, and he only ran into somebody
BLOW_MOST :: f32(13) // more does not count
BLOW_AGAIN :: f32(0.6) // s until the same cudgel can strike the same kid again
SAFE :: f32(1) // s after he has landed
SAFE_UP :: f32(0.8) // s after he got up
SAFE_NEW :: f32(4) // s after somebody who has just come touched a key or the mouse for the first time
WET :: f32(2) // s of waving
CREDIT :: f32(6) // s: who struck him that long before he fell in gets the point

Kid :: struct {
	using seat: Seat,
	body_id:    world.Id,
	club_id:    world.Id,
	grip:       world.Grip,
	doll:       Doll,
	hand:       world.Vec3, // from his chest, as he looks: right, up, forward
	heat:       f32, // 0..1: how much he is swinging just now
	was:        world.Vec2, // his cursor a tick ago
	air:        f32, // s since he stood on something
	up:         world.Vec3, // and what was up there
	hop:        f32, // s since he jumped
	taunt:      f32, // s into it, 0 if he does not
	limp:       f32, // s that he is to stay down
	safe:       f32, // s that nothing can hurt him
	awake:      bool, // has wanted something. Until then he reads what the keys are, and is left alone
	by:         int, // who struck him last, -1 for nobody
	after:      [SEATS]f32, // s since the cudgel of that one struck him
	club_v:     world.Vec3, // of the cudgel, before Box3D had its say
	club_spin:  world.Vec3,
	seen_mode:  Kid_Mode, // what was already told on the screen
	seen_hurt:  f32,
	brain:      Brain,
}

Pop :: struct { // a word that jumps out of the picture
	text:  string,
	at:    world.Vec3,
	mine:  bool, // in the middle of the picture, and not there
	size:  f32,
	age:   f32, // s
	color: [4]f32,
}

Brawl :: struct {
	kids:     [SEATS]Kid,
	me:       int, // whose eyes these are, -1 for nobody's. Whoever changes it need do no more
	me_was:   int,
	true_:    bool, // this world is the one that counts
	role:     world.Role, // what this machine is to the others, as far as the brawl has heard
	rang:     [SEATS][SEATS]int, // the tick in which the cudgel of the first met the second here, whoever is right about it
	practice: bool, // the one bot there is does not strike back
	cursor:   world.Vec2,
	still:    f32, // s since the mouse moved
	rush:     f32, // how fast it goes, halves of the height a second, over some ticks: it comes once a picture, and not once a tick
	pushed:   f32, // s that it has been going outward past the rim in one go
	owed:     world.Vec2, // what flicks did not turn the view by, a moment ago
	quick:    f32, // so many times as far as the hand goes: the wheel sets it
	quick_at: int, // the tick when it last did
	played:   f32, // s since I first wanted something
	yaw:      f32,
	pitch:    f32,
	lean:     world.Vec3, // which way is up for the eye: follows his body, late and not all the way
	loose:    [LOOSE]Loose,
	crown:    int, // who leads, -1 for nobody
	pops:     [8]Pop,
	next_pop: int,
	blows:    int, // so far. For the plays
	splashes: int,
	swing:    f32, // m/s, the fastest my cudgel was in the last while
	stuck:    f32, // s, the longest that anybody was off his feet so far
	far:      f32, // m, the farthest from the middle that anybody was
	apart:    f32, // m, the farthest that a fist was from the end of its sleeve
}

brawl: Brawl
net_game: Net_Game

// How brawl_net.odin gets at the seats.
NET_HOOKS :: Net_Hooks {
	join        = seat_join,
	leave       = seat_leave,
	get         = seat_get,
	put         = seat_put,
	know        = seat_know,
	nudge       = seat_nudge,
	loose_count = loose_count,
	loose_get   = loose_get,
	loose_put   = loose_put,
	loose_nudge = loose_nudge,
	me          = seat_mine,
}

// What they are called. The colour of a name, and of a buoy, is that of the coat
@(rodata)
NAMES := [HUES]string{"BONGO", "PICKLE", "WAFFLE", "NOODLE", "TURNIP", "BISCUIT", "MUFFIN", "GOBLIN"}

// Of his buoy, and of his name: that of his coat. Only the brown one has a red buoy, as it ought to be, and the white one goes by his cap.
hue_light :: proc(hue: int) -> world.Vec3 {
	h := KID_HUES[hue]
	return kid_light(hue == 0 ? 0xC8281C : hue == 7 ? h.cap : h.coat)
}

@(private = "file")
kid_shape, club_shape: s.Shape
@(private = "file")
buoy, cloth: s.Material_Id

@(private = "file")
shapes :: proc() {
	if kid_shape != 0 do return
	tall := BODY_TALL - 2 * KID_R
	volume := math.PI * KID_R * KID_R * (tall + KID_R * 4 / 3)
	cloth = s.material({name = "kid", color = {0.6, 0.5, 0.4}, rough = 0.9, density = KID_KG / volume, bounce = 0.15, friction = 0.5, roll = 0.004, pitch = 95, ring = 0.07})
	kid_shape = s.paint(s.capsule({0, KID_R, 0}, {0, BODY_TALL - KID_R, 0}, KID_R), cloth)

	// Red as the one in the ocean, or whatever colour is in look. White where it was painted twice, and scuffed where it met heads
	buoy = s.material({name = "buoy", color = {0.62, 0.030, 0.018}, rough = 0.32, density = 95, bounce = 0.45, friction = 0.35, roll = 0.0005, pitch = 120, ring = 0.22, code = `
  let q = p - vec3f(0.0, 0.82, 0.0);
  let w = 0.004 + grain;
  m.color = mix(look.rgb, vec3f(0.80, 0.79, 0.74), smoothstep(0.058 + w, 0.058 - w, abs(q.y)));
  let scuff = smoothstep(0.62, 0.80, noise(q * 13.0) * 0.6 + noise(q * vec3f(60.0, 25.0, 60.0)) * 0.4);
  m.color = mix(m.color, m.color * 0.45 + 0.10, scuff * 0.7);
  m.rough = mix(0.28, 0.8, scuff);`})
	ash := s.material({name = "ash", color = {0.50, 0.33, 0.17}, other = {0.36, 0.22, 0.10}, pattern = .Speckle, scale = 0.02, rough = 0.5, density = 600, bounce = 0.3, friction = 0.4, roll = 0.0005, pitch = 230, ring = 0.15})
	rope := s.material({name = "rope", color = {0.62, 0.50, 0.32}, rough = 0.95, density = 500, bounce = 0.1, friction = 0.7, roll = 0.001, pitch = 90, ring = 0.03, code = `
  m.color *= 0.55 + 0.45 * smoothstep(-0.6, 0.6, sin((p.y + atan2(p.z, p.x) * 0.0032) * 314.0) + (1.0 - smoothstep(0.001, 0.006, grain)) - 1.0);`})
	white := s.material({name = "buoy white", color = {0.80, 0.80, 0.76}, rough = 0.3, density = 300, bounce = 0.4, friction = 0.4, roll = 0.0005, pitch = 170, ring = 0.2})
	club_shape = s.join(
		s.paint(s.move(s.sphere(CLUB_BALL), {0, CLUB_FAR, 0}), buoy),
		s.paint(s.capsule({0, -0.10, 0}, {0, CLUB_FAR - CLUB_BALL, 0}, 0.024), ash),
		s.paint(s.capsule({0, -0.09, 0}, {0, 0.10, 0}, 0.031), rope),
		s.paint(s.move(s.cone(0.032, 0.075, 0.035), {0, CLUB_FAR - CLUB_BALL - 0.015, 0}), white),
		s.paint(s.move(s.sphere(0.042), {0, CLUB_FAR + CLUB_BALL + 0.022, 0}), s.LAMP),
	)
}

@(private = "file")
brawl_begin :: proc(w: ^world.World) {
	shapes()
	kid_make()
	w.hand.off = true
	brawl = {me = -1, me_was = -1, crown = -1, true_ = true, lean = {0, 1, 0}, quick = 1, quick_at = -999, role = role_of(w)}
	net_game.no_bots = false
	net_begin(&net_game, NET_HOOKS, brawl.role)
	brawl.loose = island_put(w)
	w.view = {at = {0, 3.2, 0}, yaw = 0.5, pitch = 0.25, far = 11, fov = 0.9}
	seats_fill(w)
	eyes()
	tell_of(w)
}

@(private = "file")
role_of :: proc(w: ^world.World) -> world.Role {return w.wire == nil ? .Alone : w.wire.role}

// The first who are there. A guest's island is empty until the host has told him who is on it.
@(private = "file")
seats_fill :: proc(w: ^world.World) {
	brawl.true_ = brawl.role != .Guest
	if !brawl.true_ do return
	brawl.me = seat_join(w, 0, false)
	bots(w, &net_game)
}

// Who we are to the others is often only known when the scene has long begun. Whoever turns out to be the host goes on with the game he has;
// for a guest it was all a dream.
@(private = "file")
role_hear :: proc(w: ^world.World) {
	b := &brawl
	role := role_of(w)
	if role == b.role do return
	b.role = role
	if (role == .Guest) == !b.true_ do return
	for i in 0 ..< SEATS do seat_leave(w, i)
	b.me, b.practice, b.crown, b.pops = -1, false, -1, {}
	seats_fill(w)
}

// Nobody else is here: no net, or no guest yet.
@(private = "file")
alone :: proc() -> bool {
	if brawl.role == .Guest do return false
	for g in net_game.guests do if g.peer != 0 do return false
	return true
}

// Somebody else's eyes, from now on: they look where he looks.
@(private = "file")
eyes :: proc() {
	b := &brawl
	if b.me >= 0 && !b.kids[b.me].on do b.me = -1
	if b.me == b.me_was do return
	b.me_was = b.me
	b.cursor, b.lean, b.still = {}, {0, 1, 0}, 0
	if b.me >= 0 do b.yaw, b.pitch = b.kids[b.me].wants.yaw, b.kids[b.me].wants.pitch
	else do b.yaw, b.pitch = 0.5, 0
}

// The first hue that nobody wears.
free_hue :: proc() -> int {
	for h in 0 ..< HUES {
		worn := false
		for &k in brawl.kids do if k.on && k.hue == h do worn = true
		if !worn do return h
	}
	return 0
}

// ---- seats

// A new kid. A person takes the place of a bot if there is no other. -1: it is full.
seat_join :: proc(w: ^world.World, hue: int, bot: bool) -> int {
	at := -1
	for &k, i in brawl.kids do if !k.on && at < 0 do at = i
	if at < 0 && !bot do for &k, i in brawl.kids do if k.bot && at < 0 {
		seat_leave(w, i)
		at = i
	}
	if at < 0 do return -1
	kid_new(w, at, hue, bot)
	kid_home(w, at, 0)
	return at
}

seat_leave :: proc(w: ^world.World, i: int) {
	k := &brawl.kids[i]
	if !k.on do return
	kid_take(w, &k.doll)
	world.grip_take(w, &k.grip)
	world.take(w, k.club_id)
	world.take(w, k.body_id)
	k^ = {by = -1}
	for &o in brawl.kids {
		if o.by == i do o.by = -1
		o.after[i] = 9
	}
	if brawl.crown == i do brawl.crown = -1
}

seat_get :: proc(w: ^world.World, i: int) -> Seat {
	k := &brawl.kids[i]
	if k.on do k.body, k.club = motion_of(world.get(w, k.body_id)), motion_of(world.get(w, k.club_id))
	return k.seat
}

// All of it, at once. Joins or leaves if that is what has changed.
seat_put :: proc(w: ^world.World, i: int, to: Seat) {
	k := &brawl.kids[i]
	if k.on && (!to.on || k.hue != to.hue || k.bot != to.bot) do seat_leave(w, i)
	if !to.on do return
	if !k.on do kid_new(w, i, to.hue, to.bot)
	k.seat = to
	motion_put(world.get(w, k.body_id), to.body)
	motion_put(world.get(w, k.club_id), to.club)
	// the hand is where the handle is
	r, u, f := looks(to.wants)
	d := to.club.at - chest(to.body.at, to.body.rot)
	k.hand = {s.dot(d, r), s.dot(d, u), s.dot(d, f)}
}

// All of it but where they are and how they go: that is for seat_nudge. seat_put would open and close his hand every time.
seat_know :: proc(w: ^world.World, i: int, to: Seat) {
	if k := &brawl.kids[i]; k.on do k.seat = to
}

@(private = "file")
seat_mine :: proc(w: ^world.World, i: int, yaw: f32) {
	brawl.me, brawl.yaw, brawl.pitch, brawl.cursor = i, yaw, 0, {}
}

// Adds to where they are and how they go; rot is a turn that comes from the left. For who is told a little at a time where they ought to be.
seat_nudge :: proc(w: ^world.World, i: int, body, club: Motion) {
	k := &brawl.kids[i]
	if !k.on do return
	motion_nudge(world.get(w, k.body_id), body)
	motion_nudge(world.get(w, k.club_id), club)
}

loose_count :: proc() -> int {return LOOSE}
loose_get :: proc(w: ^world.World, i: int) -> Motion {return motion_of(world.get(w, brawl.loose[i].id))}
loose_put :: proc(w: ^world.World, i: int, to: Motion) {motion_put(world.get(w, brawl.loose[i].id), to)}
loose_nudge :: proc(w: ^world.World, i: int, by: Motion) {motion_nudge(world.get(w, brawl.loose[i].id), by)}

@(private = "file")
motion_of :: proc(t: ^world.Thing) -> Motion {
	if t == nil do return {rot = 1}
	return {t.at, world.speed(t), t.rot, world.spin(t)}
}
@(private = "file")
motion_put :: proc(t: ^world.Thing, m: Motion) {
	if t != nil do world.set_motion(t, m.at, m.rot == 0 ? 1 : m.rot, m.v, m.spin)
}
@(private = "file")
motion_nudge :: proc(t: ^world.Thing, m: Motion) {
	if t != nil do world.set_motion(t, t.at + m.at, m.rot == 0 ? t.rot : linalg.normalize(m.rot * t.rot), world.speed(t) + m.v, world.spin(t) + m.spin)
}

@(private = "file")
kid_new :: proc(w: ^world.World, i, hue: int, bot: bool) {
	k := &brawl.kids[i]
	worn := clamp(hue, 0, HUES - 1)
	k^ = {seat = {on = true, bot = bot, hue = worn, since = 9, hurt = 99, struck = 99}, by = -1, up = {0, 1, 0}, seen_hurt = 99}
	for &a in k.after do a = 9
	mine := -i32(i + 1) // he does not trip over his own cudgel
	k.body_id = world.put(w, {name = "body", shape = kid_shape, moves = true, unseen = true, group = mine, at = {0, 20 + 3 * f32(i), 0}})
	k.club_id = world.put(w, {name = "cudgel", shape = club_shape, moves = true, group = mine, at = {0, 21 + 3 * f32(i), 0}})
	world.get(w, k.club_id).look.rgb = hue_light(worn)
	k.grip = world.grip_make(w, k.body_id, k.club_id)
	k.doll = kid_put(w, worn)
}

// To a place where nobody is, so high over it. He looks to the middle.
@(private = "file")
kid_home :: proc(w: ^world.World, i: int, high: f32) {
	best: world.Vec3
	most := f32(-1)
	for _ in 0 ..< 12 {
		a, r := world.chance(w, 0, math.TAU), world.chance(w, 1.2, 3.4)
		p := world.Vec3{r * math.cos(a), 0, r * math.sin(a)}
		p.y = ground(p.x, p.z)
		room := world.nearest(w, p + {0, 0.9, 0}, 0.55)
		if room < 0.4 do continue // that is where a rock stands
		least := f32(9)
		for &o, n in brawl.kids do if o.on && n != i {
			d := world.get(w, o.body_id).at - p
			least = min(least, math.sqrt(d.x * d.x + d.z * d.z))
		}
		if least > most do best, most = p, least
	}
	if most < 0 do best = {0, ground(0, 0), 0}
	kid_stand(w, i, best + {0, high, 0}, math.atan2(best.x, best.z))
}

@(private = "file")
kid_stand :: proc(w: ^world.World, i: int, at: world.Vec3, yaw: f32) {
	k := &brawl.kids[i]
	k.wants.yaw, k.wants.pitch, k.wants.cursor, k.was = yaw, 0, {}, {}
	if i == brawl.me do brawl.yaw, brawl.pitch, brawl.cursor, brawl.lean = yaw, 0, {}, {0, 1, 0}
	k.hand = REST
	k.by, k.air = -1, 0
	r, u, f := looks(k.wants)
	world.move_to(world.get(w, k.body_id), at, about_y(yaw))
	hold := chest(at, about_y(yaw)) + r * REST.x + u * REST.y + f * REST.z
	world.move_to(world.get(w, k.club_id), hold, club_way(k, r, u, f))
}

// ---- a tick

@(private = "file")
brawl_tick :: proc(w: ^world.World) {
	b := &brawl
	role_hear(w)
	net_hear(w, &net_game)
	defer net_tell(w, &net_game)
	if !alone() do b.practice = false // somebody has come in the middle of it: the one who held still is a bot like all others from now on
	eyes()
	if world.pressed(w, .Reset) && alone() do practice(w, !b.practice)
	if world.pressed(w, .Bots) && b.true_ {
		net_game.no_bots = b.practice || !net_game.no_bots
		b.practice = false
		bots(w, &net_game)
		pop_up({text = net_game.no_bots ? "no more bots" : "bots are back", mine = true, size = 0.07, color = {1, 1, 1, 0.9}})
	}
	look_about(w)
	for &k in b.kids do if k.on && !k.bot && !k.awake do k.awake, k.safe = k.wants.held != {} || k.wants.cursor != {}, SAFE_NEW
	if b.me >= 0 && b.kids[b.me].awake do b.played += world.DT
	if b.true_ do for &k, i in b.kids do if k.on && k.bot {
		if b.practice do bot_spar(w, i)
		else do bot_think(w, i)
	}
	for &k in b.kids do if k.on {
		k.since += world.DT
		k.hurt = min(k.hurt + world.DT, 99)
		k.struck = min(k.struck + world.DT, 99)
		k.safe -= world.DT
		for &a in k.after do a = min(a + world.DT, 9)
	}
	if b.true_ {
		judge(w)
		for &k, i in b.kids do if k.on do fate(w, i, &k)
		loose_step(w, b.loose[:])
	}
	for &k in b.kids do if k.on do kid_move(w, &k)
	lead()
	tell_of(w)
}

// Alone with somebody who comes and holds still: to learn how to swing.
@(private = "file")
practice :: proc(w: ^world.World, on: bool) {
	b := &brawl
	b.practice = on
	for &k, i in b.kids do if k.on && i != b.me do seat_leave(w, i)
	for &k in b.kids do k.score, k.sore = 0, 0
	if b.me < 0 do return
	if !on {
		bots(w, &net_game)
		return
	}
	n := seat_join(w, free_hue(), true)
	kid_stand(w, b.me, {0, ground(0, -1), -1}, 0)
	kid_stand(w, n, {0, ground(0, -1 - SPAR), -1 - SPAR}, math.PI)
}

// The mouse. In the middle of the picture it moves the hand; what would take the hand farther than the rim turns the view, by as much as the
// picture moves under a cursor. Between the two is a soft border, where it does some of each.
//
// A flick goes far past the rim, and means the cudgel: whoever swings wants to see whom he hits. So a fast mouse turns the view hardly at all, and
// what it does not turn is soon forgotten. Only if it goes on and on in one direction he wants to turn round, and then he is helped to it.
@(private = "file")
look_about :: proc(w: ^world.World) {
	b := &brawl
	if b.me < 0 {
		b.yaw += 0.03 * world.DT // nobody is at home: round the island, slowly
		return
	}
	k := &b.kids[b.me]
	if zoom := w.input.zoom; zoom != 0 do b.quick, b.quick_at = clamp(b.quick * math.pow(f32(1.1), zoom), 0.3, 4), w.tick
	d := world.slide(w) * b.quick
	gap := b.still + world.DT // since it last moved
	b.still = d == {} ? gap : 0
	b.rush += (s.length2(d) / world.DT - b.rush) * (1 - math.exp(-world.DT / 0.02))
	turned: world.Vec2
	outward := false
	if d != {} {
		to := b.cursor + d
		far := s.length2(to)
		if near := s.length2(b.cursor); far > near && far > RIM_SOFT {
			// The nearer to the rim, the less of the way outward is for the hand. In one go or in many, it comes to the same
			near = max(near, RIM_SOFT)
			keep := RIM - (RIM - near) * math.exp((near - far) / (RIM - RIM_SOFT))
			turned = to * ((far - keep) / far)
			to -= turned
			outward = true
		}
		b.pushed = outward && gap < 0.05 ? b.pushed + gap : 0
		b.cursor = to
	} else if b.still > IDLE && !world.down(w, .Grab) {
		b.cursor *= 1 - 1.6 * world.DT
	}
	flick, long := math.smoothstep(FLICK.x, FLICK.y, b.rush), math.smoothstep(FLICK_LONG.x, FLICK_LONG.y, b.pushed)
	kept := turned
	turned *= math.lerp(1 - 0.92 * flick, 1 + 0.5 * flick, long)
	if l := s.length2(b.owed); l > 0.001 { // the way back from a flick does not turn it either, or every blow would leave the view a little farther round
		n := b.owed / l
		back := clamp(-(turned.x * n.x + turned.y * n.y), 0, l) * (1 - long)
		turned += n * back
		b.owed -= n * back
	}
	if long < 0.5 do b.owed += kept * 0.92 * flick
	if l := s.length2(b.owed); l > OWED_MOST do b.owed *= OWED_MOST / l
	b.owed *= 1 - world.DT / 1.2
	// He looks up again by himself while he walks, or does nothing
	if way := w.input.held & {.Left, .Right, .Forth, .Back}; way != {} && b.still > 0.1 || b.still > IDLE do b.pitch *= 1 - 0.7 * world.DT
	half := math.tan(FOV / 2)
	b.yaw -= turned.x * half
	b.pitch = clamp(b.pitch - turned.y * half, -PITCH_MOST, PITCH_MOST)
	b.yaw += w.input.turn.x // whoever has no use for a mouse, or plays by a play
	b.pitch = clamp(b.pitch + w.input.turn.y, -PITCH_MOST, PITCH_MOST)
	k.wants = {w.input.held & {.Grab, .Left, .Right, .Forth, .Back, .Jump, .Use}, b.yaw, b.pitch, b.cursor}
}

// Right, up and forward for who looks there.
@(private = "file")
looks :: proc(a: Wants) -> (r, u, f: world.Vec3) {
	e := world.eye({yaw = a.yaw, pitch = a.pitch, fov = FOV})
	return e.right, e.up, e.fwd
}

@(private = "file")
chest :: proc(at: world.Vec3, rot: world.Quat) -> world.Vec3 {return at + s.rotate(rot, {0, 0.98, 0})}

REST :: world.Vec3{0.30, -0.12, 0.46} // m from the chest: where the hand is when it does nothing

// Where the hand wants to be, from the chest.
@(private = "file")
reach :: proc(k: ^Kid) -> world.Vec3 {
	c := k.wants.cursor / RIM
	far: f32 = .Grab in k.wants.held ? 0.74 : 0.50
	to := REST + world.Vec3{c.x * 0.44 - 0.12 * k.heat, c.y * 0.50 + 0.02 * k.heat, (far - REST.z) + 0.16 * k.heat}
	if l := s.length(to); l > 0.95 do to *= 0.95 / l
	return to
}

// Where the ball of it wants to be, from the hand. At rest it is up and out of sight on the right; whoever swings holds it out before him, and
// it points to where his cursor is.
@(private = "file")
club_way :: proc(k: ^Kid, r, u, f: world.Vec3) -> world.Quat {
	c := k.wants.cursor / RIM
	n := min(max(k.heat, s.length2(c) * 0.9), 1)
	d := linalg.lerp(world.Vec3{0.62, 1, 0.22}, world.Vec3{1.15 * c.x, (.Grab in k.wants.held ? 0 : 0.05) + 1.15 * c.y, 1.5}, n)
	return linalg.quaternion_between_two_vector3_f32({0, 1, 0}, linalg.normalize(r * d.x + u * d.y + f * d.z))
}

// What a kid does, from his wants alone. The same on every machine.
@(private = "file")
kid_move :: proc(w: ^world.World, k: ^Kid) {
	t, club := world.get(w, k.body_id), world.get(w, k.club_id)
	if t == nil || club == nil do return
	DT :: world.DT
	able := k.mode == .Up
	k.wants.yaw = finite(k.wants.yaw)
	k.wants.pitch = clamp(finite(k.wants.pitch), -PITCH_MOST, PITCH_MOST)
	if l := s.length2(k.wants.cursor); !(l <= RIM) do k.wants.cursor = l > RIM ? k.wants.cursor * (RIM / l) : {}

	// his feet
	k.hop += DT
	if up, ok := world.footing(t); ok do k.air, k.up = 0, up
	else do k.air += DT
	stands := k.air < 0.10 && k.hop > 0.15
	v := world.speed(t)
	fwd := world.Vec3{-math.sin(k.wants.yaw), 0, -math.cos(k.wants.yaw)}
	side := world.Vec3{-fwd.z, 0, fwd.x}
	held := k.wants.held
	way := fwd * (one(.Forth in held) - one(.Back in held)) + side * (one(.Right in held) - one(.Left in held))
	if l := s.length(way); l > 1 do way /= l
	push: world.Vec3
	if able {
		push = (way * WALK - {v.x, 0, v.z}) * 14
		if !stands && way == {} do push = {}
		most := stands ? WALK_PUSH * balance(k) : AIR_PUSH
		if l := s.length(push); l > most do push *= most / l
		if stands {
			push -= k.up * s.dot(push, k.up) // along the ground
			push += (world.Vec3{0, world.G, 0} - k.up * (world.G * k.up.y)) * balance(k) // and he does not slide down it
		}
		if stands && .Jump in held {
			world.set_speed(t, {v.x, max(v.y, 0) + JUMP, v.z})
			k.hop, k.air = 0, 1
		}
	}
	if able && k.since < 0.7 && k.hop > k.since do push.y -= max(v.y - 0.9, 0) * 40 // to get up is not to jump up
	push.y -= t.wet * (1 - KID_SOAKS) * w.sea.density / (KID_KG / kid_volume()) * world.G
	world.push_all(t, push * KID_KG)
	world.slick(t, able || k.mode == .Falling ? 0.05 : 0.45)

	// his balance: a spring that keeps him upright and turned to where he looks. He leans into where he is going
	lean := s.cross({0, 1, 0}, push * (stands ? 0.006 : 0))
	if l := s.length(lean); l > 0.16 do lean *= 0.16 / l
	upright := linalg.normalize(quaternion(w = 1, x = lean.x / 2, y = 0, z = lean.z / 2)) * about_y(k.wants.yaw)
	switch k.mode {
	case .Up: world.turn_to(t, upright, 2.6, 0.75, 170 * balance(k))
	case .Falling: world.turn_to(t, upright, 2, 0.8, 90)
	case .Wet: world.turn_to(t, upright, 2, 0.7, 120) // or he lies on the water, and nobody sees him wave
	case .Dizzy: world.turn_to(t, t.rot, 0.18, 1, 30) // no spring, only what slows him
	}

	// his hand
	flick := s.length2(k.wants.cursor - k.was)
	k.was = k.wants.cursor
	raised := .Grab in held ? min(k.heat + DT / 0.45, 0.85) : 0 // the button alone brings it forward, but does not throw it
	k.heat = max(min(k.heat * (1 - DT / 0.30) + flick * 2.6, 1), raised)
	if !able do k.heat = 0
	r, u, f := looks(k.wants)
	to := able ? reach(k) : REST
	k.hand += (to - k.hand) * (1 - math.exp(-DT / 0.045))
	at := chest(t.at, t.rot) + r * k.hand.x + u * k.hand.y + f * k.hand.z
	firm := balance(k)
	grab := .Grab in held && able
	hot := k.heat
	world.grip_step(w, &k.grip, {
		at = at,
		rot = club_way(k, r, u, f),
		hz = grab ? 14 : 11,
		pull = (grab ? 2200 : 1500) * (0.35 + 0.65 * firm),
		turn = able ? 1.5 + (grab ? 2.6 : 2.2) * hot : 0.5,
		twist = able ? (55 + (grab ? 360 : 270) * hot) * firm : 5,
		calm = 0.95 - 0.55 * hot,
		back = 0.22,
	})
	k.club_v, k.club_spin = world.speed(club), world.spin(club)

	if k.taunt > 0 do k.taunt = k.taunt > 1.4 || !able ? 0 : k.taunt + DT
	else if able && .Use in held do k.taunt = DT
}

@(private = "file")
kid_volume :: proc() -> f32 {return math.PI * KID_R * KID_R * (BODY_TALL - 2 * KID_R + KID_R * 4 / 3)}
@(private = "file")
one :: proc(is: bool) -> f32 {return is ? 1 : 0}
@(private = "file")
finite :: proc(v: f32) -> f32 {return v - v == 0 ? v : 0}

// 0..1: how firmly he stands. Whoever has just come to is still unsteady.
@(private = "file")
balance :: proc(k: ^Kid) -> f32 {
	return k.mode == .Up ? math.smoothstep(f32(-0.1), 0.45, k.since) : k.mode == .Dizzy ? 0 : 0.5
}

mode_to :: proc(k: ^Kid, m: Kid_Mode) {k.mode, k.since = m, 0}

// Who was struck in the tick before. Box3D has pushed them already, as hard as a ball of that weight does; that is honest, and not much fun. So
// a good blow adds to it, and the more somebody has had, the farther he goes.
@(private = "file")
judge :: proc(w: ^world.World) {
	b := &brawl
	for h in w.hits {
		who, whom := -1, -1
		out := h.way
		for &k, i in b.kids do if k.on {
			if k.club_id == h.a || k.club_id == h.b do who = i
			if k.body_id == h.a || k.body_id == h.b {
				whom = i
				if k.body_id == h.a do out = -h.way
			}
		}
		if who < 0 || whom < 0 || who == whom || h.speed < BLOW_LEAST do continue
		a, k := &b.kids[who], &b.kids[whom]
		if k.mode == .Wet || k.mode == .Falling || k.safe > 0 || k.after[who] < BLOW_AGAIN || a.mode != .Up || (b.practice && a.bot) do continue
		t, club := world.get(w, k.body_id), world.get(w, a.club_id)
		swing := a.club_v + s.cross(a.club_spin, h.at - world.middle(club))
		if s.length(swing - world.speed(world.get(w, a.body_id))) < BLOW_SWUNG do continue
		k.after[who] = 0
		way := out
		if l := s.length(swing); l > 0.5 do way = swing / l * 0.65 + out * 0.35
		way.y = 0
		l := s.length(way)
		if l < 0.05 do way = t.at - world.get(w, a.body_id).at
		way.y = 0
		way = linalg.normalize(way + {1e-4, 0, 0})
		hard := min((h.speed + s.length(swing)) / 2, BLOW_MOST) // one that only grazes him counts for something, too
		fly := (1.7 + 0.20 * hard) * (1 + 1.05 * k.sore) // m/s
		v := world.speed(t)
		world.set_speed(t, {v.x * 0.4, max(v.y, 0) * 0.4, v.z * 0.4} + way * fly + {0, 0.9 + 0.42 * fly, 0})
		over := s.cross({0, 1, 0}, way) * (2.0 + 0.45 * fly) + {0, world.chance(w, -2, 2), 0} // rad/s: head over heels
		world.set_motion(t, t.at, t.rot, world.speed(t), over)
		k.sore = min(k.sore + 0.13 + 0.020 * hard, 3)
		k.limp = clamp(0.25 + 0.11 * fly, 0.4, 1.6)
		mode_to(k, .Dizzy)
		k.hurt, a.struck, k.by = 0, 0, who
		k.taunt = 0
		b.blows += 1
	}
}

// What becomes of him: up again, into the sea, and back from the sky.
@(private = "file")
fate :: proc(w: ^world.World, i: int, k: ^Kid) {
	t := world.get(w, k.body_id)
	if t == nil do return
	mid := world.middle(t)
	out := math.sqrt(mid.x * mid.x + mid.z * mid.z)
	lost := out > 40 || t.at.y < -12
	#partial switch k.mode {
	case .Up, .Dizzy:
		if k.mode == .Dizzy && k.since > k.limp {
			mode_to(k, .Up)
			k.safe = SAFE_UP
		}
		if (t.wet > 0.15 && -ground(mid.x, mid.z) > ISLAND_DEEP) || lost {
			if k.by >= 0 && k.hurt < CREDIT && brawl.kids[k.by].on do brawl.kids[k.by].score += 1
			k.by = -1
			brawl.splashes += 1
			mode_to(k, .Wet)
		}
	case .Wet:
		if k.since > WET || lost {
			k.sore = 0
			kid_home(w, i, 5)
			mode_to(k, .Falling)
		}
	case .Falling:
		if (k.air == 0 && k.since > 0.2) || k.since > 4 {
			mode_to(k, .Up)
			k.since = 0.3 // he lands on his feet
			k.safe = SAFE
		}
	}
}

@(private = "file")
lead :: proc() {
	b := &brawl
	if b.crown >= 0 && !b.kids[b.crown].on do b.crown = -1
	best := b.crown < 0 ? 0 : b.kids[b.crown].score
	if best == 0 do b.crown = -1
	for &k, i in b.kids do if k.on && k.score > best do b.crown, best = i, k.score
}

// ---- what is seen

// The big words, and the numbers for the plays. They come from what changed in the seats, so a guest sees them as well as the host does.
@(private = "file")
tell_of :: proc(w: ^world.World) {
	b := &brawl
	@(static, rodata)
	THUDS := [?]string{"BONK", "BOP", "DONK", "THWACK", "BOINK"}
	red, blue, gold := [4]f32{1, 0.35, 0.22, 1}, [4]f32{0.70, 0.93, 1, 1}, [4]f32{1, 0.86, 0.35, 1}
	total := 0
	for &k, i in b.kids do if k.on {
		at := world.get(w, k.body_id).at + {0, 1.5, 0}
		b.far = max(b.far, s.length(at))
		if k.hurt < k.seen_hurt {
			mine := b.me >= 0 && b.kids[b.me].struck < 0.1 && i != b.me
			word := THUDS[(w.tick + i) % len(THUDS)]
			if i == b.me do pop_up({text = "OUCH!", mine = true, size = 0.13, color = red})
			else do pop_up({text = word, at = at, size = mine ? 0.11 : 0.06, color = mine ? gold : {1, 1, 1, 0.9}})
		}
		if k.mode == .Wet && k.seen_mode != .Wet do pop_up({text = "SPLASH!", at = at, mine = i == b.me, size = i == b.me ? 0.17 : 0.09, color = blue})
		k.seen_hurt, k.seen_mode = k.hurt, k.mode
		total += k.score
		if k.mode != .Up do b.stuck = max(b.stuck, k.since)
	}
	for &p in b.pops do p.age += world.DT
	count := 0
	for k in b.kids do if k.on do count += 1
	world.probe(w, "kids", f32(count))
	world.probe(w, "seat", f32(b.me))
	world.probe(w, "yaw", b.yaw)
	world.probe(w, "pitch", b.pitch)
	world.probe(w, "cursor_x", b.cursor.x)
	world.probe(w, "cursor_y", b.cursor.y)
	world.probe(w, "blows", f32(b.blows))
	world.probe(w, "splashes", f32(b.splashes))
	world.probe(w, "points", f32(total))
	world.probe(w, "down_most", b.stuck)
	world.probe(w, "far_most", b.far)
	if b.me < 0 do return
	me := &b.kids[b.me]
	t, club := world.get(w, me.body_id), world.get(w, me.club_id)
	ball := club.at + s.rotate(club.rot, {0, CLUB_FAR, 0})
	fast := s.length(world.speed_at(club, ball) - world.speed(t))
	b.swing = max(fast, b.swing * (1 - 0.8 * world.DT))
	world.probe(w, "ball", fast)
	world.probe(w, "swing", b.swing)
	world.probe(w, "out", math.sqrt(t.at.x * t.at.x + t.at.z * t.at.z))
	world.probe(w, "mode", f32(int(me.mode)))
	world.probe(w, "score", f32(me.score))
	world.probe(w, "sore", me.sore)
	world.probe(w, "struck", me.struck)
	world.probe(w, "hurt", me.hurt)
	world.probe(w, "upright", s.rotate(t.rot, {0, 1, 0}).y)
}

@(private = "file")
pop_up :: proc(p: Pop) {
	brawl.pops[brawl.next_pop % len(brawl.pops)] = p
	brawl.next_pop += 1
}

// A guest hears from the host that somebody was struck, and here the cudgel may never have touched him. A blow without a sound is none: so it
// counts as one of this tick's meetings, for the ears.
@(private = "file")
ring_out :: proc(w: ^world.World) {
	b := &brawl
	if b.true_ do return
	for h in w.hits {
		who, whom := -1, -1
		for &k, i in b.kids do if k.on {
			if k.club_id == h.a || k.club_id == h.b do who = i
			if k.body_id == h.a || k.body_id == h.b do whom = i
		}
		if who >= 0 && whom >= 0 && h.speed > 1 do b.rang[who][whom] = w.tick
	}
	for n in net_game.news[:net_game.news_n] do if n.what == .Blow && n.by >= 0 {
		a, k := &b.kids[n.by], &b.kids[n.who]
		if !a.on || !k.on || (b.rang[n.by][n.who] > 0 && w.tick - b.rang[n.by][n.who] < world.TICK_HZ / 3) do continue
		t := world.get(w, k.body_id)
		at := world.middle(t)
		append(&w.hits, world.Hit{a = a.club_id, b = k.body_id, at = at, way = s.rotate(t.rot, {0, 0, 1}), speed = 7, of = {buoy, cloth}})
	}
}

@(private = "file")
brawl_pose :: proc(w: ^world.World) {
	b := &brawl
	ring_out(w)
	for &k, i in b.kids do if k.on {
		t, club := world.get(w, k.body_id), world.get(w, k.club_id)
		if t == nil || club == nil do continue
		club.unseen = false
		kid_pose(w, &k.doll, {
			at = t.at,
			rot = t.rot,
			v = world.speed(t),
			yaw = k.wants.yaw,
			pitch = k.wants.pitch,
			hand = club.at,
			grip = club.rot,
			mode = k.mode,
			since = k.since,
			hurt = k.hurt,
			struck = k.struck,
			sore = k.sore,
			ground = k.air < 0.1,
			up = k.up,
			empty = s.length(club.at - chest(t.at, t.rot)) > 1.2, // it got caught somewhere: he lets it go, and it comes after him
			taunt = k.taunt,
			crown = i == b.crown,
			own = i == b.me,
		})
		fore, fist := world.get(w, k.doll.part[.Fore_R]), world.get(w, k.doll.part[.Hand_R])
		b.apart = max(b.apart, s.length(fore.at + s.rotate(fore.rot, {0, KID_ARM * fore.size, 0}) - fist.at))
	}
	world.probe(w, "apart", b.apart)
	if b.me < 0 || !b.kids[b.me].on {
		w.view = {at = {0, 1.6, 0}, yaw = b.yaw, pitch = 0.22, far = 11, fov = 0.9}
		return
	}
	// The eye sits on his neck, and that goes where the body goes; but a head is held level as long as it can be, and nobody wants to be sick
	k := &b.kids[b.me]
	t := world.get(w, k.body_id)
	up := s.rotate(t.rot, {0, 1, 0})
	soft: f32 = k.mode == .Up ? 0.10 : 0.16 // s
	b.lean += (up - b.lean) * (1 - math.exp(-world.DT / soft))
	lean := linalg.normalize(world.Vec3{b.lean.x, max(b.lean.y, 0.45), b.lean.z})
	mid := world.middle(t)
	r, _, f := looks({yaw = b.yaw})
	w.view = {
		at    = mid + lean * (EYE - BODY_TALL / 2) + f * 0.06,
		yaw   = b.yaw,
		pitch = b.pitch + clamp(s.dot(lean, f), -0.8, 0.8) * 0.45,
		roll  = clamp(s.dot(lean, r), -0.8, 0.8) * 0.75,
		fov   = FOV,
	}
	if k.mode == .Wet do w.view.at.y = max(w.view.at.y, sea.height(&w.sea, w.view.at.x, w.view.at.z) + 0.32) // he keeps his nose over it
	// Whoever tumbles gets his own cudgel and sleeves into his eyes, and the inside of a buoy is black
	in_eye :: proc(w: ^world.World, id: world.Id, up, r: f32) -> bool {
		t := world.get(w, id)
		return s.length(t.at + s.rotate(t.rot, {0, up, 0}) - w.view.at) < r
	}
	world.get(w, k.club_id).unseen = in_eye(w, k.club_id, CLUB_FAR, CLUB_BALL + 0.10)
	for p in ([?]Kid_Part{.Upper_L, .Upper_R, .Sleeve_R, .Fore_L, .Fore_R, .Hand_L, .Hand_R}) {
		if in_eye(w, k.doll.part[p], p == .Hand_L || p == .Hand_R ? 0.03 : KID_ARM / 2, 0.21) do world.get(w, k.doll.part[p]).unseen = true
	}
}

@(private = "file")
brawl_draw :: proc(w: ^world.World) {
	b := &brawl
	e := world.eye(w.view)
	// who is who, and how it stands
	line := f32(w.wire == nil ? 0.90 : 0.68) // the page has something to say in that corner
	for &k, i in b.kids do if k.on {
		c := k.hue == 0 ? kid_light(KID_HUES[0].cap) : hue_light(k.hue)
		bright := [4]f32{math.pow(c.r, 0.42), math.pow(c.g, 0.42), math.pow(c.b, 0.42), 1}
		bright.rgb = bright.rgb * 0.75 + 0.25
		x := f32(-1.62)
		world.say(w, {x, line}, 0.040, "%s", NAMES[k.hue], color = bright)
		world.say(w, {x + 0.36, line}, 0.040, "%d", k.score, color = {1, 1, 1, i == b.me ? 1 : 0.8})
		if i == b.crown do world.say(w, {x - 0.075, line}, 0.040, "★", color = {1, 0.82, 0.25, 1})
		else if i == b.me do world.say(w, {x - 0.065, line}, 0.040, "→", color = {1, 1, 1, 0.8})
		line -= 0.068
		if i == b.me || k.mode == .Wet do continue
		if c2, deep := world.seen(e, world.get(w, k.doll.part[.Head]).at + {0, 0.52, 0}); deep > 0.8 && deep < 14 {
			bright.rgb = bright.rgb * 0.6 + 0.4 // it stands before his cap, and that has the same colour
			bright.a = 0.9
			world.say(w, c2, clamp(0.11 / deep, 0.020, 0.04), "%s", NAMES[k.hue], color = bright, mid = true)
		}
	}
	if since := f32(w.tick - b.quick_at) * world.DT; since < 1.5 do world.say(w, {0, -0.62}, 0.036, "mouse %d%%", int(b.quick * 100 + 0.5), color = {1, 1, 1, 0.9 * min((1.5 - since) * 3, 1)}, mid = true)
	for &p in b.pops do if p.text != "" && p.age < 1.1 {
		at, deep := world.seen(e, p.at)
		if p.mine do at = {0, 0.42}
		else if deep <= 0.2 do continue
		// out with a jump, then up and away
		grow := p.age < 0.09 ? p.age / 0.09 * 1.25 : 1 + 0.25 * math.exp(-(p.age - 0.09) * 14)
		c := p.color
		c.a *= clamp((1.1 - p.age) / 0.4, 0, 1)
		world.say(w, at + {0, 0.10 * p.age}, p.size * grow, "%s", p.text, color = c, mid = true)
	}
	if b.me < 0 do return
	// Where the hand may go without turning the view, and where it is. The rim lights up when it is pushed
	near := math.smoothstep(RIM_SOFT - 0.03, RIM_SOFT + 0.03, s.length2(b.cursor))
	world.circle(w, {}, RIM, line = 0.002, soft = 0.012, color = {1, 1, 1, 0.38 + 0.20 * near})
	world.circle(w, b.cursor, FOG, color = {1, 1, 1, 0.55 + 0.15 * near})
	if b.kids[b.me].mode == .Wet do world.say(w, {0, -0.30}, 0.045, "back in a moment", color = {1, 1, 1, 0.8}, mid = true)
	if fade := 1 - clamp(b.played - 12, 0, 1); fade > 0 {
		world.say(w, {0, -0.80}, 0.036, "flip the mouse to swing     hold the button to reach out", color = {1, 1, 1, 0.9 * fade}, mid = true)
		world.say(w, {0, -0.88}, 0.030, alone() ? "W A S D to walk     Space to jump     E to tease     B bots or none     R to practise" : b.true_ ? "W A S D to walk     Space to jump     E to tease     B bots or none" : "W A S D to walk     Space to jump     E to tease", color = {1, 1, 1, 0.75 * fade}, mid = true)
	}
}
