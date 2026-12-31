// The program: a window to play in, and everything that needs none.
package main

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"

import "../game"
import "prowess:agree"
import "prowess:play"
import "prowess:render"
import "prowess:sound"
import "prowess:world"

HELP :: `prowess                     play
prowess qa                  every play in plays/, each twice, and agree: what a machine can say about the game, in one screen
prowess qa NAME ...         only these plays
prowess play FILE           one play, - reads it from the standard input. prowess help play lists its words
prowess shot --at=60,240    pictures of a scene at those ticks, with nobody playing
prowess replay FILE         a session that was kept with F5; --at=600 for a picture of a tick of it
prowess agree               do the picture, the game and Box3D mean the same shapes? In millimetres
prowess bench               how long a picture takes

  --scene=NAME   --seed=N   --size=1600x900
  --out=DIR                 where pictures go: shots
  --pics                    qa and play: a sheet of pictures for each play
  --view=YAW,PITCH,FAR      shot and replay: look from there, in degrees and metres
  --samples=N               lines of sight to a point: 1 is quick, 4 is smooth
  --seeds=N                 play: N times, each with another chance. A play that holds only once in a while is no test
  --no-gpu                  qa, play and agree: do not look for one
  --wav=FILE                play: what it sounds like
  --seconds=N               play in the window for so long, say how it ran, quit
  --mute`

Options :: struct {
	words:   [dynamic]string,
	scene:   string,
	seed:    u64,
	size:    [2]u32,
	sized:   bool,
	at:      [dynamic]int,
	out:     string,
	pics:    bool,
	no_gpu:  bool,
	mute:    bool,
	view:    Maybe([3]f32),
	samples: int,
	wav:     string,
	seconds: f32,
	seeds:   int,
}

gpu: render.Gpu
ren: render.Renderer

main :: proc() {
	o := parse()
	what := len(o.words) > 0 ? o.words[0] : ""
	ok := true
	switch what {
	case "": window(&o)
	case "qa": ok = qa(&o)
	case "play": ok = one_play(&o)
	case "shot": ok = shot(&o)
	case "replay": ok = replay(&o)
	case "agree": ok = agreed(&o)
	case "bench": bench(&o)
	case "help":
		if len(o.words) > 1 && o.words[1] == "play" do fmt.println(play.HELP)
		else {
			fmt.println(HELP)
			fmt.println("\nscenes:")
			for s in game.scenes do fmt.printfln("  %-10s %s", s.name, s.about)
		}
	case:
		fmt.eprintfln("%s? prowess help lists what there is", what)
		ok = false
	}
	if !ok do os.exit(1)
}

fail :: proc(args: ..any) -> ! {
	fmt.eprintln(..args)
	os.exit(1)
}

parse :: proc() -> (o: Options) {
	o.size, o.out, o.samples, o.seed = {1600, 900}, "shots", 4, 1
	numbers :: proc(s: string, by: string) -> (v: [dynamic]f32, ok: bool) {
		for x in strings.split(s, by, context.temp_allocator) do append(&v, strconv.parse_f32(x) or_return)
		return v, true
	}
	for a in os.args[1:] {
		key, _, val := strings.partition(a, "=")
		good := true
		switch key {
		case "--scene": o.scene = val
		case "--seed": o.seed, good = strconv.parse_u64(val)
		case "--size":
			v, k := numbers(val, "x")
			good = k && len(v) == 2 && v[0] >= 16 && v[1] >= 16
			if good do o.size, o.sized = {u32(v[0]), u32(v[1])}, true
		case "--at":
			v, k := numbers(val, ",")
			good = k
			for x in v do append(&o.at, int(x))
		case "--view":
			v, k := numbers(val, ",")
			good = k && len(v) == 3
			if good do o.view = [3]f32{v[0], v[1], v[2]}
		case "--out": o.out = val
		case "--seeds": o.seeds, good = strconv.parse_int(val)
		case "--samples": o.samples, good = strconv.parse_int(val)
		case "--seconds": o.seconds, good = strconv.parse_f32(val)
		case "--wav": o.wav = val
		case "--pics": o.pics = true
		case "--no-gpu": o.no_gpu = true
		case "--mute": o.mute = true
		case "--help", "-h": append(&o.words, "help")
		case:
			if strings.has_prefix(a, "--") do good = false
			else do append(&o.words, a)
		}
		if !good do fail(a, "is not understood. prowess help lists what there is")
	}
	if game.find(o.scene) == nil do fail("there is no scene", o.scene)
	return
}

// Without a window. Says so if there is no GPU at all, not even one that is only software.
start_gpu :: proc(o: ^Options) -> bool {
	if o.no_gpu do return false
	if gpu.device != nil do return true
	if !render.gpu_there() do return false
	render.gpu_init(&gpu, nil, false)
	render.renderer_init(&ren, &gpu)
	return true
}

care_of :: proc(o: ^Options) -> render.Care {return {scale = 1, samples = o.samples, bounces = 5}}

save :: proc(o: ^Options, s: render.Shot, name: string) -> bool {
	_ = os.make_directory(o.out)
	path := fmt.tprintf("%s/%s.png", o.out, name)
	if !render.save(s, path) do return false
	fmt.printfln("      %s", path)
	return true
}

shot :: proc(o: ^Options) -> bool {
	if !start_gpu(o) do fail("there is no GPU here to draw with. On Linux without a card: apt install mesa-vulkan-drivers")
	s := game.find(o.scene)
	w := new(world.World)
	world.scene_begin(w, s, o.seed)
	if len(o.at) == 0 do append(&o.at, 240)
	slice.sort(o.at[:])
	for at in o.at {
		for w.tick < at do world.scene_tick(w, s, {})
		picture(o, w, s, fmt.tprintf("%s_%04d", s.name, at)) or_return
	}
	return true
}

picture :: proc(o: ^Options, w: ^world.World, s: ^world.Scene, name: string) -> bool {
	kept := w.view
	defer w.view = kept
	if v, ok := o.view.?; ok do w.view.yaw, w.view.pitch, w.view.far = v[0] * 0.0174533, v[1] * 0.0174533, v[2]
	if s.draw != nil do s.draw(w)
	return save(o, render.shoot(&ren, w, o.size, care_of(o), context.temp_allocator) or_return, name)
}

agreed :: proc(o: ^Options) -> bool {
	there := start_gpu(o)
	ok := true
	for &s in game.scenes do if o.scene == "" || s.name == o.scene {
		for f in agree.scene(&s, there ? &ren : nil) {
			fmt.printfln("%s  agree %-6s %s", f.ok ? "ok  " : "FAIL", s.name, agree.tell(f))
			ok &= f.ok
		}
	}
	return ok
}

// The pictures of one play, made small, on one sheet.
Sheet :: struct {
	o:     ^Options,
	shots: [dynamic]render.Shot,
}

look_of :: proc(s: ^Sheet) -> play.Look {
	return {data = s, call = proc(data: rawptr, w: ^world.World, words: string) {
		s := (^Sheet)(data)
		world.say(w, {-1.70, -0.85}, 0.065, "%s", words == "" ? fmt.tprintf("%.1f s", f32(w.tick) * world.DT) : fmt.tprintf("%.1f s  %s", f32(w.tick) * world.DT, words))
		size := s.o.sized ? s.o.size : [2]u32{640, 360}
		if one, ok := render.shoot(&ren, w, size, {scale = 1, samples = s.o.samples, bounces = 4}); ok do append(&s.shots, one)
	}}
}

tell :: proc(r: ^play.Report, extra := "") {
	if r.ok do fmt.printfln("ok    play  %-16s %.1f s of play in %.0f ms, %d checks, %016x%s", r.name, f32(r.ticks) * world.DT, r.ms, r.checks, r.print, extra)
	else do fmt.printfln("FAIL  play  %-16s line %d, tick %d: %s%s", r.name, r.line, r.ticks, r.why, extra)
}

one_play :: proc(o: ^Options) -> bool {
	if len(o.words) < 2 do fail("which play? - reads one from the standard input")
	path := o.words[1]
	data: []u8
	err: os.Error
	if path == "-" do data, err = os.read_entire_file(os.stdin, context.allocator)
	else do data, err = os.read_entire_file(path, context.allocator)
	if err != nil do fail("cannot read", path)
	sheet := Sheet{o = o}
	look: play.Look
	if o.pics && start_gpu(o) do look = look_of(&sheet)
	name := path == "-" ? "stdin" : filepath.stem(path)
	if o.seeds > 1 {
		bad := 0
		for n in 1 ..= o.seeds {
			r := play.run(fmt.tprintf("seed %d", n), string(data), game.find, chance = u64(n))
			if r.ok do continue
			bad += 1
			tell(&r)
		}
		fmt.printfln("%s  play  %s: %d of %d seeds held", bad == 0 ? "ok  " : "FAIL", name, o.seeds - bad, o.seeds)
		return bad == 0
	}
	if o.wav != "" do play.listen = new(play.Listen)
	r := play.run(name, string(data), game.find, look)
	fmt.print(strings.to_string(r.said))
	tell(&r)
	if len(sheet.shots) > 0 do _ = save(o, render.sheet(sheet.shots[:], 3), name)
	if play.listen != nil && sound.wav_save(o.wav, play.listen.samples[:]) do fmt.printfln("      %s", o.wav)
	return r.ok
}

qa :: proc(o: ^Options) -> bool {
	ok := len(o.words) > 1 ? true : agreed(o)
	files, _ := filepath.glob("plays/*.play", context.allocator)
	slice.sort(files)
	there := o.pics && start_gpu(o)
	if o.pics && !there do fmt.println("SKIP  pictures: there is no GPU here")
	played := 0
	for path in files {
		name := filepath.stem(path)
		if len(o.words) > 1 && !slice.contains(o.words[1:], name) do continue
		data, err := os.read_entire_file(path, context.allocator)
		if err != nil do fail("cannot read", path)
		played += 1
		sheet := Sheet{o = o}
		r := play.run(name, string(data), game.find, there ? look_of(&sheet) : {})
		if r.ok { // and once more: a game that is not the same twice cannot be tested
			again := play.run(name, string(data), game.find)
			if again.print != r.print {
				r.ok, r.why = false, fmt.aprintf("it did not come out the same twice: %016x, then %016x. Something in the game asks a clock, or for chance other than world.chance", r.print, again.print)
			}
		}
		tell(&r)
		if len(sheet.shots) > 0 do _ = save(o, render.sheet(sheet.shots[:], 3), name)
		ok &= r.ok
	}
	if played == 0 do fmt.println("FAIL  there are no plays of that name in plays/")
	return ok && played > 0
}

replay :: proc(o: ^Options) -> bool {
	if len(o.words) < 2 do fail("which session?")
	k, read := play.session_load(o.words[1])
	if !read do fail(o.words[1], "is no session of this version")
	s := game.find(k.scene)
	if s == nil do fail("there is no scene", k.scene)
	w := new(world.World)
	world.scene_begin(w, s, k.seed)
	for i, n in k.inputs {
		world.scene_tick(w, s, i)
		if slice.contains(o.at[:], n + 1) && start_gpu(o) do picture(o, w, s, fmt.tprintf("replay_%05d", n + 1)) or_return
	}
	b := strings.builder_make()
	play.state(w, &b)
	fmt.print(strings.to_string(b))
	print := world.fingerprint(w)
	if print != k.print do fmt.printfln("NOTE  %d ticks, but it did not come out as it did when it was played: %016x, then %016x. Another machine, or the game has changed since", w.tick, k.print, print)
	else do fmt.printfln("ok    %d ticks, %016x, just as it was played", w.tick, print)
	return true
}

bench :: proc(o: ^Options) {
	if !start_gpu(o) do fail("there is no GPU here")
	s := game.find(o.scene)
	w := new(world.World)
	world.scene_begin(w, s, o.seed)
	for _ in 0 ..< 360 do world.scene_tick(w, s, {})
	fmt.printfln("%s  %dx%d  %s, %d things", gpu.name, o.size.x, o.size.y, s.name, len(w.things))
	for samples in ([?]int{1, 2, 4}) {
		ms := make([dynamic]f32, context.temp_allocator)
		for _ in 0 ..< (gpu.soft ? 2 : 60) {
			world.scene_tick(w, s, {})
			_, _ = render.shoot(&ren, w, o.size, {scale = 1, samples = samples, bounces = 5}, context.temp_allocator)
			if ren.clock.ms > 0 do append(&ms, ren.clock.ms)
		}
		if len(ms) == 0 {
			fmt.println("  this GPU does not tell the time")
			return
		}
		slice.sort(ms[:])
		fmt.printfln("  %d to a point: %.2f ms, %.2f at worst", samples, ms[len(ms) / 2], ms[len(ms) - 1])
	}
}
