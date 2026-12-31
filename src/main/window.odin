package main

import "core:c"
import "core:fmt"
import "core:slice"
import "core:sync"
import "core:time"
import sdl "vendor:sdl3"
import "vendor:wgpu"

import "../game"
import "prowess:play"
import "prowess:render"
import "prowess:sound"
import "prowess:world"

// Which key does what. A game that needs another act names it in world.Act and gives it a key here.
keys := [world.Act][2]sdl.Scancode {
	.Grab  = {},
	.More  = {.SPACE, .UNKNOWN},
	.Reset = {.R, .UNKNOWN},
	.Slow  = {.LSHIFT, .UNKNOWN},
	.Left  = {.A, .LEFT},
	.Right = {.D, .RIGHT},
	.Forth = {.W, .UP},
	.Back  = {.S, .DOWN},
	.Jump  = {.SPACE, .UNKNOWN},
	.Use   = {.E, .UNKNOWN},
}

LOOK :: f32(0.005) // radians a point the mouse is dragged

// From the quickest picture to the finest. Which one is drawn is found out while it runs.
CARES := [?]render.Care{{0.4, 1, 2}, {0.5, 1, 3}, {0.67, 1, 3}, {0.8, 1, 4}, {1, 1, 4}, {1, 2, 4}, {1, 4, 5}}

window :: proc(o: ^Options) {
	if !sdl.Init({.VIDEO}) do fail("SDL would not start:", sdl.GetError())
	defer sdl.Quit()
	win := sdl.CreateWindow("Prowess", c.int(o.size.x), c.int(o.size.y), {.RESIZABLE, .HIGH_PIXEL_DENSITY})
	if win == nil do fail("no window:", sdl.GetError())
	defer sdl.DestroyWindow(win)
	render.gpu_init(&gpu, win, true)
	render.renderer_init(&ren, &gpu)

	s := game.find(o.scene)
	w := new(world.World)
	defer free(w)
	world.scene_begin(w, s, o.seed)
	defer world.end(w)
	kept := play.Session{scene = s.name, seed = o.seed}
	mixer := new(sound.Mixer)
	mixer.volume = o.mute ? 0 : 0.8
	speaker: sound.Speaker
	if sdl.InitSubSystem({.AUDIO}) {
		if !sound.speaker_open(&speaker, mixer) do fmt.eprintln("no sound card: playing without sound")
	}
	defer sound.speaker_close(&speaker)

	if s.grabs do _ = sdl.SetWindowRelativeMouseMode(win, true)
	input: world.Input
	tapped: bit_set[world.Act;u32] // pressed since the last tick, if only for a moment
	owed: f32
	level := gpu.soft ? 0 : 3
	wait := 0
	told := 0
	numbers := false
	note: string
	note_until: time.Tick
	gaps := make([dynamic]f32)
	defer delete(gaps)
	began := time.tick_now()
	last := began
	running := true
	for running {
		e: sdl.Event
		for sdl.PollEvent(&e) {
			#partial switch e.type {
			case .QUIT, .WINDOW_CLOSE_REQUESTED: running = false
			case .WINDOW_FOCUS_LOST:
				input.held = {}
				_ = sdl.SetWindowRelativeMouseMode(win, false)
			case .MOUSE_MOTION:
				if s.grabs {
					if !sdl.GetWindowRelativeMouseMode(win) do break
					ww, wh: c.int
					_ = sdl.GetWindowSize(win, &ww, &wh)
					input.cursor += {e.motion.xrel, -e.motion.yrel} / (f32(max(wh, 1)) / 2)
					break
				}
				ww, wh: c.int
				_ = sdl.GetWindowSize(win, &ww, &wh)
				h := f32(max(wh, 1)) / 2
				input.cursor = {(e.motion.x - f32(ww) / 2) / h, 1 - e.motion.y / h}
				if e.motion.state & {.RIGHT, .MIDDLE} != {} do input.turn += {-e.motion.xrel, e.motion.yrel} * LOOK
			case .MOUSE_WHEEL: input.zoom += e.wheel.y
			case .MOUSE_BUTTON_DOWN:
				if s.grabs && !sdl.GetWindowRelativeMouseMode(win) {
					_ = sdl.SetWindowRelativeMouseMode(win, true)
					break
				}
				if e.button.button == sdl.BUTTON_LEFT {
					input.held += {.Grab}
					tapped += {.Grab}
				}
			case .MOUSE_BUTTON_UP:
				if e.button.button == sdl.BUTTON_LEFT do input.held -= {.Grab}
			case .KEY_DOWN:
				if e.key.repeat do break
				for k, a in keys do if e.key.scancode == k[0] || (e.key.scancode == k[1] && k[1] != .UNKNOWN) {
					input.held += {a}
					tapped += {a}
				}
				#partial switch e.key.scancode {
				case .ESCAPE:
					if sdl.GetWindowRelativeMouseMode(win) do _ = sdl.SetWindowRelativeMouseMode(win, false) // first let go of the mouse, and then quit
					else do running = false
				case .F3: numbers = !numbers
				case .F5:
					kept.print = world.fingerprint(w)
					path := fmt.tprintf("session_%d.prowess", w.tick)
					note = play.session_save(&kept, path) ? fmt.aprintf("kept: %s", path) : "it could not be written"
					note_until = time.tick_add(time.tick_now(), 4 * time.Second)
					fmt.println(note)
				case .F11: _ = sdl.SetWindowFullscreen(win, .FULLSCREEN not_in sdl.GetWindowFlags(win))
				case .M: sync.atomic_store_explicit(&mixer.volume, mixer.volume > 0 ? 0 : 0.8, .Relaxed)
				}
			case .KEY_UP:
				for k, a in keys do if e.key.scancode == k[0] || (e.key.scancode == k[1] && k[1] != .UNKNOWN) do input.held -= {a}
			}
		}
		now := time.tick_now()
		dt := f32(time.duration_seconds(time.tick_diff(last, now)))
		last = now
		append(&gaps, dt * 1000)
		if o.seconds > 0 && f32(time.duration_seconds(time.tick_diff(began, now))) > o.seconds do running = false
		// after a stall the game goes on from there and does not run after the time that was lost
		owed += min(dt, 0.05) * (.Slow in input.held ? 0.2 : 1)
		for owed >= world.DT {
			owed -= world.DT
			this := input
			this.held += tapped
			world.scene_tick(w, s, this)
			append(&kept.inputs, this)
			sound.hear(mixer, w)
			tapped, input.turn, input.zoom = {}, {}, 0
		}
		iw, ih: c.int
		_ = sdl.GetWindowSizeInPixels(win, &iw, &ih)
		if iw <= 0 || ih <= 0 || .MINIMIZED in sdl.GetWindowFlags(win) {
			sdl.Delay(20)
			continue
		}
		render.gpu_resize(&gpu, u32(iw), u32(ih))
		// Finer if there is time for it, quicker if there is not. Up only after a while, down at once
		if ren.clock.count != told {
			told = ren.clock.count
			ms := ren.clock.ms
			if ms > 11 && level > 0 do level, wait = level - 1, -90
			else if ms < 4.2 && level < len(CARES) - 1 {
				wait += 1
				if wait > 60 do level, wait = level + 1, 0
			} else do wait = min(wait, 0)
		}
		if s.draw != nil do s.draw(w)
		if numbers {
			world.say(w, {-f32(iw) / f32(ih) + 0.05, 0.92}, 0.035, "%.1f ms a picture, %.1f on the GPU, %.0f%% of the lines, %d to a point, %d things", dt * 1000, ren.clock.ms, CARES[level].scale * 100, CARES[level].samples, len(w.things) - len(w.free))
		}
		if note != "" && time.tick_diff(now, note_until) > 0 do world.say(w, {0, 0.86}, 0.045, "%s", note, mid = true)
		tex := render.gpu_acquire(&gpu)
		if tex != nil {
			view := wgpu.TextureCreateView(tex)
			render.render(&ren, w, owed / world.DT, view, {u32(iw), u32(ih)}, CARES[level])
			wgpu.SurfacePresent(gpu.surface)
			wgpu.TextureViewRelease(view)
			wgpu.TextureRelease(tex)
		} else do sdl.Delay(5)
		clear(&w.words)
		free_all(context.temp_allocator)
	}
	if o.seconds > 0 && len(gaps) > 10 {
		v := gaps[len(gaps) / 4:]
		slice.sort(v)
		fmt.printfln("%s: %d pictures, %.1f ms each, %.1f at worst; %d ticks, level %d of %d, %.1f ms on the GPU", gpu.name, len(gaps), v[len(v) / 2], v[len(v) - 1], w.tick, level + 1, len(CARES), ren.clock.ms)
	}
}
