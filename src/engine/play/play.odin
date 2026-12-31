// Plays: tests that are written as a person plays. A play is a small text file. It moves a cursor, presses, waits, and says what ought to be
// true then. It reaches the game through world.Input and by no other way, so whatever passes here, a hand on a mouse can do.
//
// There is no window and no waiting: a minute of play takes a fraction of a second.
package play

import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"
import "core:time"

import "prowess:shape"
import "prowess:world"

HELP :: `A play, line by line. # begins a remark. T is a time: 90 is ticks, 1.5s is seconds.
  scene NAME              which one, as the first line
  seed N                  another chance, as the second
  wait T
  aim WHAT [over T]       bring the cursor onto a thing: ball, or ball:3 for one of many; near ball for the one closest to the eye that
                          is in sight; at X Y Z for a place in the world; or X Y for one in the picture, the middle is 0 0, the top 0 1
  hold ACT, let ACT       grab more reset slow left right forth back jump use bots
  tap ACT                 both, with a tick between
  drag X Y over T         the cursor, by so much
  turn X Y over T         the view, in degrees
  zoom N                  so many clicks of the wheel
  look [WORDS]            a picture for the sheet
  guest [LAG JITTER LOSS] somebody joins over a net with weather in it: ms, ms, percent. From here on the lines are for him, until
  at host, at guest       says who is meant. Those whose turn it is not go on with what they hold. A second one is guest:1
  leave guest             he is gone
  state                   what is where, in a few lines
  print TERM
  expect TERM < NUMBER    or > = != <= >=
  until TERM < NUMBER within T
A TERM is a number the game shows with world.probe, or one of these:
  held                    1 while something is in the hand
  hits                    how many things have met so far
  heard                   and how many of those blows got a sound, one for each of the two
  loud                    the sound of this tick, 0..1
  tick
  count ball
  ball:3.speed            or .x .y .z .mass .spin; of the one that is held: held.speed
  differ TERM             how far that is from what it is at the host
  letters, lost           bytes that this one has sent, and letters that the weather took, if there are guests
  max ball.speed          or min, or mean: of all that have the name`

Report :: struct {
	name:    string,
	ok:      bool,
	line:    int, // where it went wrong
	why:     string,
	checks:  int,
	ticks:   int,
	ms:      f64, // that it took
	print:   u64, // the world's fingerprint at the end
	said:    strings.Builder, // what state and print had to say
}

// Called wherever a play says look, and where it fails.
Look :: struct {
	call: proc(data: rawptr, w: ^world.World, words: string),
	data: rawptr,
}

Player :: struct {
	w:     ^world.World,
	scene: ^world.Scene,
	input: world.Input,
	aims:  world.Id, // the cursor stays on it while it moves
	hits:  int,
	look:  Look,
	wide:  f32,
	ears:  ^Listen,
	net:   Net,
}

// Plays a text. find: where the scenes are, by name. chance: a seed that goes before the one in the text, if it is not 0.
run :: proc(name, text: string, find: proc(name: string) -> ^world.Scene, look: Look = {}, chance: u64 = 0) -> (r: Report) {
	r.name = name
	start := time.tick_now()
	w := new(world.World)
	defer free(w)
	p := Player{w = w, look = look, wide = 16.0 / 9.0, ears = listen}
	// to make the sound takes longer than to play: only for those who ask
	if p.ears == nil && (strings.contains(text, " loud") || strings.contains(text, " heard")) do p.ears = new(Listen)
	defer if p.ears != listen {
		delete(p.ears.samples)
		free(p.ears)
	}
	lines := strings.split_lines(text, context.temp_allocator)
	seed := max(chance, 1)
	begun := false
	defer if begun do world.end(w)
	defer net_end(&p)
	for line, i in lines {
		bare := line
		if at := strings.index_byte(bare, '#'); at >= 0 do bare = bare[:at]
		words := strings.fields(bare, context.temp_allocator)
		if len(words) == 0 do continue
		if words[0] == "scene" {
			if len(words) == 2 do p.scene = find(words[1])
			if p.scene == nil do r.why = "there is no such scene"
		} else if words[0] == "seed" && !begun {
			n, ok := strconv.parse_u64(len(words) == 2 ? words[1] : "")
			if ok && chance == 0 do seed = n
			else if ok do continue
			else do r.why = "seed wants a number"
		} else {
			if !begun {
				if p.scene == nil do p.scene = find("")
				world.scene_begin(w, p.scene, seed)
				begun = true
			}
			r.why = do_line(&p, &r, words)
		}
		if r.why != "" {
			r.line = i + 1
			r.why = strings.clone(r.why)
			if begun && look.call != nil do look.call(look.data, p.w, fmt.tprintf("FAILED, line %d", r.line))
			break
		}
	}
	r.ok = r.why == ""
	if begun do r.ticks, r.print = w.tick, net_print(&p)
	r.ms = time.duration_milliseconds(time.tick_since(start))
	return
}

@(private)
tick :: proc(p: ^Player) {
	if len(p.net.all) == 0 {
		tick_one(p)
		return
	}
	here := p.net.on
	for m, i in p.net.all do if !m.gone {
		turn_to(p, i)
		tick_one(p)
	}
	turn_to(p, here)
	carry(p)
}

@(private)
tick_one :: proc(p: ^Player) {
	if p.aims.gen != 0 {
		if t := world.get(p.w, p.aims); t != nil do p.input.cursor, _ = world.seen(world.eye(p.w.view), t.at)
		else do p.aims = {}
	}
	world.scene_tick(p.w, p.scene, p.input)
	p.hits += len(p.w.hits)
	if p.net.on == 0 do hear(p.ears, p.w)
	p.input.turn, p.input.zoom = {}, 0
}

@(private)
ticks_of :: proc(s: string) -> (n: int, ok: bool) {
	if strings.has_suffix(s, "s") {
		v := strconv.parse_f32(s[:len(s) - 1]) or_return
		return int(v * world.TICK_HZ + 0.5), true
	}
	return strconv.parse_int(s)
}

// What comes after `over`, and what is before it.
@(private)
over :: proc(words: []string, else_: int, by := "over") -> (rest: []string, n: int, ok: bool) {
	if k := len(words) - 2; k >= 0 && words[k] == by {
		n = ticks_of(words[k + 1]) or_return
		return words[:k], max(n, 1), true
	}
	return words, else_, true
}

@(private)
do_line :: proc(p: ^Player, r: ^Report, words: []string) -> (why: string) {
	w := p.w
	rest, n, timed := over(words[1:], words[0] == "aim" ? 12 : 1)
	if !timed do return "that is no time: 90 is ticks, 1.5s is seconds"
	numbers: [3]f32
	count := 0
	for s in rest {
		if count == 3 do break
		v, ok := strconv.parse_f32(s)
		if !ok do break
		numbers[count] = v
		count += 1
	}
	act :: proc(rest: []string) -> (a: world.Act, ok: bool) {
		if len(rest) != 1 do return
		for name, v in ([world.Act]string{.Grab = "grab", .More = "more", .Reset = "reset", .Slow = "slow", .Left = "left", .Right = "right", .Forth = "forth", .Back = "back", .Jump = "jump", .Use = "use", .Bots = "bots"}) {
			if name == rest[0] do return v, true
		}
		return
	}
	glide :: proc(p: ^Player, to: world.Vec2, n: int) {
		from := p.input.cursor
		for i in 1 ..= n {
			k := f32(i) / f32(n)
			p.input.cursor = from + (to - from) * k
			tick(p)
		}
	}
	switch words[0] {
	case "wait":
		t, ok := ticks_of(len(rest) == 1 ? rest[0] : "")
		if !ok do return "wait wants a time: 90 is ticks, 1.5s is seconds"
		for _ in 0 ..< t do tick(p)
	case "aim":
		p.aims = {}
		if len(rest) == 0 do return "aim at what?"
		if count == 2 {
			glide(p, numbers.xy, n)
			return
		}
		if rest[0] == "at" {
			v: [3]f32
			if len(rest) != 4 do return "aim at wants three numbers"
			for &x, i in v {
				f, ok := strconv.parse_f32(rest[i + 1])
				if !ok do return "aim at wants three numbers"
				x = f
			}
			to, deep := world.seen(world.eye(w.view), v)
			if deep <= 0 do return "that place is behind the eye"
			glide(p, to, n)
			return
		}
		id: world.Id
		if rest[0] == "near" && len(rest) == 2 do id = nearest(p, rest[1])
		else do id = one(p, rest[0])
		if world.get(w, id) == nil do return fmt.tprintf("there is no %s that can be seen", rest[len(rest) - 1])
		from := p.input.cursor
		for i in 1 ..= n { // it may move meanwhile
			t := world.get(w, id)
			if t == nil do return "it is gone"
			to, _ := world.seen(world.eye(w.view), t.at)
			p.input.cursor = from + (to - from) * (f32(i) / f32(n))
			tick(p)
		}
		p.aims = id
	case "hold", "let", "tap":
		a, ok := act(rest)
		if !ok do return "grab more reset slow left right forth back jump use bots: one of these"
		if words[0] == "let" do p.input.held -= {a}
		else do p.input.held += {a}
		tick(p)
		if a == .Grab do p.aims = {} // from here on the hand leads
		if words[0] == "tap" {
			p.input.held -= {a}
			tick(p)
		}
	case "drag":
		if count != 2 do return "drag wants two numbers"
		glide(p, p.input.cursor + numbers.xy, n)
	case "turn":
		if count != 2 do return "turn wants two numbers"
		for _ in 0 ..< n {
			p.input.turn = {math.to_radians(numbers.x), math.to_radians(numbers.y)} / f32(n)
			tick(p)
		}
	case "zoom":
		if count != 1 do return "zoom wants a number"
		p.input.zoom = numbers.x
		tick(p)
	case "look":
		if p.look.call != nil && p.scene.draw != nil do p.scene.draw(w) // what the player has before him, words and all
		if p.look.call != nil do p.look.call(p.look.data, w, strings.join(words[1:], " ", context.temp_allocator))
	case "state":
		if len(p.net.all) > 0 do fmt.sbprintf(&r.said, "%s: ", p.net.all[p.net.on].name)
		state(w, &r.said)
		if p.scene.tell != nil do p.scene.tell(w, &r.said)
	case "guest":
		if len(p.net.all) >= 8 do return "that is enough of them"
		if len(rest) != 0 && count != 3 do return "guest wants nothing, or three numbers: lag and jitter in ms, loss in percent"
		if count == 3 do p.net.weather = {int(numbers.x / 1000 * world.TICK_HZ + 0.5), int(numbers.y / 1000 * world.TICK_HZ + 0.5), numbers.z / 100}
		guest_comes(p)
	case "at", "leave":
		i := len(rest) == 1 ? machine(p, rest[0]) : -1
		if i < 0 || (i == 0 && words[0] == "leave") do return fmt.tprintf("%s whom? host, guest, guest:1, if they are there", words[0])
		if words[0] == "at" do turn_to(p, i)
		else do guest_goes(p, i)
	case "print":
		v, wrong := term(p, rest)
		if wrong != "" do return wrong
		fmt.sbprintfln(&r.said, "%s is %.4g", strings.join(rest, " ", context.temp_allocator), v)
	case "expect", "until":
		rest, n, timed = over(words[1:], 0, "within")
		if !timed || (words[0] == "until" && n == 0) do return "until wants a time: within 2s"
		if len(rest) < 3 do return "expect wants a term, a sign and a number: expect ball:3.speed > 2"
		want, ok := strconv.parse_f32(rest[len(rest) - 1])
		if !ok do return fmt.tprintf("%s is no number", rest[len(rest) - 1])
		sign := rest[len(rest) - 2]
		r.checks += 1
		for i := 0;; i += 1 {
			v, wrong := term(p, rest[:len(rest) - 2])
			if wrong != "" do return wrong
			good: bool
			switch sign {
			case "<": good = v < want
			case ">": good = v > want
			case "=": good = abs(v - want) <= 1e-4 * max(1, abs(want))
			case "!=": good = v != want
			case "<=": good = v <= want
			case ">=": good = v >= want
			case: return fmt.tprintf("%s is no sign: < > = != <= >=", sign)
			}
			if good do return
			if i >= n do return fmt.tprintf("%s%s: it is %.4g", strings.join(rest, " ", context.temp_allocator), n > 0 ? fmt.tprintf(" within %.1f s", f32(n) * world.DT) : "", v)
			tick(p)
		}
	case:
		return fmt.tprintf("%s: a play has no such word. prowess --help play lists them", words[0])
	}
	return
}

// ball is the first of that name, ball:3 the fourth.
@(private)
one :: proc(p: ^Player, what: string) -> world.Id {
	if what == "held" do return p.w.hand.holds
	name, _, nth := strings.partition(what, ":")
	n := nth == "" ? 0 : (strconv.parse_int(nth) or_else -1)
	for &t in p.w.things do if t.on && t.name == name {
		if n == 0 do return t.id
		n -= 1
	}
	return {}
}

// The one closest to the eye that nothing hides.
@(private)
nearest :: proc(p: ^Player, name: string) -> (best: world.Id) {
	e := world.eye(p.w.view)
	least := max(f32)
	for &t in p.w.things do if t.on && t.name == name {
		c, deep := world.seen(e, t.at)
		if deep <= 0 || deep >= least || abs(c.x) > p.wide || abs(c.y) > 1 do continue
		if hit, ok := world.ray(p.w, e.at, (t.at - e.at) * 1.2); ok && hit.id == t.id do best, least = t.id, deep
	}
	return
}

@(private)
term :: proc(p: ^Player, words: []string) -> (v: f32, wrong: string) {
	w := p.w
	if len(words) == 0 do return 0, "of what?"
	if words[0] == "differ" {
		if len(p.net.all) == 0 do return 0, "there is nobody to differ from: guest"
		here := p.net.on
		defer turn_to(p, here)
		v, wrong = term(p, words[1:])
		if wrong != "" do return
		turn_to(p, 0)
		o: f32
		o, wrong = term(p, words[1:])
		return abs(v - o), wrong
	}
	if len(words) == 2 {
		if words[0] == "count" {
			for &t in w.things do if t.on && t.name == words[1] do v += 1
			return
		}
		name, _, part := strings.partition(words[1], ".")
		n := 0
		for &t in w.things do if t.on && t.name == name {
			x: f32
			if x, wrong = part_of(&t, part); wrong != "" do return
			switch words[0] {
			case "max": v = n == 0 ? x : max(v, x)
			case "min": v = n == 0 ? x : min(v, x)
			case "mean": v += (x - v) / f32(n + 1)
			case: return 0, fmt.tprintf("%s: max, min, mean or count", words[0])
			}
			n += 1
		}
		if n == 0 do wrong = fmt.tprintf("there is no %s", name)
		return
	}
	if p.scene.ask != nil && len(words) == 1 do if x, ok := p.scene.ask(w, words[0]); ok do return x, ""
	switch words[0] {
	case "letters": return len(p.net.all) == 0 ? 0 : f32(p.net.all[p.net.on].sent), ""
	case "lost": return f32(p.net.lost), ""
	case "held": return world.get(w, w.hand.holds) != nil ? 1 : 0, ""
	case "hits": return f32(p.hits), ""
	case "heard": return p.ears == nil ? 0 : f32(p.ears.mixer.heard), ""
	case "loud": return p.ears == nil ? 0 : p.ears.loud, ""
	case "tick": return f32(w.tick), ""
	}
	for probe in w.probes do if probe.name == words[0] do return probe.value, ""
	name, _, part := strings.partition(words[0], ".")
	t := world.get(w, one(p, name))
	if t == nil do return 0, part == "" ? fmt.tprintf("%s: neither a thing nor a number that the game shows", name) : fmt.tprintf("there is no %s", name)
	return part_of(t, part)
}

@(private)
part_of :: proc(t: ^world.Thing, part: string) -> (v: f32, wrong: string) {
	switch part {
	case "x": v = t.at.x
	case "y": v = t.at.y
	case "z": v = t.at.z
	case "speed": v = shape.length(world.speed(t))
	case "spin": v = shape.length(world.spin(t))
	case "mass": v = world.mass(t)
	case: wrong = fmt.tprintf("%s: x y z speed spin or mass", part)
	}
	return
}

// The whole world in a few lines, however much is in it: those that share a name are told of together.
state :: proc(w: ^world.World, b: ^strings.Builder) {
	fmt.sbprintf(b, "tick %d (%.2f s), %d things", w.tick, f32(w.tick) * world.DT, len(w.things) - len(w.free))
	if t := world.get(w, w.hand.holds); t != nil do fmt.sbprintf(b, ", %s in the hand", t.name)
	for q in w.probes do fmt.sbprintf(b, ", %s %.4g", q.name, q.value)
	fmt.sbprintln(b)
	told := make(map[string]bool, context.temp_allocator)
	for &t in w.things do if t.on && !told[t.name] {
		told[t.name] = true
		lo, hi, sum: world.Vec3 = max(f32), min(f32), 0
		n, awake := 0, 0
		fast: f32
		fastest := 0
		for &o in w.things do if o.on && o.name == t.name {
			for k in 0 ..< 3 do lo[k], hi[k] = min(lo[k], o.at[k]), max(hi[k], o.at[k])
			sum += o.at
			if v := shape.length(world.speed(&o)); v > fast do fast, fastest = v, n
			if shape.length(world.speed(&o)) > 0.02 do awake += 1
			n += 1
		}
		if n == 1 {
			fmt.sbprintf(b, "  %-10s at %.2f %.2f %.2f", t.name, t.at.x, t.at.y, t.at.z)
			if t.moves do fmt.sbprintf(b, ", %.2f m/s", fast)
			fmt.sbprintln(b)
			continue
		}
		m := sum / f32(n)
		fmt.sbprintfln(b, "  %-10s x%d, x %.2f..%.2f  y %.2f..%.2f  z %.2f..%.2f, about %.2f %.2f %.2f; %d moving, %s:%d fastest with %.2f m/s", t.name, n, lo.x, hi.x, lo.y, hi.y, lo.z, hi.z, m.x, m.y, m.z, awake, t.name, fastest, fast)
	}
}
